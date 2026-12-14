extends HBoxContainer

## A replay of the published reward. Never grants money or blocks purchases.
@export var line_time := 0.21
var tally: Tween

const Words = preload("res://scripts/ui/words.gd")

func present(reward: Dictionary, animate: bool) -> void:
	if tally:
		tally.kill()
	visible = not reward.is_empty()
	if not visible:
		return
	var initial := int(reward.get("gold_before", 0))
	var end := initial + int(reward.get("total", 0))
	var parts := PackedStringArray()
	var labels := {"base": Words.t("基础"), "route": Words.t("路线"), "steps": Words.t("余步"), "interest": Words.t("利息"), "relic_bonus": Words.t("遗物")}
	var current := initial
	$Breakdown.text = ""
	$Balance.text = str(initial)
	if animate:
		tally = create_tween()
	for key: String in labels:
		var amount := int(reward.get(key, 0))
		if key == "relic_bonus" and not amount:
			continue
		parts.append("%s%+d" % [labels[key], amount])
		if animate:
			tally.tween_callback(_reveal.bind("  ".join(parts)))
			tally.tween_method(_number, float(current), float(current + amount), line_time)
		current += amount
	if animate:
		tally.tween_callback(_number.bind(float(end)))
	else:
		$Breakdown.text = "  ".join(parts)
		_number(end)


func _reveal(line: String) -> void:
	$Breakdown.text = line
	$Icon.pivot_offset = $Icon.size / 2.0
	$Icon.scale = Vector2.ONE * 1.18
	create_tween().tween_property($Icon, "scale", Vector2.ONE, line_time)


func _number(value: float) -> void:
	$Balance.text = "→ " + str(roundi(value))
