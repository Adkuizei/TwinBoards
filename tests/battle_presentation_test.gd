extends "res://tests/ui_smoke.gd"

const LateRelay = preload("res://data/lab/late_relay.tres")
var _captured_long_wave := false
var _capture_prefix := "phase8"


func _run() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	var wide := "--wide" in OS.get_cmdline_user_args()
	root.size = Vector2i(1920, 1080) if wide else Vector2i(1216, 760)
	_capture_prefix = "phase8-wide" if wide else "phase8"
	if "--720p" in OS.get_cmdline_user_args():
		root.size = Vector2i(1280, 720)
		_capture_prefix = "ui9-1280"
	elif "--850p" in OS.get_cmdline_user_args():
		root.size = Vector2i(1360, 850)
		_capture_prefix = "ui9-1360"
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.get_node("GameSession")
	session.swap_time = 0.16
	session.wave_time = 0.40
	main.options.rate = 1.0
	main.options.skip = false
	main.options.reduced = false
	main._presentation_preferences_changed()
	_check(session.start_lab(LateRelay.to_runtime()), "native view uses the production late relay specification")
	await _settle_layout()
	if not main.battle.visible:
		quit(1)
		return
	var initial: Dictionary = session.snapshot()
	_check(initial.players[0].board == main.boards[0].rendered_cells, "the native board starts with exact authoritative tile IDs")
	var screen := root.get_visible_rect()
	var frame: Rect2 = main.boards[0].get_global_rect()
	var enemy_frame: Rect2 = main.enemy.get_global_rect()
	var partner_frame: Rect2 = main.partner.get_global_rect()
	_check(main.battle.get_global_rect().size == screen.size and not main.shell.visible,
		"the battle background fills the viewport without the legacy shell")
	_check(is_equal_approx(frame.size.x, frame.size.y) and is_equal_approx(frame.get_center().x, screen.get_center().x)
		and main.boards[0].tiles.size() == 100 and enemy_frame.end.y <= frame.position.y,
		"one centered 10 × 10 square fits below the enemy")
	_check(main.left_rail.get_global_rect().end.x <= frame.position.x
		and main.right_rail.get_global_rect().position.x >= frame.end.x
		and screen.encloses(partner_frame), "the rails and teammate fit outside the board")
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	root.push_input(tab, true)
	_check(main.battle.focused_player == 1 and main.boards[1].visible and not main.boards[0].visible
		and session.steps == initial.steps, "Tab changes the local viewpoint without a game command")
	main._render(session.snapshot(0, false))
	_check(not main.battle.focus_player(1) and not main.boards[1].can_input,
		"private LAN view permits only the assigned board")
	main._render(session.snapshot(0, true))
	_check(main.battle.focus_player(1) and not main.boards[1].can_input,
		"LAN observation can watch a teammate without commanding their board")
	main._render(session.snapshot())
	main.battle.focus_player(0)
	_check(main.battle.get_node("Progress/Chapter").text.contains(str(LateRelay.seed))
		and not main.enemy.get_node("Status/Rules/Skills").text.is_empty(), "seed and real enemy skill countdown are visible")
	await _shot(_capture_prefix + "-battle-ready")

	await _use_item(0, 0, true)
	await _use_item(0, 1, false)
	await _use_item(1, 0, true)
	_check(session.stage_moves == 0 and session.bonus_steps == 1
		and session.players[0].consumables[0].is_empty() and session.players[1].consumables[0].is_empty(),
		"real native item slots use prism, bell and hammer without spending a shared move")
	var published: Array[int] = []
	var ticks: Array[int] = []
	var samples: Array[int] = []
	session.state_changed.connect(func(snapshot: Dictionary) -> void:
		var wave: Dictionary = snapshot.get("wave", {})
		var index: int = wave.get("index", 0)
		if index > 0 and (published.is_empty() or index != published.back()):
			published.append(index)
			ticks.append(Time.get_ticks_msec())
			samples.append(Engine.get_frames_per_second())
			if index == 23 and capture and not _captured_long_wave:
				_capture_long_wave.call_deferred()
	)
	print("MOVIE start ", Engine.get_frames_drawn())
	var capture_motion := "--motion" in OS.get_cmdline_user_args()
	if capture_motion:
		DirAccess.make_dir_recursive_absolute("res://.godot/ui-check/ui9-motion")
		RenderingServer.frame_post_draw.connect(_save_motion)
	for turn in 3:
		published.clear()
		ticks.clear()
		samples.clear()
		var action := _pick_relay_move()
		if action.is_empty():
			_check(false, "fixed relay move is legal")
			break
		await _swap(action.side, action.from, action.to, true)
		if turn == 2:
			main.battle.focus_player(1)
		await _wait_for_waves()
	if capture_motion:
		await create_timer(0.38).timeout
		RenderingServer.frame_post_draw.disconnect(_save_motion)
		print("Motion frames ", _motion_frame)
	print("MOVIE end ", Engine.get_frames_drawn())
	var metrics: Dictionary = session.snapshot().lab_metrics
	_check(published == range(1, 24) and main.battle_effects.last_wave_index == 23,
		"all 23 authoritative waves reached the native effect layer in order")
	_check(metrics.longest_chain == 23 and metrics.peak_damage == [860, 98500]
		and metrics.capped_turns == 0 and metrics.saturated_turns == 0 and session.stage_moves == 3,
		"lab retains the phase-six peak, chain length and shared move count")
	var final: Dictionary = session.snapshot()
	var final_rng := [session.boards[0].rng.state, session.boards[1].rng.state]
	_check(main.boards[0].rendered_cells == final.players[0].board and main.boards[1].rendered_cells == final.players[1].board,
		"both native boards accurately settle to the final tile and overlay snapshots")
	if ticks.size() == 23:
		var duration := float(ticks[-1] - ticks[0]) / 1000.0
		print("PHASE8 23-wave presentation %.2fs, sampled FPS %d–%d" % [duration, int(samples.min()), int(samples.max())])
		_check(ticks[1] - ticks[0] > ticks[22] - ticks[21], "late waves accelerate compared with the first tier")
	main.battle.focus_player(1 - main.battle.focused_player)
	_check(main.battle_effects._live.is_empty(), "changing boards immediately clears transient actors")
	if capture:
		_check(_captured_long_wave, "the viewport captures the 23rd wave during its animation")
	await _replay_skipping(final, final_rng)
	quit(int(failures > 0))


func _capture_long_wave() -> void:
	await _shot(_capture_prefix + "-battle-23-waves")
	_captured_long_wave = true


func _replay_skipping(normal: Dictionary, normal_rng: Array) -> void:
	main.options.skip = true
	main._presentation_preferences_changed()
	if not session.start_lab(LateRelay.to_runtime()):
		_check(false, "skip-mode replay starts from the same lab spec")
		return
	await _use_item(0, 0, true)
	await _use_item(0, 1, false)
	await _use_item(1, 0, true)
	for turn in 3:
		var action := _pick_relay_move()
		if action.is_empty():
			break
		await _swap(action.side, action.from, action.to, true)
		await _wait_for_waves()
	var skipped: Dictionary = session.snapshot()
	_check(skipped.players == normal.players and skipped.lab_metrics == normal.lab_metrics
		and skipped.steps == normal.steps and skipped.stage_moves == normal.stage_moves
		and [session.boards[0].rng.state, session.boards[1].rng.state] == normal_rng,
		"skip and standard use identical HP, gold, moves, effects, board identities and RNG state")


func _pick_relay_move() -> Dictionary:
	var a: Dictionary = session.players[0]
	var b: Dictionary = session.players[1]
	var preferred := 0 if int(a.max_hp) - int(a.damage) >= int(b.max_hp) - int(b.damage) else 1
	for side in [preferred, 1 - preferred]:
		for pair: Array in session.boards[side].legal_swaps():
			if not session.boards[1 - side].is_locked(pair[0]) and not session.boards[1 - side].is_locked(pair[1]):
				return {"side": side, "from": pair[0], "to": pair[1]}
	return {}


func _use_item(side: int, slot: int, aimed: bool) -> void:
	main.battle.focus_player(side)
	await _settle_layout()
	var item_button: Button = main.right_rail.get_node("Items/Slot%d" % slot)
	var item_center := item_button.get_global_rect().get_center()
	_button(item_center, true)
	_button(item_center, false)
	if aimed:
		var board: PanelContainer = main.boards[side]
		var center: Vector2 = board.tiles[4 * board.dimension + 4].get_global_rect().get_center()
		_button(center, true)
		_button(center, false)
	await _wait_for_waves()


func _wait_for_waves() -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while session.locked and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(not session.locked, "the transaction returns input to the board")


var _motion_frame := 0

func _save_motion() -> void:
	var file := "res://.godot/ui-check/ui9-motion/frame%04d.jpg" % _motion_frame
	if root.get_texture().get_image().save_jpg(file, 0.94) != OK:
		failures += 1
	_motion_frame += 1
