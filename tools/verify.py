"""Run in an isolated checkout with Python 3 and Godot 4.7 on PATH."""
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ENGINE = os.environ.get("GODOT", "godot")
TESTS = "rules_test,upgrade_rules_test,encounter_rules_test,chain_safety_test,session_flow_test,campaign_flow_test,campaign_items_test,configuration_test,phase6_configuration_test,relic_effect_rules_test,relic_catalog_runtime_test,relic_session_events_test,relic_shop_test,battle_view_test,art_v1_test,board_presentation_test,continuation_test".split(",")


def retryable_import(args, code, output):
    # Only retry the observed Windows import crash. A fresh process must run a
    # complete import. Never accept an aborted filesystem scan as a success.
    return ("--import" in args and (code & 0xffffffff) == 0xc0000005
            and ("[ DONE ] loading_editor_layout" in output or "reimport |" in output))


def run(*args):
    proc = subprocess.run([ENGINE, "--headless", "--path", str(ROOT), *args],
                          cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding="utf-8", errors="replace", timeout=180)
    output = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout)
    bad = any(line.lstrip().startswith(("ERROR:", "SCRIPT ERROR:", "FAIL "))
              or "scan thread aborted" in line.lower() for line in output.splitlines())
    if proc.returncode or bad:
        print(output[-3000:], flush=True)
        if not bad and retryable_import(args, proc.returncode, output):
            return False
        raise SystemExit(f"Failure {args} (exit {proc.returncode})")
    print(args[-1], (output.strip().splitlines() or ["OK"])[-1])
    return True


if __name__ == "__main__":
    if not run("--max-fps", "30", "--import"):
        print("Warning: first import ended with 0xC0000005 during resource import or editor layout. Retrying ONCE.",
              file=sys.stderr)
        if not run("--max-fps", "30", "--import"):
            raise SystemExit("Repeated import failure. Inspect the editor log.")
    run("--quit-after", "12")
    for suite in TESTS:
        run("--script", "res://tests/" + suite + ".gd")
