@tool
class_name TwinRelicDefinition
extends "res://scripts/data/catalog_entry.gd"

@export_enum("common", "rare", "epic", "legendary") var rarity: String = "common"
## -1 uses this mode's rarity price. A zero price explicitly makes the relic free.
@export_range(-1, 500, 1, "or_greater") var price_override: int = -1
@export var is_legacy: bool = false
@export var rules: Array[Dictionary] = []


func as_relic(prices: Dictionary) -> Dictionary:
	var row := to_runtime()
	row.rarity = rarity
	row.is_legacy = is_legacy
	row.price = price_override if price_override >= 0 else int(prices.get(rarity, 0))
	row.rules = rules.duplicate(true)
	return row

