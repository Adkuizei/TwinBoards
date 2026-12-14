"""Summarize paired Phase 6 production-session runs from run_balance.gd."""
from __future__ import annotations

import argparse
import glob
import json
from collections import defaultdict
from pathlib import Path
from statistics import mean, median


Key = tuple[str, str]
BASELINE = "res://data/game_configuration.tres"
CONFIG_LABELS = {
    BASELINE: "基线",
    "res://data/phase6/game_configuration.tres": "宽货架",
    "res://data/phase6/refresh_configuration.tres": "低刷新",
}


def read_runs(patterns: list[str]) -> dict[Key, dict[int, dict]]:
    grouped: dict[Key, dict[int, dict]] = defaultdict(dict)
    files = sorted({path for pattern in patterns for path in glob.glob(pattern)})
    if not files:
        raise SystemExit("No input files matched.")
    for path in files:
        data = json.loads(Path(path).read_text(encoding="utf-8-sig"))
        if data.get("suite") != "phase6":
            continue
        for name, case in data["cases"].items():
            key = (data["configuration"], name)
            for run in case["runs"]:
                if run.get("broken"):
                    raise SystemExit(f'{path}: {name} seed {run["seed"]}: {run["broken"]}')
                seed = int(run["seed"])
                if seed in grouped[key] and grouped[key][seed] != run:
                    raise SystemExit(f"Conflicting outputs for {key}, seed {seed}.")
                grouped[key][seed] = run
    if not grouped:
        raise SystemExit("No Phase 6 raw runs were found.")
    return grouped


def n(value: float) -> str:
    return f"{value:,.1f}".removesuffix(".0")


def group_metrics(runs: list[dict]) -> dict:
    formations = [
        [r["formation"][side] for r in runs if r["formation"][side]] for side in range(2)
    ]
    paired_formations = [
        max(point["stage"] for point in r["formation"])
        for r in runs if all(r["formation"])
    ]
    paired_moves = [
        max(point["move"] for point in r["formation"])
        for r in runs if all(r["formation"])
    ]
    transactions = sum(
        r["steps_used"] + sum(r["items_used"].values()) for r in runs
    )
    last_losses = [r["stages"][-1]["enemy_kills"] for r in runs if not r["won"] and r["stages"]]
    return {
        "runs": len(runs),
        "wins": sum(bool(r["won"]) for r in runs),
        "rows": [sum(r["completed"] >= stage for r in runs) for stage in range(1, 25)],
        "median_clears": median(r["completed"] for r in runs),
        "median_hit": median(max(r["max_hit"]) for r in runs),
        "max_hit": max(max(r["max_hit"]) for r in runs),
        "max_team_hit": max(r["max_team_hit"] for r in runs),
        "median_max_waves": median(r["max_waves"] for r in runs),
        "max_waves": max(r["max_waves"] for r in runs),
        "median_cross": median(r["cross_count"] for r in runs),
        "cross": sum(r["cross_count"] for r in runs),
        "transactions": transactions,
        "median_gold": median(sum(r["gold"]["earned"]) for r in runs),
        "median_combat_gold": median(sum(r["gold"]["enhanced"]) for r in runs),
        "median_gap": median(r["damage_gap_ratio"] for r in runs),
        "median_side_damage": [median(r["damage"][side] for r in runs) for side in range(2)],
        "only_one_side_at_loss": [
            sum(bool(kills[side] and not kills[1 - side]) for kills in last_losses) for side in range(2)
        ],
        "median_formation_stage": median(paired_formations) if paired_formations else None,
        "median_formation_move": median(paired_moves) if paired_moves else None,
        "formed": len(paired_formations),
        "formed_sides": [len(points) for points in formations],
        "median_refreshes": median(sum(r["gold"]["refreshes"]) for r in runs),
        "median_buys": median(sum(r["gold"]["bought"]) for r in runs),
        "median_left_steps": median(r["steps_left"] for r in runs),
        "capped": sum(r["capped_turns"] for r in runs),
        "limited": sum(r["limited_turns"] for r in runs),
        "numeric": sum(r["numeric_saturation_turns"] for r in runs),
    }


def paired(first: dict[int, dict], second: dict[int, dict]) -> dict:
    seeds = sorted(first.keys() & second.keys())
    if not seeds:
        return {}
    pairs = [(first[seed], second[seed]) for seed in seeds]
    paired_formation = [
        (max(x["stage"] for x in a["formation"]), max(x["stage"] for x in b["formation"]))
        for a, b in pairs if all(a["formation"]) and all(b["formation"])
    ]
    return {
        "matched": len(seeds),
        "first_won": sum(bool(a["won"]) for a, _ in pairs),
        "second_won": sum(bool(b["won"]) for _, b in pairs),
        "first_only": sum(bool(a["won"] and not b["won"]) for a, b in pairs),
        "second_only": sum(bool(b["won"] and not a["won"]) for a, b in pairs),
        "first_formed": sum(all(a["formation"]) for a, _ in pairs),
        "second_formed": sum(all(b["formation"]) for _, b in pairs),
        "first_only_formed": sum(all(a["formation"]) and not all(b["formation"]) for a, b in pairs),
        "second_only_formed": sum(all(b["formation"]) and not all(a["formation"]) for a, b in pairs),
        "both_formed": len(paired_formation),
        "median_formation_stage_delta": median(b - a for a, b in paired_formation) if paired_formation else None,
        "median_clear_delta": median(b["completed"] - a["completed"] for a, b in pairs),
        "median_gold_delta": median(sum(b["gold"]["earned"]) - sum(a["gold"]["earned"]) for a, b in pairs),
        "median_spend_delta": median(sum(b["gold"]["spent"]) - sum(a["gold"]["spent"]) for a, b in pairs),
        "median_wallet_delta": median(sum(b["gold"]["left"]) - sum(a["gold"]["left"]) for a, b in pairs),
        "mean_cross_delta": mean(b["cross_count"] - a["cross_count"] for a, b in pairs),
    }


def comparisons(grouped: dict[Key, dict[int, dict]]) -> dict:
    results = {}
    for path, name in sorted(grouped):
        if path == BASELINE and name.startswith("pool64-"):
            control = (BASELINE, "pool14-" + name[7:])
            label = f"14→64 {name[7:]}"
        elif path != BASELINE:
            control = (BASELINE, name)
            label = f"{config_label(path)} {name}"
        else:
            continue
        if control in grouped:
            result = paired(grouped[control], grouped[(path, name)])
            if result:
                results[label] = result
    return results


def config_label(path: str) -> str:
    return CONFIG_LABELS.get(path, Path(path).stem)


def render(metrics: dict[Key, dict], results: dict) -> str:
    lines = [
        "| 配置 | 试验 | 双通关 | 中位过关 | 单人单次峰值 中位／最大 | 最长连锁 中位／最大 | 跨盘中位 | 双方金币中位 | 战斗金币中位 | 伤害差中位 | 双成型（中位关／步） |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for (path, name), row in sorted(metrics.items()):
        config = config_label(path)
        formation = f"{row['formed']}/{row['runs']}"
        if row["formed"]:
            formation += f"（{n(row['median_formation_stage'])}／{n(row['median_formation_move'])}）"
        elif "-regular-" in name:
            formation = "—"
        gap = f"{row['median_gap']:.1%}"
        lines.append(
            f"| {config} | {name} | {row['wins']}/{row['runs']} | {n(row['median_clears'])}"
            f" | {n(row['median_hit'])}／{n(row['max_hit'])} | {n(row['median_max_waves'])}／{n(row['max_waves'])}"
            f" | {n(row['median_cross'])} | {n(row['median_gold'])} | {n(row['median_combat_gold'])}"
            f" | {gap} | {formation} |"
        )
    lines.extend([
        "",
        "| 配对 | 种子 | 双通关 前→后 | 仅前／仅后 | 双成型 前→后 | 过关中位差 | 双方金币中位差 |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ])
    for name, row in sorted(results.items()):
        lines.append(
            f"| {name} | {row['matched']} | {row['first_won']}→{row['second_won']} | "
            f"{row['first_only']}／{row['second_only']} | {row['first_formed']}→{row['second_formed']} | "
            f"{n(row['median_clear_delta'])} | {n(row['median_gold_delta'])} |"
        )
    lines.append("")
    safety = ("transactions", "capped", "limited", "numeric")
    labels = ("正式结算", "达到波次保护", "达到效果数保护", "数字饱和")
    lines.append(" · ".join(f"{label} {sum(row[key] for row in metrics.values()):,}" for key, label in zip(safety, labels)))
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", help="JSON paths or globs from the Phase 6 runner")
    parser.add_argument("--json", type=Path, help="Optional machine-readable summary path")
    args = parser.parse_args()
    grouped = read_runs(args.files)
    metrics = {key: group_metrics(list(runs.values())) for key, runs in grouped.items()}
    results = comparisons(grouped)
    if args.json:
        summary = [
            {"configuration": config, "case": name, **row}
            for (config, name), row in sorted(metrics.items())
        ]
        args.json.write_text(
            json.dumps({"groups": summary, "paired": results}, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    print(render(metrics, results))


if __name__ == "__main__":
    main()
