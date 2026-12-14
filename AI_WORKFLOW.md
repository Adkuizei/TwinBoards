# AI-assisted production · AI 辅助开发流程

## Who made which decisions?

The project author set the premise, the shared-move constraint, the cooperative and solo goals, scope and visual references. The author directed iteration, chose what to retain and holds final playtest, aesthetic, licensing and publication decisions. There is no claim that the author hand-coded, painted or composed all of the deliverables.

AI assistance included substantial GDScript implementation, gameplay data and relic drafts, Godot scene work, simulation scripts, bug investigation, English localization, music and cue programming, QA automation and documentation. The art pack supplied for integration includes OpenAI ImageGen output. [Asset credits](ASSET_CREDITS.md) distinguish these images from the licensed fonts, icons, fallback assets and audio.

## A reproducible example

1. The author required one move to affect both boards and both guardians to fall. This defines success independently of total damage.
2. The build lab stores both loadouts and a seed in [late_relay.tres](data/lab/late_relay.tres). AI-assisted test code exercises the production rules rather than making a scoring approximation.
3. The [case report](BUILD_CASES.md) records a 23-wave chain. A full run of that fixture loses even with 180,691 damage on one side. Automated testing can demonstrate that result. A player has to judge whether it felt fair.
4. Release preparation compares recorded outcomes, tests replay after loading and keeps private material outside the source tree. A clean import, a scripted win and a human playtest answer different questions.

## 制作边界

作者提出双盘合作构想、规划阶段目标、给出玩法和美术方向、决定功能冻结范围并负责最终验收。AI 辅助编写代码、搭建场景、起草构筑和翻译、生成部分图像、编写音乐与音效合成程序、运行测试、整理文档与宣传素材。程序合成的 WAV 来自 [score.py](tools/score.py)。项目也使用独立授权的第三方素材。

封面和横幅由游戏贴图与文字在 Godot 中排版。战斗截图来自真实运行。演示中的长连锁使用固定构筑，不能代表日常频率。所有内容均在本地运行，游玩不需要调用生成式 AI 服务。
