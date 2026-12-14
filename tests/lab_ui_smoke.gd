extends "res://tests/ui_smoke.gd"

const Entry = preload("res://scenes/DeveloperLab.tscn")
const Fixture = preload("res://data/lab/relay.tres")
const PresetType = preload("res://scripts/data/lab_preset.gd")


func _run() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	root.size = Vector2i(1216, 760)
	var entry := Entry.instantiate()
	root.add_child(entry)
	main = entry.get_node("Main")
	session = main.get_node("GameSession")
	session.swap_time = 0
	session.wave_time = 0
	await _settle_layout()
	var form: MarginContainer = main.lab_panel
	var start: Button = form.get_node("Stack/Actions/Start")
	var restore: Button = form.get_node("Stack/Actions/Restore")
	var first: VBoxContainer = form.get_node("Stack/Sides/SideA")
	var second: VBoxContainer = form.get_node("Stack/Sides/SideB")
	_check(form.visible and not main.menu.visible and form.seed_input.text == str(Fixture.seed),
		"native developer entry opens the authored preset")
	_check(first.collect().boss.is_empty() and second.collect().boss == "delay", "the two sides load independent bosses")
	await _shot("phase6-lab-setup")
	form.seed_input.text = "文字"
	start.pressed.emit()
	_check(form.visible and form.status.text.contains("整数"), "invalid seed stays in the form")
	restore.pressed.emit()
	first._relics[1].select(first._relics[0].selected)
	start.pressed.emit()
	_check(form.visible and form.status.text.contains("重复"), "duplicate relic selection is rejected by authority validation")
	restore.pressed.emit()
	form.seed_input.text = "0"
	form.steps.value = 1
	first._hp.value = 10000000
	second._hp.value = 9000000
	first._gold.value = 16
	first._element_weights[3].value = 4.0
	first._element_values[3].value = 17.0
	first._special_weights[3].twin.value = 42.25
	first.get_child(1).current_tab = 1
	await _shot("phase6-lab-pool")
	start.pressed.emit()
	await _settle_layout()
	_check(main.battle.visible and not form.visible and main.state.lab and main.state.stage_count == 1,
		"the form opens the actual one-encounter battle scene")
	if session.phase != "playing":
		print("LAB UI FAIL before battle")
		quit(1)
		return
	var initial: Dictionary = session.snapshot()
	var left: Dictionary = initial.players[0]
	var right: Dictionary = initial.players[1]
	var left_pool: Dictionary = left.pool.elements[3]
	_check(initial.seed == 0 and initial.base_steps == 1 and initial.bonus_steps == 0
		and left.max_hp == 10000000 and right.max_hp == 9000000 and left.gold == 16,
		"seed zero, shared steps, HP and independent gold reach the authority")
	_check(left.monster == 1 and right.monster == 3 and left.enemy_skills[0].id == "vine"
		and right.enemy_skills[0].id == "freeze" and initial.lab_bosses[1].id == "delay",
		"independent enemy and boss setup is active")
	_check(left.relics[1] == "paired_oars" and right.relics[0] == "blast_stamp"
		and left.pool_upgrades.size() == 2 and right.pool_upgrades.size() == 2
		and left.consumables[1].id == "bell" and right.consumables[0].id == "hammer",
		"relics, stacked imprints and consumables are installed independently")
	_check(left_pool.base_damage == 17 and left_pool.weight >= 4.0 and left_pool.weights.twin >= 102.25
		and right.pool.elements[3].base_damage != 17, "manual generation weights and stacked imprint odds reach only the edited board")
	await _shot("phase7-lab-ordinary")
	main.right_rail.get_node("Items/Slot1").pressed.emit()
	await _settle_layout()
	_check(session.base_steps == 1 and session.bonus_steps == 1 and main.state.lab_metrics.turns == 1
		and main.state.players[0].consumables[1].is_empty(), "the inventory UI submits a real bell via production item resolution")
	var swap_count := 0
	while session.phase == "playing" and swap_count < 2:
		var pair := _pick(false)
		if pair.is_empty():
			break
		await _swap(swap_count, pair[0], pair[1], true)
		swap_count += 1
	var metrics: Dictionary = main.state.lab_metrics
	_check(session.phase == "lost" and main.outcome.visible and not main.market.visible,
		"shared steps end the fixture without entering a shop or expedition route")
	_check(metrics.turns == 3 and metrics.longest_chain > 0 and metrics.peak_damage.max() > 0
		and metrics.damage_gap == absi(int(main.state.players[0].damage) - int(main.state.players[1].damage)),
		"authority reports peak damage, chain and gap through the actual encounter")
	_check(main.outcome.get_node("Content/Stack/Details").text.contains("累计伤害差"),
		"metrics survive through the native result screen")
	await _shot("phase6-lab-outcome")
	main.outcome.get_node("Content/Stack/Again").pressed.emit()
	var reopened: Dictionary = session.snapshot()
	_check(reopened.lab and reopened.seed == 0 and reopened.players[0].board == left.board
		and reopened.players[1].board == right.board and reopened.lab_metrics.turns == 0,
		"retry exactly reproduces seed zero and clears previous metrics")
	main.battle.leave_requested.emit()
	_check(form.visible and form.seed_input.text == "0" and first._hp.value == 10000000,
		"returning to configuration retains edited controls")
	form.get_node("Stack/Actions/Close").pressed.emit()
	_check(main.menu.visible and not form.visible, "the laboratory returns to normal play")
	main.menu.get_node("Stack/Choices/Options/Lab").pressed.emit()
	var picker: OptionButton = form.preset_picker
	_check(form.visible and picker.item_count >= 4, "debug menu lists authored .tres test cases")
	var late_index := -1
	for index in picker.item_count:
		var resource: Resource = picker.get_item_metadata(index)
		if resource.resource_path.ends_with("/late_relay.tres"):
			late_index = index
			break
	_check(late_index >= 0, "late relay Resource appears in native selector")
	if late_index >= 0:
		picker.select(late_index)
		picker.item_selected.emit(late_index)
		var selected := load("res://data/lab/late_relay.tres") as PresetType
		_check(form.seed_input.text == str(selected.seed) and first.collect().relics == selected.side_a.relics,
			"selecting the late relay updates controls from the authored preset")
		_check(second.collect().skills == selected.side_b.skills,
			"preset keeps enemy skill order so simultaneous attacks replay with the same RNG sequence")
	print("LAB UI %s (%d failures), metrics %s" % ["PASS" if failures == 0 else "FAIL", failures, metrics])
	await create_timer(0.2).timeout
	entry.queue_free()
	await process_frame
	quit(int(failures > 0))
