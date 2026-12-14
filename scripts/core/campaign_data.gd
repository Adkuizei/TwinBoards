extends RefCounted

const Data = preload("res://scripts/core/game_data.gd")
const STAGES_PER_CHAPTER := 4

static var SKILLS: Dictionary = Data.DEFAULTS.skill_catalog
static var BOSSES: Dictionary = Data.DEFAULTS.boss_catalog
static var ITEMS: Dictionary = Data.DEFAULTS.item_catalog
static var BOSS_ORDER: Array = Data.DEFAULTS.campaign_bosses
static var ENCOUNTERS: Array = Data.DEFAULTS.encounters


static func stages(config: Dictionary) -> Array:
	var overrides: Dictionary = config.get("campaign_stages", {})
	var rows: Array = config.get("encounters", ENCOUNTERS).duplicate(true)
	for index in rows.size():
		var definition: Dictionary = rows[index]
		if not definition.get("custom_route_rewards", false):
			definition.route_rewards = config.get("route_rewards", Data.DEFAULTS.route_rewards).duplicate()
		definition.merge(overrides.get(index + 1, overrides.get(str(index + 1), {})), true)
	return rows


static func skill(id: String, config: Dictionary = {}) -> Dictionary:
	return _configured(id, config.get("skill_catalog", SKILLS), config.get("campaign_skill_overrides", {}))


static func item(id: String, config: Dictionary = {}) -> Dictionary:
	var result := _configured(id, config.get("item_catalog", ITEMS), config.get("consumable_overrides", {}))
	if not result.is_empty():
		result.price = maxi(0, int(result.price))
	return result


static func boss_for(stage: int, seed_value: int, config: Dictionary = {}) -> Dictionary:
	var chapter := floori(float(stage - 1) / STAGES_PER_CHAPTER)
	var choices: Array = config.get("campaign_bosses", BOSS_ORDER)
	if choices.is_empty():
		choices = BOSS_ORDER
	if choices.is_empty():
		return {}
	var id: String = choices[posmod(seed_value + chapter, choices.size())]
	return boss(id, seed_value, chapter, config)


static func boss(id: String, seed_value: int, chapter: int, config: Dictionary = {}) -> Dictionary:
	var result := _configured(id, config.get("boss_catalog", BOSSES), config.get("campaign_boss_overrides", {}))
	if result.is_empty():
		return result
	var values: Array
	match id:
		"element_wall":
			var elements: Array = config.get("elements", Data.ELEMENTS)
			if int(result.element) not in range(elements.size()):
				result.element = posmod(seed_value ^ (chapter * 1433), elements.size())
			values = [str(elements[result.element].name), float(result.factor)]
		"delay":
			values = [float(result.first_factor), float(result.later_factor)]
		"compression":
			values = [int(result.steps)]
		_:
			values = [float(result.factor)]
	result.description = _describe(result.description, values)
	return result


static func _describe(template: String, values: Array) -> String:
	var result := template
	var cursor := 0
	for value: Variant in values:
		var token := "%s" if value is String else ("%d" if value is int else "%.2f")
		var at := result.find(token, cursor)
		if at < 0:
			continue
		var formatted: String = token % value
		result = result.substr(0, at) + formatted + result.substr(at + token.length())
		cursor = at + formatted.length()
	return result


static func _configured(id: String, catalog: Dictionary, overrides: Dictionary) -> Dictionary:
	if not catalog.has(id):
		return {}
	var definition: Dictionary = catalog[id].duplicate(true)
	definition.merge(overrides.get(id, {}), true)
	return definition
