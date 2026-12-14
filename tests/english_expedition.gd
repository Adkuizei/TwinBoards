extends "res://tests/solo_flow_test.gd"

var started := false
func _shot(label: String) -> void:
	if not started:
		started = true
		main.options.set_language(1)
	if label == "solo-win-campaign":
		main.outcome.get_node("Content/Stack/More").button_pressed=true
		await super._shot("en-final-report")
		main.outcome.get_node("Content/Stack/More").button_pressed=false
	if label in ["solo-route-campaign","solo-route-quick","solo-market-campaign","solo-win-campaign","solo-campaign-24","solo-campaign-04","solo-target"]:
		await super._shot("en-"+label)
