@tool
class_name TwinGameConfiguration
extends Resource

const Table = preload("res://scripts/data/catalog.gd")
const Relics = preload("res://scripts/data/relic_catalog.gd")
const Settings = preload("res://scripts/data/game_settings.gd")
const Encounter = preload("res://scripts/data/encounter_definition.gd")
const ELEMENT_IDS := ["metal", "wood", "water", "fire", "earth"]
const RARITIES := ["common", "rare", "epic", "legendary"]
const RULE_EVENTS := ["pool", "tile", "wave", "settle", "obstacle", "enhancement", "cross",
	"stage_start", "stage_clear", "item_used", "shop_open", "shop_buy", "shop_sell", "shop_refresh"]
const RULE_OPERATIONS := ["tile_add", "tile_multiply", "base", "add", "multiply", "gold",
	"steps", "grow", "stamp", "dye", "force", "obstacle_hit", "cleanse", "element_weight",
	"element_damage", "enhancement_weight", "enhancement_params", "permanent_pool", "discount", "award_item"]

@export var quick_settings: Settings
@export var expedition_settings: Settings
@export var elements: Table
@export var enhancements: Table
@export var imprints: Table
@export var enemies: Table
@export var enemy_skills: Table
@export var bosses: Table
@export var consumables: Table
@export var original_relics: Relics
@export var expanded_relics: Relics
@export var encounters: Array[Encounter] = []
@export var boss_order: Array[String] = []
@export_tool_button("校验配置") var validate_in_inspector: Callable = _show_validation


func to_runtime(mode: String) -> Dictionary:
	var settings := expedition_settings if mode == "campaign" else quick_settings
	if settings == null:
		return {}
	var result := settings.to_runtime()
	var element_catalog: Dictionary = _table(elements)
	result.elements = []
	for id in ELEMENT_IDS:
		result.elements.append(element_catalog.get(id, {}))
	result.monsters = []
	result.monsters.resize(ELEMENT_IDS.size())
	for enemy: Dictionary in _table(enemies).values():
		var index := int(enemy.get("element", -1))
		if index in range(result.monsters.size()):
			result.monsters[index] = enemy
	result.special_catalog = _table(enhancements)
	result.imprint_catalog = _table(imprints)
	result.skill_catalog = _table(enemy_skills)
	result.boss_catalog = _table(bosses)
	result.item_catalog = _table(consumables)
	result.campaign_bosses = boss_order.duplicate()
	result.relic_catalog = relic_entries(result.relic_price_by_rarity, bool(result.enable_expanded_relics))
	result.counter_elements = []
	result.element_weights = []
	result.element_values = []
	for element: Dictionary in result.elements:
		result.counter_elements.append(int(element.get("counter", -1)))
		result.element_weights.append(float(element.get("weight", 0)))
	if result.elements.any(func(element: Dictionary) -> bool: return element.has("base_damage")):
		for element: Dictionary in result.elements:
			result.element_values.append(int(element.get("base_damage", result.base_value)))
	result.encounters = []
	for encounter: Encounter in encounters:
		if encounter != null:
			result.encounters.append(encounter.to_runtime(result.route_rewards))
	if result.special_catalog.has("mirror") and not result.has("mirror_element"):
		result.mirror_element = int(result.special_catalog.mirror.get("params", {}).get("element", -1))
	return result


func relic_entries(prices: Dictionary, include_expanded: bool = true) -> Dictionary:
	var rows := {}
	for catalog: Relics in [original_relics, expanded_relics if include_expanded else null]:
		if catalog == null:
			continue
		for relic in catalog.entries:
			if relic != null and not relic.id.is_empty() and not rows.has(relic.id):
				rows[relic.id] = relic.as_relic(prices)
	return rows


func validation_errors() -> PackedStringArray:
	var issues := PackedStringArray()
	if quick_settings == null or expedition_settings == null:
		issues.append("Both modes require a settings resource.")
	var tables := {
		"elements": elements, "enhancements": enhancements, "imprints": imprints, "enemies": enemies,
		"skills": enemy_skills, "bosses": bosses, "consumables": consumables,
	}
	for group in tables:
		var table: Table = tables[group]
		if table == null:
			issues.append("%s is missing its catalog." % group)
		else:
			_validate_ids(table.entries, group, issues)
	var hazard_catalog := _table(enemy_skills)
	var boss_catalog := _table(bosses)
	var special_catalog := _table(enhancements)
	var item_catalog := _table(consumables)
	_validate_catalog_parameters(hazard_catalog, boss_catalog, special_catalog, item_catalog, issues)
	_validate_ids(encounters, "encounters", issues)
	if encounters.size() != 24:
		issues.append("The expedition requires 24 encounters.")
	for entry: Encounter in encounters:
		if entry == null:
			continue
		if entry.hp < 1 or entry.steps < 1 or entry.reward < 0 or entry.route_rewards.any(func(value: int) -> bool: return value < 0):
			issues.append("%s has invalid HP, steps or reward." % entry.id)
		for skill_id: String in entry.skills:
			if not hazard_catalog.has(skill_id):
				issues.append("%s references unknown skill %s." % [entry.id, skill_id])
	for id: String in boss_order:
		if not boss_catalog.has(id):
			issues.append("Unknown Boss in rotation: %s." % id)
	if boss_order.is_empty():
		issues.append("The Boss rotation is empty.")
	var full_relic_list := []
	if original_relics != null:
		full_relic_list.append_array(original_relics.entries)
	if expanded_relics != null:
		full_relic_list.append_array(expanded_relics.entries)
	_validate_ids(full_relic_list, "relics", issues)
	for relic in full_relic_list:
		if relic == null:
			continue
		if relic.rarity not in RARITIES or relic.price_override < -1:
			issues.append("%s has an invalid rarity or price." % relic.id)
		if not relic.is_legacy and relic.rules.is_empty():
			issues.append("%s does not define any rules." % relic.id)
		for rule: Dictionary in relic.rules:
			_validate_rule(relic.id, rule, special_catalog, item_catalog, issues)
	for settings: Settings in [quick_settings, expedition_settings]:
		if settings != null:
			_validate_settings(settings, issues)
	return issues


static func _validate_ids(entries: Array, category: String, issues: PackedStringArray) -> void:
	var ids := {}
	for entry in entries:
		if entry == null:
			issues.append("%s contains an empty entry." % category)
		elif entry.id.is_empty() or ids.has(entry.id) or not entry.id.is_valid_identifier():
			issues.append("%s includes an invalid or duplicate ID: %s." % [category, entry.id])
		else:
			ids[entry.id] = true


func _show_validation() -> void:
	var issues := validation_errors()
	if issues.is_empty():
		print("双生棋盘配置校验通过。")
	else:
		push_error("\n".join(issues))


func _validate_catalog_parameters(hazards: Dictionary, boss_rows: Dictionary, specials: Dictionary, items: Dictionary,
		issues: PackedStringArray) -> void:
	var element_rows := _table(elements)
	for id in ELEMENT_IDS:
		var row: Dictionary = element_rows.get(id, {})
		if not _valid_number(row.get("weight"), 0.0) or not _is_element(row.get("counter")):
			issues.append("%s needs a nonnegative weight and a counter from 0 to 4." % id)
		if row.has("base_damage") and not _valid_number(row.base_damage, 0.0):
			issues.append("%s has invalid base damage." % id)
	var enemy_elements := {}
	for row: Dictionary in _table(enemies).values():
		var element: Variant = row.get("element")
		if not _is_element(element) or enemy_elements.has(element):
			issues.append("%s has an invalid or duplicated enemy element." % row.id)
		else:
			enemy_elements[element] = true
	if enemy_elements.size() != ELEMENT_IDS.size():
		issues.append("Enemy definitions must cover each elemental index exactly once.")
	for row: Dictionary in _table(imprints).values():
		if not _is_element(row.get("element")) or not specials.has(row.get("property")) or not _valid_number(row.get("price"), 0.0) or not _valid_number(row.get("amount"), 0.0):
			issues.append("%s has an invalid imprint element, enhancement, price or weight." % row.id)
	for row: Dictionary in hazards.values():
		if not _valid_number(row.get("every"), 1.0) or not _valid_number(row.get("count"), 0.0) or not _valid_number(row.get("duration"), 0.0):
			issues.append("%s has an invalid enemy-skill interval, count or duration." % row.id)
	for row: Dictionary in boss_rows.values():
		var keys := ["first_factor", "later_factor"] if row.id == "delay" else (["steps"] if row.id == "compression" else ["factor"])
		for key in keys:
			if not _valid_number(row.get(key), 0.0):
				issues.append("%s has invalid %s." % [row.id, key])
	for row: Dictionary in specials.values():
		if not row.get("params") is Dictionary:
			issues.append("%s needs an enhancement parameter dictionary." % row.id)
	for row: Dictionary in items.values():
		if not _valid_number(row.get("price"), 0.0) or row.get("target") not in ["none", "cell", "pair"]:
			issues.append("%s has an invalid consumable price or target." % row.id)
		if row.id == "seed" and not specials.has(row.get("property")):
			issues.append("seed references an unknown enhancement.")
		if row.id == "hammer" and not _valid_number(row.get("obstacle_damage"), 1.0):
			issues.append("hammer requires positive obstacle damage.")
		if row.id == "bell" and not _valid_number(row.get("extra_steps"), 0.0):
			issues.append("bell requires a nonnegative extra-step value.")


func _validate_settings(settings: Settings, issues: PackedStringArray) -> void:
	var label := settings.resource_name
	var catalog := relic_entries(settings.relic_price_by_rarity, settings.enable_expanded_relics)
	for rarity in RARITIES:
		if not _valid_number(settings.relic_price_by_rarity.get(rarity), 0.0) or not _valid_number(settings.relic_rarity_weights.get(rarity), 0.0):
			issues.append("%s has an invalid price or draw weight for %s." % [label, rarity])
	for ids in [settings.opening_relic_pool, settings.relic_shop_pool]:
		for id in ids:
			if not catalog.has(id):
				issues.append("%s references an unavailable relic: %s." % [label, id])
	if settings.targets.is_empty() or settings.targets.any(func(hp: int) -> bool: return hp < 1):
		issues.append("%s requires positive quick-mode HP targets." % label)
	if settings.board_size < 3 or settings.board_size > 20 or settings.steps < 1 or settings.relic_slots < 1 or settings.relic_slots > 5:
		issues.append("%s has invalid board size, steps or relic slots." % label)
	if settings.step_reward_interval < 1 or settings.gold_tile_reward < -1 or settings.interest_divisor < 1 or settings.sell_rate < 0.0 or settings.sell_rate > 1.0:
		issues.append("%s has invalid gold reward, interest divisor or resale rate." % label)
	for value in [settings.cascade_bonus, settings.counter_multiplier, settings.resistance_multiplier, settings.normal_weight,
			settings.starting_gold, settings.refresh_cost, settings.interest_cap, settings.clear_gold, settings.base_value]:
		if not _valid_number(value, 0.0):
			issues.append("%s contains a negative or nonfinite balance parameter." % label)
			break


static func _validate_rule(id: String, rule: Dictionary, specials: Dictionary, items: Dictionary,
		issues: PackedStringArray) -> void:
	var op: Variant = rule.get("op")
	if rule.get("on") not in RULE_EVENTS or op not in RULE_OPERATIONS or not _valid_number(rule.get("limit", 0), 0.0):
		issues.append("%s has an unsupported rule event, operation or limit." % id)
	if rule.get("target", "self") not in ["self", "ally"] or rule.get("limit_scope", "turn") not in ["turn", "stage", "run"]:
		issues.append("%s has an invalid rule target or limit scope." % id)
	if not rule.get("when", {}) is Dictionary or not _valid_number(rule.get("amount", 0), -INF):
		issues.append("%s has invalid rule conditions or amount." % id)
	if op == "award_item" and not items.has(rule.get("item")):
		issues.append("%s awards an unknown consumable." % id)
	if op in ["stamp", "enhancement_weight"] and not specials.has(rule.get("property")):
		issues.append("%s references an unknown enhancement." % id)


static func _valid_number(value: Variant, minimum: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= minimum


static func _is_element(value: Variant) -> bool:
	return value is int and value in range(ELEMENT_IDS.size())


static func _table(table: Table) -> Dictionary:
	return table.to_runtime() if table != null else {}

