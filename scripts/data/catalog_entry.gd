@tool
extends Resource

@export var id: String
@export var display_name: String
@export_multiline var description: String
@export var parameters: Dictionary = {}


func to_runtime() -> Dictionary:
	var row := parameters.duplicate(true)
	row.id = id
	row.name = display_name
	if not description.is_empty():
		row.description = description
	return row

