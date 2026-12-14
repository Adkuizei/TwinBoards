@tool
class_name TwinLabSide
extends Resource

@export var relics: Array[String] = []
## Repeat an imprint ID to stack purchases independently for this player.
@export var imprints: Array[String] = []
@export var items: Array[String] = []
@export_range(0, 4) var enemy: int = 0
@export_range(1, 10000000, 1, "or_greater") var hp: int = 2000
@export var skills: Array[String] = []
@export var boss: String
@export_range(0, 9999, 1, "or_greater") var gold: int = 7

@export_group("Generation pool")
## Empty arrays inherit the production values for all five elements.
@export var element_weights: Array[float] = []
@export var element_values: Array[int] = []
## A negative value inherits the production ordinary weight.
@export var normal_weight: float = -1.0
## Rows use indices 0–4 and contain weights keyed by enhancement ID. The empty ID means ordinary.
@export var special_weights: Dictionary = {}


func to_runtime() -> Dictionary:
	var pool := {}
	if not element_weights.is_empty():
		pool.element_weights = element_weights.duplicate()
	if not element_values.is_empty():
		pool.element_values = element_values.duplicate()
	if normal_weight >= 0.0:
		pool.normal_weight = normal_weight
	if not special_weights.is_empty():
		pool.special_weights = special_weights.duplicate(true)
	return {
		"relics": relics.duplicate(), "imprints": imprints.duplicate(), "items": items.duplicate(),
		"enemy": enemy, "hp": hp, "skills": skills.duplicate(), "boss": boss, "gold": gold, "pool": pool,
	}
