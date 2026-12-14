# 双生棋盘 · Twin Boards

**一步双盘，连锁无尽。** 一款可以独自推演、也可以两人合作的双棋盘三消 Roguelite。

[在 itch.io 免费下载](https://adamnnn.itch.io/twin-boards) · [Portfolio / 作品集](PORTFOLIO.md)

[English](README.md) · [玩法设计](GAME_DESIGN.md) · [技术架构](ARCHITECTURE.md) · [测试记录](TEST_REPORT.md)

![第一场实机战斗，两盘共享八步](https://raw.githubusercontent.com/Adkuizei/TwinBoards/main/docs/images/battle-zh.png)

## 这一手留给哪边？

左盘换两格，右盘同一位置也会交换。哪怕只有一边能消除，另一边的局面也会变。两侧共用最后一步时，先看哪位守关者还站着。

你可以给左盘叠加火之双生印，让火方块更容易带上双生效果。消掉它，就有机会引爆右盘同坐标的爆破方块。两侧分别选路、买道具、搭配遗物。先完成击杀的一方仍可继续助战。

- **单人冒险** 同时规划两张 10×10 棋盘，管理两套独立构筑。单人远征在稳定节点自动存档，RC1 存档沿用旧规则。
- **本地双人** 共用一台电脑，切换操作棋盘。**局域网合作** 由房主创建房间，另一台电脑使用同一版本，输入房主局域网 IPv4 和端口，默认 UDP 43670。默认只看自己的完整棋盘，断线结束本局。
- **六章远征** 远征共 24 场，每章第四战是首领。64 件遗物、8 种强化及 8 种消耗品均可从图鉴直接查看。

## 操作与运行

完整解压 Windows x86_64 包，将 `TwinBoards.exe` 和 `TwinBoards.pck` 放在同一目录，双击前者。主菜单底部可切换中英文。

| 操作 | 功能 |
| --- | --- |
| 拖动一格或依次点击两个相邻方块 | 双盘同步交换，任意一侧被锁定都不能交换 |
| V / Tab | 单人双盘与专注切换 / 在允许观察时切换棋盘 |
| B / Esc / F8 | 查看构筑 / 取消瞄准 / 设置 |

![跨盘连锁的实机瞬间，来自实验室固定配装](https://raw.githubusercontent.com/Adkuizei/TwinBoards/main/docs/images/relay.png)

## 旅途商店

把遗物拖到五个装备位之一或下方背包，替换下来的遗物会回到背包。消耗品可在三个槽位之间移动。把强化印拖进印记区，查看本局生成概率变化。选中物品后先看回收报价，再拖往收购托盘。点击铃铛刷新。也可先点击物品，再点击目标位置，Esc 取消。单人用 A/B 切换两套独立钱包和背包，最后一次确认共同出发。

![商店实机，使用预置背包](https://raw.githubusercontent.com/Adkuizei/TwinBoards/main/docs/images/shop-zh.png)

## 工程入口

Godot 4.7 stable 导入 `project.godot`，等待素材导入结束后按 F5。调试运行可进入开发工具与构筑实验室。使用兼容渲染器和 GDScript。命令行运行 `python tools/verify.py` 可验证导入、主场景与 17 套测试。若未配置 PATH，可把环境变量 GODOT 指向 Godot 控制台程序。首次导入异常的处理见[测试报告](TEST_REPORT.md)。

界面使用原生场景。[配置入口](data/README.md)控制关卡和构筑，正式战斗、实验室与模拟共享结算器。联机以房主状态为准。更多记录见[平衡试验](BALANCE_REPORT.md)、[构筑案例](BUILD_CASES.md)、[版本记录](CHANGELOG.md)、[AI 辅助流程](AI_WORKFLOW.md)及[素材声明](ASSET_CREDITS.md)。

v1.0.0 RC2，计划免费发布。代码许可证[待作者确认](LICENSE)，素材按独立授权处理。


LAN 已通过同机双进程验证，跨实体设备待测。
