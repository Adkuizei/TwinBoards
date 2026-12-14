extends RefCounted


static func summarize(transaction: Dictionary) -> Dictionary:
	var cross := _cross_count(transaction.get("board_events", []))
	var waves: Array = transaction.waves
	for wave: Dictionary in waves:
		cross += _cross_count(wave.effects)
	return {
		"damage": transaction.damage.duplicate(), "waves": waves.size(), "cross": cross,
		"gold": transaction.gold.duplicate(), "capped": transaction.capped,
		"limited": transaction.safety_limited, "reshuffled": transaction.reshuffled,
		"numeric_saturated": transaction.get("numeric_saturated", false),
	}


static func _cross_count(events: Array) -> int:
	var count := 0
	for event: Dictionary in events:
		var source: int = event.get("source", -1)
		var target: int = event.get("target", -1)
		if source >= 0 and target >= 0 and source != target:
			count += 1
	return count
