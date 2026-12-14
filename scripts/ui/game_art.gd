extends RefCounted

const Data = preload("res://scripts/core/game_data.gd")
const Campaign = preload("res://scripts/core/campaign_data.gd")
const NAMES := ["金", "木", "水", "火", "土"]
const COLORS := [Color("#ffda75"), Color("#81e5a1"), Color("#69cdfd"), Color("#ff8e83"), Color("#dcad85")]
const BACKS := [Color("#553b21"), Color("#1c4739"), Color("#184565"), Color("#5d2c3e"), Color("#49332f")]
const PLAYER_COLORS := [Color("#315d41"), Color("#704a79")]
const MONSTERS := ["鸣金甲灵", "青枝巡守", "澄渊水灵", "赤焰巡守", "磐土巨灵"]
const ELEMENT_DIR := "res://assets/elements/"
const TARGET_DIR := "res://assets/monsters/"
const RELIC_DIR := "res://assets/relics/"
const ART_LIBRARY := "res://assets/art_v1/art_library.tres"
const ELEMENT_IDS := ["metal", "wood", "water", "fire", "earth"]
const CONSUMABLE_FALLBACK := {
	"bell": "sun", "chaos_dice": "four", "compass": "trine", "dye": "water",
	"hammer": "blast", "prism": "bridge", "seed": "seed", "twin_dice": "stars",
}
const RELIC_ART := {"metal_stamp": "gold", "triad": "trine", "four_signs": "four", "chain_echo": "echo", "twin_sun": "sun", "twin_star": "stars", "adversity_moon": "moon", "fire_water": "bridge", "water_echo": "water", "twin_stamp": "twin", "blast_stamp": "blast", "wood_root": "root", "gold_seed": "seed", "element_aid": "aid"}
const ELEMENT_ART := ["metal.svg", "wood.svg", "water.svg", "fire.svg", "earth.svg"]
const TARGET_ART := ["metal.png", "wood.png", "water.png", "fire.png", "earth.png"]
const RARITIES := {
	"common": ["普通", "Common", Color("#b8c6db")],
	"rare": ["稀有", "Rare", Color("#89c7ff")],
	"epic": ["史诗", "Epic", Color("#c7a5ff")],
	"legendary": ["传说", "Legendary", Color("#ffdb85")],
}
static var textures: Dictionary = {}
static var _library: Resource


const Words = preload("res://scripts/ui/words.gd")

static func set_library(library: Resource) -> void:
	_library = library


static func texture(path: String) -> Texture2D:
	if not path.begins_with("res://"):
		return null
	if not textures.has(path):
		textures[path] = load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
	return textures[path]


static func element_art(element: int, catalog: Dictionary = {}) -> Texture2D:
	if element not in range(NAMES.size()):
		return null
	var custom := _definition_art(_indexed_definition(catalog, "elements", element))
	if custom != null:
		return custom
	var official := asset(&"elements", ELEMENT_IDS[element])
	return official if official != null else texture(ELEMENT_DIR + ELEMENT_ART[element])


static func monster_art(element: int, catalog: Dictionary = {}) -> Texture2D:
	if element not in range(NAMES.size()):
		return null
	var custom := _definition_art(_indexed_definition(catalog, "monsters", element))
	if custom != null:
		return custom
	var official := asset(&"enemies", ELEMENT_IDS[element])
	return official if official != null else texture(TARGET_DIR + TARGET_ART[element])


static func asset(category: StringName, key: Variant) -> Texture2D:
	if _library == null and ResourceLoader.exists(ART_LIBRARY):
		_library = load(ART_LIBRARY)
	return _library.find_texture(category, key) if _library != null else null


static func consumable_art(id: String) -> Texture2D:
	var official := asset(&"consumables", id)
	if official != null:
		return official
	return texture(RELIC_DIR + str(CONSUMABLE_FALLBACK[id]) + ".svg") if CONSUMABLE_FALLBACK.has(id) else null


static func panel_skin(key: String, corner: float, padding: Vector4, tint := Color.WHITE) -> StyleBoxTexture:
	var source := asset(&"ui", key)
	if source == null:
		return null
	var style := StyleBoxTexture.new()
	style.texture = source
	style.modulate_color = tint
	for side in range(4):
		style.set_texture_margin(side, corner)
		style.set_content_margin(side, padding[side])
	return style


static func ink_color(color: Color) -> Color:
	return color.darkened(0.56)


static func element_name(element: int, catalog: Dictionary = {}) -> String:
	return Words.t(_indexed_definition(catalog, "elements", element).get("name", NAMES[element])) if element in range(NAMES.size()) else ""


static func element_color(element: int, catalog: Dictionary = {}) -> Color:
	if element not in range(NAMES.size()):
		return Color.WHITE
	var value: Variant = _indexed_definition(catalog, "elements", element).get("color")
	return value if value is Color else COLORS[element]


static func element_plate(element: int, catalog: Dictionary = {}) -> Color:
	if element not in range(NAMES.size()):
		return Color("#263957")
	var configured := element_color(element, catalog)
	return BACKS[element] if configured == COLORS[element] else configured.darkened(0.69)


static func monster_name(element: int, catalog: Dictionary = {}, authoritative_name: String = "") -> String:
	if element not in range(MONSTERS.size()):
		return Words.t("守关者")
	var fallback: String = MONSTERS[element] if authoritative_name.is_empty() else authoritative_name
	return _indexed_definition(catalog, "monsters", element).get("name", fallback)


static func counter_name(monster: int, catalog: Dictionary = {}) -> String:
	return element_name(Data.counter_for(monster, catalog), catalog)


static func _indexed_definition(catalog: Dictionary, kind: String, index: int) -> Dictionary:
	var definitions: Array = catalog.get(kind, [])
	return definitions[index] if index >= 0 and index < definitions.size() else {}


static func _definition_art(definition: Dictionary) -> Texture2D:
	var source: Variant = definition.get("icon", definition.get("icon_path", ""))
	if source is Texture2D:
		return source
	return texture(source) if source is String else null


static func plate(bg: Color, edge: Color, thickness: int = 1, radius: int = 7) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(thickness)
	style.set_corner_radius_all(radius)
	return style


static func player_name(player: int) -> String:
	return Words.t("玩家 A") if player == 0 else Words.t("玩家 B")


static func coord_label(coord: Vector2i) -> String:
	return Words.t("第 %d 行·第 %d 列") % [coord.y + 1, coord.x + 1]



static func relic_info(id: String, catalog: Dictionary = {}) -> Dictionary:
	return catalog.get("relics", {}).get(id, Data.RELICS.get(id, {}))


static func relic_art(id: String, definition: Dictionary = {}, generic: bool = false) -> Texture2D:
	var custom := _definition_art(definition)
	if custom != null:
		return custom
	var official := asset(&"relics", id)
	if official != null:
		return official
	if RELIC_ART.has(id):
		return texture(RELIC_DIR + RELIC_ART[id] + ".svg")
	return texture(RELIC_DIR + "gold.svg") if generic else null


static func rarity_label(rarity: String, bilingual: bool = false) -> String:
	var labels: Array = RARITIES.get(rarity, [])
	if labels.is_empty():
		return ""
	return "%s · %s" % [labels[0], labels[1]] if bilingual and Words.language != "en" else Words.t(labels[0])


static func rarity_color(rarity: String) -> Color:
	var info: Array = RARITIES.get(rarity, [])
	return Color.WHITE if info.is_empty() else info[2]


static func relic_tooltip(relic: Dictionary) -> String:
	var lines := PackedStringArray([str(relic.get("name", ""))])
	var rarity := rarity_label(relic.get("rarity", ""), true)
	if not rarity.is_empty():
		lines.append(rarity)
	var tags: Variant = relic.get("tags", [])
	if (tags is Array or tags is PackedStringArray) and not tags.is_empty():
		lines.append(" · ".join(tags))
	lines.append(str(relic.get("description", "")))
	return "\n".join(lines)


static func relic_effect_text(effect: Dictionary) -> String:
	var amount: float = float(effect.get("amount", 0))
	var value := String.num(amount, 2)
	match str(effect.get("op", "")):
		"tile_add", "base":
			return Words.t("基础伤害 ") + ("+" if amount >= 0 else "") + value
		"add":
			return Words.t("加算倍率 ") + ("+" if amount >= 0 else "") + value
		"multiply", "tile_multiply":
			return Words.t("伤害 ×") + value
		"gold":
			return Words.t("金币 %+d") % int(amount)
		"steps":
			return Words.t("追加共享步数 +%d") % int(amount)
		"discount":
			return Words.t("少付 %d 金币") % absi(int(amount))
		"award_item":
			return Words.t("获得消耗品")
		"permanent_pool":
			return Words.t("永久强化生成池")
		"enhancement_params":
			return Words.t("强化参数生效")
		_:
			return Words.t("遗物生效")


static func special_info(id: String, catalog: Dictionary = {}) -> Dictionary:
	return catalog.get("specials", {}).get(id, Data.SPECIALS.get(id, {}))


static func special_name(id: String, catalog: Dictionary = {}) -> String:
	return special_info(id, catalog).get("name", Words.t("普通") if id.is_empty() else id)


static func damage_breakdown(elements: Array, untyped: int = 0, include_zero: bool = true, catalog: Dictionary = {}) -> String:
	var parts := PackedStringArray()
	for index in mini(NAMES.size(), elements.size()):
		var damage: int = elements[index]
		if include_zero or damage != 0:
			parts.append("%s %d" % [element_name(index, catalog), damage])
	if untyped != 0:
		parts.append(Words.t("无属性 %d") % untyped)
	return "  ".join(parts)


static func upgrade_summary(upgrades: Array) -> String:
	var counts := {}
	for upgrade: Dictionary in upgrades:
		var name: String = upgrade.get("name", upgrade.get("id", ""))
		counts[name] = int(counts.get(name, 0)) + 1
	var entries := PackedStringArray()
	for name: String in counts:
		entries.append(name if counts[name] == 1 else "%s ×%d" % [name, counts[name]])
	return " · ".join(entries)


static func boss_rule(boss: Dictionary, active: bool = false) -> String:
	if boss.is_empty():
		return ""
	var preview := Words.t("第 %d 章首领") % boss.chapter if boss.has("chapter") else Words.t("本章首领")
	return "%s · %s　%s" % [Words.t("首领战") if active else preview, boss.get("name", ""), boss.get("description", "")]


static func skill_summary(skills: Array, countdown: bool = false) -> String:
	var parts := PackedStringArray()
	for skill: Dictionary in skills:
		var name: String = skill.get("name", skill.get("id", ""))
		var next: int = skill.get("next_in", 0)
		parts.append(Words.t("%s %d 步") % [name, next] if countdown and next > 0 else name)
	return " · ".join(parts)


static func skill_details(skills: Array) -> String:
	var parts := PackedStringArray()
	for skill: Dictionary in skills:
		var detail := Words.t("%s · 每 %d 次有效共享交换 · %d 个目标") % [
			skill.get("name", ""), skill.get("every", 0), skill.get("count", 0),
		]
		if int(skill.get("duration", 0)) > 0:
			detail += Words.t(" · 持续 %d 步") % skill.duration
		if skill.has("health"):
			detail += Words.t(" · %d 层") % skill.health
		if skill.has("amount"):
			detail += Words.t(" · 基础伤害 −%d") % skill.amount
		if skill.has("radius"):
			detail += Words.t(" · 半径 %d 格") % skill.radius
		if int(skill.get("spread_every", 0)) > 0:
			detail += Words.t(" · 每 %d 步蔓延（上限 %d）") % [skill.spread_every, skill.get("spread_cap", 1)]
		detail += "\n" + str(skill.get("description", ""))
		parts.append(detail)
	return "\n\n".join(parts)


static func reward_details(reward: Dictionary) -> String:
	if reward.is_empty():
		return ""
	var earned: int = reward.get("earned_in_battle", 0)
	var total: int = reward.get("total", 0)
	var balance := int(reward.get("gold_before", 0)) + total
	var relic: int = reward.get("relic_bonus", 0)
	var added := Words.t("　遗物 %+d") % relic if relic != 0 else ""
	return Words.t("基础 +%d　路线 +%d　利息 +%d%s\n剩余基础 %d 步 +%d　战斗已入账 %+d\n结算到账 +%d　战斗总收入 %+d\n结算后金币 %d") % [
		reward.get("base", 0), reward.get("route", 0), reward.get("interest", 0), added,
		reward.get("remaining_base_steps", 0), reward.get("steps", 0), earned,
		total, total + earned, balance,
	]


static func item_details(item: Dictionary, catalog: Dictionary = {}) -> Dictionary:
	var id: String = item.get("id", "")
	return catalog.get("items", {}).get(id, Campaign.item(id)).merged(item, true)


static func encounter_code(snapshot: Dictionary) -> String:
	return "%d-%d" % [snapshot.get("chapter", 1), snapshot.get("chapter_stage", 1)]



# The laboratory can choose two independent mechanisms without a chapter.
static func guardian_chapter(boss: Dictionary, chapter: int) -> int:
	if boss.is_empty():
		return 0
	if chapter > 0:
		return chapter
	return {"element_wall": 1, "delay": 3, "resonance": 6, "chaos": 4,
		"enhanced_ban": 2, "basic_ban": 5, "adaptive": 1, "compression": 6}.get(boss.get("id", ""), 1)


static func guardian_name(chapter: int) -> String:
	return [Words.t("金钟玄龟"), Words.t("森林灵鹿"), Words.t("冰冠雪鸮"), Words.t("赤焰幼龙"), Words.t("磐山巨猪"), Words.t("日月双生兔")][clampi(chapter, 1, 6) - 1]
