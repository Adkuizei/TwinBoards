# Twin Boards · 双生棋盘

**One move. Two boards. Endless combos.**
A dual-board match-3 roguelite featuring solo strategy and cooperative play.

[Download on itch.io](https://adamnnn.itch.io/twin-boards) · [Portfolio / 作品集](PORTFOLIO.md)

[简体中文](README.zh-CN.md) · [Design](GAME_DESIGN.md) · [Architecture](ARCHITECTURE.md) · [Verification](TEST_REPORT.md)

![Two ten-by-ten boards facing different guardians in the first battle](https://raw.githubusercontent.com/Adkuizei/TwinBoards/main/docs/images/battle.png)

## Which board needs the next move?

A swap on the left also swaps the same two cells on the right. A match on one board is enough to get things moving. The other board might be one tile away from a much bigger chain. Both guardians have to fall before the shared moves run out.

Choose a different path for each side. Buy imprints to change future drops and combine relics to send effects across the gap. A Twin tile can clear its counterpart, which might be an explosive tile surrounded by just the elements your partner needs. If you defeat your guardian first, keep playing to help.

| Play | What you control |
| --- | --- |
| Solo | Both boards, two shops and two independent builds. Switch to focus view whenever you need a closer look. |
| Local co-op | Share one computer and switch the active board. |
| LAN co-op | Two computers, one host. Each player normally sees only their own board. |

Face **24 battles across six chapters**. Each chapter ends with a boss. The field guide lists all **64 relics, eight enhancements and eight consumables** from the start.

![Bazaar with a stocked test inventory](https://raw.githubusercontent.com/Adkuizei/TwinBoards/main/docs/images/shop.png)

## Playing on Windows

Extract the entire x86-64 distribution and run `TwinBoards.exe` beside `TwinBoards.pck`. Switch languages at the bottom of the title screen. Only solo expeditions have automatic continuation. Runs begun in RC1 retain their original rules.

Drag one cell horizontally or vertically, or select two adjacent tiles. Both boards must allow the swap. Press **V** to toggle solo focus, **Tab** to change boards when allowed, **B** to inspect builds, **Esc** to cancel targeting and **F8** for settings. On LAN, use the same build. One player hosts and the other enters the host's local IPv4 address and port (default UDP 43670). A disconnect ends the session.

## At the bazaar

Drag a relic onto one of five equipment slots or into the bag. A replaced relic goes back in the bag. Drag items between the three item slots. Drop an imprint on the imprint tray to apply it for this run. Check the price before dropping anything on the sell tray. The bell refreshes your stock. You can also click an item and then its destination. Press Esc to cancel. In solo play switch A/B to manage separate purses, then continue once for both.

## Running the source

Import `project.godot` in **Godot 4.7 stable**, wait for the asset scan, then press **F5**. The project uses GDScript and the Compatibility renderer. The editor build also exposes the build lab. Run these from the project root with Godot on PATH.

```sh
python tools/verify.py
godot --path . --script res://tests/rc2_campaign.gd
godot --path . --script res://tests/experience_relay.gd -- 1360 --defer
```

Python 3 is only needed for helper scripts. Set the environment variable `GODOT` to the console executable if needed for the verifier. On Windows, an intermittent first-import exit after the editor layout is logged separately. See [the recovery procedure](TEST_REPORT.md). Use matching 4.7 export templates and the **Windows Desktop** preset. Web is experimental and excludes LAN.

## Inside the project

[GameSession](scripts/core/game_session.gd) owns a run. The [resolver](scripts/core/resolver.gd) produces the waves used by gameplay, the lab and simulation. Native resources define the [active configuration](data/rc2/lean.tres). ENet sends host-approved views. The [save layer](scripts/ui/expedition_save.gd) records settled states including random streams.

- [Build experiments](BUILD_CASES.md) and [balance data](BALANCE_REPORT.md) include reproducible seeds.
- [Resource guide](data/README.md) and [revision history](CHANGELOG.md) cover configuration and development.
- [AI workflow](AI_WORKFLOW.md) and [credits](ASSET_CREDITS.md) distinguish creative direction, generation and third-party assets.

**v1.0.0 RC2.** Free to play. Code licensing awaits the author's decision. See [LICENSE](LICENSE) and the separate asset notices.


LAN was tested with two processes on one machine. Separate physical devices remain unverified.
