extends "res://tests/ui_smoke.gd"

func _run() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	root.size = Vector2i(1360, 850)
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.get_node("GameSession")
	main.options.skip = false
	main.options.rate = 1.0
	main.options.reduced = false
	main._presentation_preferences_changed()
	var setup := {"seed": 6201, "steps": 8, "sides": [
		{"enemy": 2, "hp": 5000, "skills": ["freeze"]},
		{"enemy": 1, "hp": 5000, "skills": ["curse"]},
	]}
	_check(session.start_lab(setup), "starts an ordinary native battle")
	await _settle_layout()
	await _shot("phase8-ordinary")
	var start_board: Array = main.boards[0].rendered_cells.duplicate(true)
	var invalid := _pick(true)
	if invalid.is_empty():
		_check(false, "ordinary seed includes a no-match exchange")
		quit(1)
		return
	await _swap(0, invalid[0], invalid[1], true)
	await create_timer(0.30).timeout
	_check(session.stage_moves == 0 and session.steps == 8 and main.boards[0].rendered_cells == start_board,
		"invalid exchange previews and rebounds without changing tile IDs or steps")
	_check(main.battle_effects.last_wave_index == 0, "invalid exchange produces no clear wave")
	var captured_hit := false
	for move_index in 2:
		var move := _pick(false)
		if move.is_empty():
			break
		await _swap(0, move[0], move[1], true)
		if move_index == 0:
			while session.locked and not captured_hit:
				await process_frame
				captured_hit = main.battle_effects.actors.get_children().any(func(node: Node) -> bool:
					return node is Label and node.get_theme_font_size("font_size") == 27 and node.text.begins_with("−"))
			await _shot("phase8-impact")
		await _settle_move()
	_check(session.stage_moves == 2, "two real exchanges spend two shared steps")
	var frozen := 0
	for tile: Dictionary in main.boards[0].rendered_cells:
		var overlays: Dictionary = tile.get("overlays", {})
		frozen += int(overlays.has("freeze") and tile.element >= 0)
	_check(frozen > 0 and main.boards[0].rendered_cells == session.snapshot().players[0].board,
		"enemy ice is visible over intact authoritative elements")
	await _shot("phase8-freeze")
	_check(captured_hit, "ordinary exchange creates a native floating damage number at impact")
	var full_events: Array = session.snapshot().board_events
	var private_events: Array = session.snapshot(0, false).board_events
	_check(full_events.any(func(event: Dictionary) -> bool: return event.target == 1 and event.coord.x >= 0)
		and private_events.all(func(event: Dictionary) -> bool: return event.target == 0 or event.coord.x < 0),
		"private snapshot hides remote enemy skill cells and keeps public countdown events")

	main.options.skip = true
	main._presentation_preferences_changed()
	var next := _pick(false)
	if not next.is_empty():
		await _swap(0, next[0], next[1], true)
		await _settle_move()
	_check(session.stage_moves == 3 and main.battle_effects._live.is_empty()
		and main.boards[0].rendered_cells == session.snapshot().players[0].board,
		"skip retains correct board state and unlocks without residual effects")
	main.battle.leave_requested.emit()
	await _settle_layout()
	_check(not main.battle.visible and main.battle_effects._live.is_empty(), "exit cancels the presentation layer")
	await _verify_private_relay()
	var key := InputEventKey.new()
	key.keycode = KEY_F8
	key.pressed = true
	root.push_input(key, true)
	await process_frame
	_check(main.options.visible and main.options.speed_picker.item_count == 4,
		"F8 opens the native animation and accessibility controls")
	main.options.hide()
	await _verify_boss_and_disconnect()
	print("PHASE8 FEEDBACK %s (%d)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(int(failures > 0))


func _settle_move() -> void:
	var deadline := Time.get_ticks_msec() + 12000
	while session.locked and Time.get_ticks_msec() < deadline:
		await process_frame


func _verify_private_relay() -> void:
	main.options.skip = false
	main._presentation_preferences_changed()
	session.start_training("enhancement")
	var audit := {"outgoing": 0, "incoming": 0, "leaks": 0}
	var observe := func(snapshot: Dictionary) -> void:
		if snapshot.wave.is_empty():
			return
		var projected: Dictionary = session.snapshot(0, false)
		for index in snapshot.wave.effects.size():
			var event: Dictionary = snapshot.wave.effects[index]
			var visible: Dictionary = projected.wave.effects[index]
			if event.source == 0 and event.target == 1:
				audit.outgoing += 1
				audit.leaks += int(visible.coord.x >= 0 or visible.element >= 0 or visible.has("target_tile_id"))
			elif event.source == 1 and event.target == 0:
				audit.incoming += 1
				audit.leaks += int(visible.origin.x >= 0 or visible.has("tile_id") or visible.coord != event.coord)
	var guide: Dictionary = session.snapshot().training
	session.state_changed.connect(observe)
	await _swap(0, guide.from, guide.to, true)
	await _settle_move()
	session.state_changed.disconnect(observe)
	_check(audit.outgoing > 0 and audit.incoming > 0 and audit.leaks == 0,
		"actual bilateral mirror relay backs private coordinates with authoritative snapshot redaction")


func _verify_boss_and_disconnect() -> void:
	var setup := {"seed": 6201, "steps": 8, "sides": [
		{"enemy": 2, "hp": 5000, "skills": ["freeze"], "boss": "delay"},
		{"enemy": 1, "hp": 5000, "skills": ["curse"]},
	]}
	if not session.start_lab(setup):
		_check(false, "independent Boss fixture starts")
		return
	var cast_at := [-1]
	var avatar: Control = main.enemy.get_node("Avatar")
	var observe := func(snapshot: Dictionary) -> void:
		for event: Dictionary in snapshot.board_events:
			if event.target == 0 and event.get("skill") == "freeze" and event.get("action") == "applied":
				if cast_at[0] < 0 and is_instance_valid(avatar._cast) and avatar._cast.is_running():
					cast_at[0] = snapshot.stage_moves
	session.state_changed.connect(observe)
	for move_index in 2:
		var pair := _pick(false)
		if pair.is_empty():
			break
		await _swap(0, pair[0], pair[1], true)
		var deadline := Time.get_ticks_msec() + 12000
		while session.locked and cast_at[0] < 0 and Time.get_ticks_msec() < deadline:
			await process_frame
	session.state_changed.disconnect(observe)
	_check(cast_at[0] == 2, "Boss portrait casts when the actual second shared exchange releases freeze")
	await _shot("phase8-boss-cast")
	session.mark_disconnected("表现验收 · 队友已离开")
	await create_timer(0.5).timeout
	_check(main.outcome.visible and not main.battle.visible and not session.locked
		and main.battle_effects._live.is_empty() and not avatar._cast.is_running(),
		"disconnect cancels the active Boss cast, effects and delayed transaction")
