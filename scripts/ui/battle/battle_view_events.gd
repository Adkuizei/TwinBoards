extends RefCounted

const NO_CELL := Vector2i(-1, -1)


static func wave_delta(wave: Dictionary, previous: Dictionary, side: int) -> Dictionary:
	var totals: Array = wave.get("damage", [0, 0])
	var elements: Array = wave.get("damage_by_element", [[], []])
	var old_totals: Array = previous.get("damage", [0, 0])
	var old_elements: Array = previous.get("damage_by_element", [[], []])
	var old_types: Array = old_elements[side]
	var own_types: Array = elements[side]
	var split: Array[int] = []
	for element in 5:
		split.append(int(own_types[element] if element < own_types.size() else 0)
			- int(old_types[element] if element < old_types.size() else 0))
	var gold: Array = wave.get("gold", [0, 0])
	var old_gold: Array = previous.get("gold", [0, 0])
	var untyped: Array = wave.get("untyped", [0, 0])
	var old_untyped: Array = previous.get("untyped", [0, 0])
	return {"damage": int(totals[side]) - int(old_totals[side]), "total": int(totals[side]),
		"elements": split, "untyped": int(untyped[side]) - int(old_untyped[side]),
		"gold": int(gold[side]) - int(old_gold[side])}
