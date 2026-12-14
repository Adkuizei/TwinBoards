# 棋局配置资源

在 Godot 中打开 `scenes/Main.tscn`，选中 `GameSession`。检查器的 `Game Configuration` 默认指向 `res://data/rc2/lean.tres`。从这个入口可以查看测试配置、各类目录和 24 场远征。资源末尾的 **校验配置** 按钮会把问题写到 Godot 的输出面板。调参后重新开始一局，让主机重新载入配置。本地双人使用同一份配置，联机界面显示主机下发的名称、数值与商店报价。

| 资源 | 可调整的内容 |
| --- | --- |
| `rc2/lean.tres` | 正式远征入口。对应子目录含 24 个遭遇、settings.tres、原始遗物索引及黄金相关参数。其余 rc2 资源只供模拟对照。 |
| `quick.tres`、`expedition.tres` | 内部短流程夹具和第五阶段远征基线。 |
| `phase6/expedition.tres` | RC1 历史远征资源，只比基线增加一格遗物货位。 |
| `phase6/refresh_configuration.tres` | 低刷新费的对照资源。 |
| `lab/*.tres` | 开发者实验室的双方配装、生成池、敌人与种子预设。 |
| `encounters/01.tres` 至 `24.tres` | 每场生命、共享基础步数、通关基础奖励、技能与路线奖励候选。 |
| `elements.tres`、`enhancements.tres`、`imprints.tres` | 五行名称、颜色、图标与克制关系，强化属性、生成池印记。 |
| `enemies.tres`、`enemy_skills.tres`、`bosses.tres`、`consumables.tres` | 守关者、技能、首领规则、消耗品。修改技能参数后可从路线或战斗技能提示查看结果。 |
| `relics/original.tres`、`relics/expanded.tres` | 14 件原有遗物与 50 件远征追加遗物。RC2 从 rc2/lean/original.tres 引用黄金种子的本轮参数。 |

## 增删单件遗物

1. 在 FileSystem 中打开 `data/relics/new`。复制一件机制相近的资源，或新建一个 `TwinRelicDefinition` Resource 并保存为 `.tres`。
2. 在检查器设置唯一的 `Id`、`Display Name`、`Description` 与 `Rarity`。可用稀有度为普通（Common）、稀有（Rare）、史诗（Epic）、传说（Legendary）。默认价格为 4、5、6、7 金币，可在各模式的 `Relic Price By Rarity` 改动。`Price Override` 为 `-1` 时继承对应档位，其他非负值是单件定价。
3. 在 `Parameters` 添加可选 `tags` 数组及 `icon`（本项目内的纹理路径）。没有独立图标时，界面使用现有符号和名称。编辑 `Rules` 数组中的字典，让名称、说明与实际效果一致。
4. 打开 `data/relics/expanded.tres`，将资源拖进检查器的 `Entries`。从数组移除即可停止抽取。删除前检查模式的 `Relic Shop Pool`、`Opening Relic Pool` 与其他目录是否还引用该 ID。远征的 `Relic Rarity Weights` 控制各档位的相对抽取权重。

## 遗物规则字典

每项规则包含 `on`（触发时点）、`op`（效果）、`when`（条件字典）和 `amount`（数值）。板面效果还可指定 `target`（自己 `self` 或队友 `ally`）、`select`（对应格 `origin`、邻格 `neighbors`、顺序选 `any` 或按本局种子随机 `random`）、`count` 与 `radius`。元素编号为金、木、水、火、土，对应 0 至 4。支持的元素动态目标包括触发来源 `source` 与目标守关者的克制属性 `counter`。

| 机制 | 常用触发与效果 |
| --- | --- |
| 元素、克制、强化消除 | `tile` 搭配 `tile_add`、`tile_multiply`、`gold`。可按 `element`、`property`、`enhanced`、`weakness`、`natural` 或 `forced` 筛选。 |
| 波次、双盘协作与结算 | `wave`、`settle` 搭配 `base`、`add`、`multiply`。可限制 `run_min`、`own_min`、`ally_min`、`wave_min`、`both` 和 `overlap`。 |
| 棋盘操作、障碍与跨盘 | `cross`、`wave`、`obstacle` 可接 `grow`、`stamp`、`dye`、`force`、`obstacle_hit`、`cleanse`。用 `direction` 区分发出（`out`）和收到（`in`）的跨盘效果。 |
| 生成池与参数 | `pool` 可调整 `element_weight`（乘算）、`enhancement_weight` 与 `element_damage`（加算）。`enhancement` 的 `enhancement_params` 接受 `params` 覆盖和 `params_add` 数值增量。符合条件的 `permanent_pool` 会累积整局生成池变化。 |
| 金币、商店、道具与步数 | `stage_start`、`stage_clear`、`shop_open`、`shop_buy`、`shop_sell`、`shop_refresh`、`item_used` 支持适用的 `gold`、`discount`、`award_item` 与 `steps`。道具 ID 写在规则的 `item` 字段。 |

`limit` 省略或为 0 表示规则不另设次数限制，仍受棋局结算的保护上限约束。有上限时用 `limit_scope` 指定单次结算 `turn`、单场 `stage` 或整局 `run`。不同规则默认各自计数。新增叠加、经济或负收益规则时，建议先以固定种子验证触发次数、效果数值和商店余额。

黄金强化的默认金币来自 `enhancements.tres`。模式参数 `Gold Tile Reward` 为 -1 时继承该值，设置非负值时单独覆盖。远征默认覆盖为 2。
