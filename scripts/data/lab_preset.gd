@tool
class_name TwinLabPreset
extends Resource

const SideConfig = preload("res://scripts/data/lab_side.gd")

@warning_ignore("shadowed_global_identifier")
@export var seed: int = 6201
@export_range(1, 200, 1, "or_greater") var steps: int = 8
@export var side_a: SideConfig
@export var side_b: SideConfig


func to_runtime() -> Dictionary:
	return {"seed": seed, "steps": steps,
		"sides": [side_a.to_runtime() if side_a != null else {},
			side_b.to_runtime() if side_b != null else {}]}
