extends RefCounted

enum Element { METAL, WOOD, WATER, FIRE, EARTH }

const GameConfig = preload("res://scripts/data/game_configuration.gd")
const DEFAULT_CONFIG = preload("res://data/game_configuration.tres")

static var DEFAULTS: Dictionary = DEFAULT_CONFIG.to_runtime("quick")
static var ELEMENTS: Array = DEFAULTS.elements
static var SPECIALS: Dictionary = DEFAULTS.special_catalog
static var POOL_UPGRADES: Dictionary = DEFAULTS.imprint_catalog
static var MONSTERS: Array = DEFAULTS.monsters
static var RELICS: Dictionary = DEFAULTS.relic_catalog


static func defaults(source: GameConfig = DEFAULT_CONFIG, mode: String = "quick") -> Dictionary:
	return (source if source != null else DEFAULT_CONFIG).to_runtime(mode)


static func relic(id: String, config: Dictionary = {}) -> Dictionary:
	return config.get("relic_catalog", RELICS).get(id, {})


static func specials(config: Dictionary = {}) -> Dictionary:
	return config.get("special_catalog", SPECIALS)


static func enhancement_relic_effects(id: String, config: Dictionary = {}) -> Array:
	return relic(id, config).get("enhancement_effects", [])


static func counter_for(monster: int, config: Dictionary = {}) -> int:
	var counters: Array = config.get("counter_elements", DEFAULTS.counter_elements)
	return counters[monster] if monster >= 0 and monster < counters.size() else -1


static func pool_upgrade(id: String, config: Dictionary = {}) -> Dictionary:
	var definition: Dictionary = config.get("imprint_catalog", POOL_UPGRADES).get(id, {})
	if definition.is_empty():
		return {}
	var upgrade := definition.duplicate(true)
	var prices: Dictionary = config.get("pool_upgrade_prices", {})
	var weights: Dictionary = config.get("pool_upgrade_weights", {})
	upgrade.price = maxi(0, int(prices.get(id, upgrade.price)))
	var amount := float(weights.get(id, upgrade.amount))
	upgrade.amount = maxf(amount, 0.0) if is_finite(amount) else float(definition.amount)
	return upgrade
