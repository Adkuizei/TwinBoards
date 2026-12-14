@tool
extends Resource

@export_group("Board and scoring")
@export_range(3, 20) var board_size: int = 10
@export_range(1, 200) var steps: int = 8
@export var targets: Array[int] = []
@export_range(0, 1000, 1, "or_greater") var base_value: int = 10
@export_range(0.0, 10.0, 0.05, "or_greater") var counter_multiplier: float = 1.5
@export_range(0.0, 10.0, 0.05, "or_greater") var resistance_multiplier: float = 1.0
@export var element_resistances: Dictionary = {}
@export_range(0.0, 5.0, 0.05, "or_greater") var cascade_bonus: float = 0.5
@export_range(1, 128) var wave_cap: int = 48
@export_range(1, 2000) var max_effects_per_wave: int = 200
@export_range(0.0, 1000.0, 1.0, "or_greater") var normal_weight: float = 100.0
@export var special_weights: Dictionary = {}
@export var enhancement_params: Dictionary = {}

@export_group("Economy")
@export_range(0, 1000, 1, "or_greater") var starting_gold: int = 7
@export_range(0, 1000, 1, "or_greater") var clear_gold: int = 5
@export var route_rewards: Array[int] = [2, 3, 4]
## -1 uses the base gold enhancement parameter.
@export_range(-1, 100, 1, "or_greater") var gold_tile_reward: int = -1
@export_range(1, 8) var step_reward_interval: int = 1
@export_range(0, 100, 1, "or_greater") var base_step_reward: int = 0
@export_range(1, 100, 1, "or_greater") var interest_divisor: int = 5
@export_range(0, 100, 1, "or_greater") var interest_cap: int = 0
@export_range(0, 100, 1, "or_greater") var refresh_cost: int = 2
@export_range(0.0, 1.0, 0.05) var sell_rate: float = 0.5
@export_range(0, 100, 1, "or_greater") var sell_min: int = 1
@export var relic_price_by_rarity: Dictionary = {}
@export var relic_rarity_weights: Dictionary = {}
@export var relic_prices: Dictionary = {}
@export var pool_upgrade_prices: Dictionary = {}
@export var pool_upgrade_weights: Dictionary = {}

@export_group("Stock and loadout")
@export var enable_expanded_relics: bool = false
## Empty makes all relics enabled for this mode eligible for the shop.
@export var relic_shop_pool: Array[String] = []
@export_range(1, 5) var relic_slots: int = 5
@export_range(1, 12) var shop_size: int = 4
@export_range(0, 4) var shop_imprint_count: int = 1
@export_range(0, 3) var consumable_slots: int = 0
@export_range(0, 6) var campaign_item_offer_count: int = 0
@export var opening_relic_selection: bool = true
@export_range(1, 3) var opening_relic_choices: int = 3
@export var opening_relic_pool: Array[String] = []
@export var extra_rules: Dictionary = {}


func to_runtime() -> Dictionary:
	var values := extra_rules.duplicate(true)
	for property in get_property_list():
		var key: String = property.name
		if key in ["resource_local_to_scene", "resource_path", "resource_name", "resource_scene_unique_id", "script", "extra_rules"]:
			continue
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property.usage) & PROPERTY_USAGE_STORAGE:
			var value: Variant = get(key)
			values[key] = value.duplicate(true) if value is Array or value is Dictionary else value
	return values

