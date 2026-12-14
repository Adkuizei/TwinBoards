# Art, music and third-party notices

Development links below refer to the source tree. The game distribution bundles runtime assets in TwinBoards.pck and includes the license texts separately.

The production sprites and painted scenery use OpenAI ImageGen output supplied for this project. The UI also uses procedural Godot drawing. No separate license for extracting or reselling this art is offered. The manifest records the original pack, including material kept only in the private archive.

The five original tracks and fourteen cues in assets/score were synthesized by the AI-assisted Python score script. The accompanying CC0 dedication covers these WAV files only. Kenney effects, fallback characters and particles are CC0. Phosphor symbols retain their MIT notice. The unmodified Noto Sans SC font retains its SIL OFL notice. See [the license texts](assets/licenses/) and [Godot engine notices](GODOT_NOTICES.txt). These notices are separate from the pending game code license.

# 素材与许可

所有素材都随项目提供，运行时从本地 `assets/` 读取。第三方素材许可原文保存在 `assets/licenses/`。正式美术与早期版本的原有素材分别列出。

| 项目素材 | 作者与发布页 | 许可及处理 |
| --- | --- | --- |
| `assets/art_v1/` 正式棋子、强化、障碍、战斗场景、怪物、遗物、道具、UI 与特效 | 作者提供的 OpenAI ImageGen 定稿包，见 [源清单](art_source/twinboard-art-v1/ASSET_MANIFEST.json) | 用于本项目。依源矩形切分，检查原图哈希和透明边界。运行时编辑入口为 `assets/art_v1/art_library.tres`。 |
| `assets/monsters/*.png` 五行怪物 | [Kenney · Monster Builder Pack](https://kenney.nl/assets/monster-builder-pack) | CC0 1.0，可商用，署名可选。使用原包 PNG 部件组合五个透明画像，部分部件水平翻转。 |
| `assets/fx/*.png` 火花与魔法纹理 | [Kenney · Particle Pack](https://kenney.nl/assets/particle-pack) | CC0 1.0，可商用，署名可选。使用 `spark_05` 与 `magic_03` 的透明 PNG。包内许可保留额外贡献者姓名。 |
| `assets/sfx/*.ogg` 交换、消除、跨盘、无效、胜利、购买音效 | [Kenney · Interface Sounds](https://kenney.nl/assets/interface-sounds) | CC0 1.0，可商用，署名可选。依次使用 `switch_005`、`glass_005`、`pluck_002`、`error_006`、`confirmation_004`、`confirmation_002`。 |
| `assets/elements/*.svg`、`assets/relics/*.svg`、`assets/specials/*.svg` 五行、遗物及性质符号 | [Phosphor Icons · Core](https://github.com/phosphor-icons/core/tree/2b75f3ad12b420c9504ef05df8d2564a28f8500e) | MIT，可商用，分发时保留版权与许可文本。取自 `fill` 系列并改为白色，以便在 Godot 中统一着色。 |
| `assets/battle/jade_cavern.png` 战斗环境 | OpenAI 内置 ImageGen | 为本项目生成。背景单独使用，角色、棋盘、HUD 与特效由 Godot 节点叠加。 |
| `assets/fonts/NotoSansSC.ttf` 简体中文字体 | [Adobe、Google / Noto Sans SC](https://fonts.google.com/noto/specimen/Noto+Sans+SC) · [官方源文件](https://github.com/google/fonts/tree/main/ofl/notosanssc) | SIL Open Font License 1.1，可随商业应用分发，保留版权和许可文本。使用原始可变字体，文件名简化，字体数据未改动。 |

[CC0 1.0 原文](https://creativecommons.org/publicdomain/zero/1.0/) · [SIL Open Font License](https://openfontlicense.org/)

## 正式美术映射

完整逐项映射包含原文件、图集坐标、真实 ID 与运行时路径。查看 [正式美术映射清单](assets/art_v1/mapping.json)。24 个 PNG（包括参考概念图）均与源清单的 SHA-256、尺寸、PNG 色彩类型一致。新增遗物 50 件的 ID、名称、稀有度与说明在素材清单、参考文档与实际游戏资源中一致。14 件原有遗物按实际显示名称逐项匹配。

| 资源分组 | 覆盖与映射方法 |
| --- | --- |
| 五行与普通敌人 | `metal`、`wood`、`water`、`fire`、`earth` 各 5 种，按实际元素顺序和敌人资源 ID 映射。 |
| 强化及独立强化特效 | 各 8 种。美术键 `sharpness`、`blast`、`golden` 对应规则的 `sharp`、`bomb`、`gold`。其余为 `growth`、`twin`、`mirror`、`echo`、`infection`。 |
| 障碍及独立破障特效 | 各 6 种。美术键 `ice` 映射为 `freeze`。其余为 `rock`、`vine`、`curse`、`seal`、`fog`。6 种棋格覆盖保留完整 512×512 画布及源 alpha。 |
| 章节背景与首领画像 | 各 6 种，按章节整数 1–6 对应。画像依次为金钟玄龟、森林灵鹿、冰冠雪鸮、赤焰幼龙、磐山巨猪与日月双生兔。首领身份和规则由现有配置决定。 |
| 遗物 | 64 件。旧遗物按名称定位到已有 ID，追加遗物直接使用源清单的 `resource_id`。 |
| 消耗品 | 8 种。锤、染料、罗盘、棱镜与铃铛按对应语义使用。混沌骰子与双生骰子复用重排骰子图标。元素种子复用生长徽章。沙漏与净化晶石只保存在原始来源中。 |
| 奶油界面与棋盘托盘 | 10 张独立纹理。棋格底槽独立于托盘，血条底与填充独立。UI 面板保留宽高比和安全透明边，托盘保留原始 1254×1254 画布。 |
| 攻击与爆破 | 五行攻击、通用命中闪光是 6 张独立贴图。爆破按索引 0–7 在 444×444 透明画布上居中登记，`SpriteFrames` 动画名 `blast`，24 FPS，非循环。 |

参考图 `battle_concept.png` 仅保存在开发归档的原始素材目录，战斗场景使用独立背景、真实格子和原生节点。原始包中的 PNG 不随游戏界面读取。

可裁切的静态精灵按已核验的可见范围向外保留 3 个源像素，再在运行时纹理外围保留至少 4 个透明像素。已逐项查看 64 个遗物、棋子、强化、叠盖后的障碍、怪物、界面及全部爆破帧的检查图。公开版保留两张用于逐像素回归的原始图集和完整来源清单。完整原包、旧概念图和导入器留在私人开发归档。验证命令为 `godot --headless --path . --script res://tests/art_v1_test.gd`。

## 玉洞背景生成提示

> Use case: illustration-story. Asset type: full-bleed 16:9 landscape environment backdrop for the original Godot puzzle combat game Twin Boards. Paint only a low-detail stylized cartoon cavern shrine, with rounded, graphic stone shapes, dark evergreen and petrol-teal rock, a pale jade light beam falling into the upper-middle clearing, layered cliff silhouettes, hints of moss, and small warm lantern lights and jade crystal clusters near the outer edges. Eye-level view across an empty clearing as if facing a monster that will be composited later. Upper middle is an uncluttered softly lit space where a separate cartoon enemy will go. Lower middle is dark mostly empty floor where a separate square tile board will go. At both sides quiet large silhouettes preserve contrast for transparent HUD labels, while edges and upper corners frame the scene. Use flat painted shapes, restrained brush texture, cinematic foreground depth, and a limited teal/jade/gold palette, compatible with simple colorful cartoon sprites. No characters, no enemies, no people, no UI, no grid, no tiles, no lettering, no symbols, no logos, no watermarks. This is an environment plate, not a game screenshot.


## 第九阶段界面

沿用用户提供的五个元素敌人、六章首领、手绘背景、木框、遗物与道具。金币复用 `assets/art_v1/enhancements/gold.png`，发光轨迹复用 `enhancement_fx` 的黄金特效。美术包未提供独立的靴子图标，使用本项目的 Godot 矢量绘制节点 `scripts/ui/battle/step_icon.gd`。血条、描边和阴影由原生 StyleBox 与 GradientTexture2D 绘制。沿用原有 Noto Sans SC 字体和授权音效，无新增第三方素材。概念图仅供视觉对照。

## 第十一阶段音乐与声音

本阶段未下载第三方曲目。新增的 19 个 WAV 由 [原创合成脚本](tools/score.py) 的音符序列、振荡器、衰减包络和延迟声道生成，脚本仅使用 Python 标准库。以 24 kHz 双声道 16 位 PCM 保存，Godot 播放时混音。仅这些新增音频采用 [CC0 1.0 声明](assets/licenses/twin-boards-score.txt)，可随游戏与工程分发。可在工程根目录运行 `python tools/score.py` 重建音频。

| 用途 | assets/score/ 中的文件 | 来源 |
| --- | --- | --- |
| 菜单与选路、普通战斗、首领、商店、胜利 | menu、battle、boss、shop、victory | 同一主题的五段 16 小节配乐，分别为 84、108、124、93、100 BPM |
| 交换、落地、攻击、金币、遗物、跨盘 | swap、land、strike、coin、relic、relay | 原创合成音效 |
| 八种强化 | sharp、growth、bomb、twin、mirror、gold、echo、infection | 原创合成音效 |

另沿用 [Kenney Interface Sounds 的 CC0 音效](assets/licenses/kenney-interface-sounds.txt)，用于普通消除、无效操作、跨盘提示、购买和通关。调音入口为 `scripts/ui/soundscape.gd` 和 `scripts/ui/main.gd`。原美术、图标、字体及其他授权信息见上表。
