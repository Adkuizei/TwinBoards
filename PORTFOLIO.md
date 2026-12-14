# Twin Boards · One swap, two decisions / 一次交换，两份决策

![Battle](docs/images/battle.png)

A move that helps one guardian fall can break a setup on the other board. Both sides share coordinates and moves, but choose routes and spend gold separately. Solo players see the trade-off directly. LAN partners have to communicate it.

同一手交换可能帮左盘完成击杀，也可能拆掉右盘的连锁。共享坐标与步数让双方必须协作，独立路线与钱包让玩家各自决定构筑方向。单人可以同时看见这份取舍，局域网合作则需要双方交流。

## Design and implementation / 从设计到实机

- [Rules](GAME_DESIGN.md) · [Build examples](BUILD_CASES.md) — Trace a build from shopping choices to cross-board effects. 从商店选择追踪到跨盘触发。
- [Architecture](ARCHITECTURE.md) · [Balance experiments](BALANCE_REPORT.md) — Inspect the game session, rules and [recorded runs](docs/rc2/summary.csv). 查看会话结构、规则与模拟记录。
- [RC2 evidence](TEST_REPORT.md) — Seed 7379 produced 23 waves and 20 cross-board triggers in a controlled lab run. This illustrates a possible chain, not a typical outcome. 实验室固定种子复现了 23 波、20 次跨盘，不能推算普通玩家的平均表现。

## UI iteration / 构筑界面迭代

| RC1 | RC2 |
|---|---|
| ![Before](docs/images/rc1-build.png) | ![After](docs/images/rc2-build.png) |

The author led the concept, design decisions and art direction. See [AI workflow](AI_WORKFLOW.md) and [credits](ASSET_CREDITS.md) for assisted production and asset provenance. 作者负责创意、设计决策和美术指导，AI 辅助开发及素材来源见以上记录。

For offline viewing, keep this file alongside the source tree. 离线浏览时请保留完整源码目录。
