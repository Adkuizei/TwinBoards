@tool
extends Resource

const Entry = preload("res://scripts/data/catalog_entry.gd")

@export var entries: Array[Entry] = []


func to_runtime() -> Dictionary:
	var rows := {}
	for entry: Entry in entries:
		if entry != null and not entry.id.is_empty() and not rows.has(entry.id):
			rows[entry.id] = entry.to_runtime()
	return rows

