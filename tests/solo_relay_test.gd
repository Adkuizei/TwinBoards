extends "res://tests/battle_presentation_test.gd"

var proof := {"ribbon": false, "slots": false, "right": false, "left": false}
var times: Array[int] = []
var frames: Array[int] = []
var order: Array[int] = []
var width := 1360
var monitor := false
var switches := 0

func _run() -> void:
	capture = true
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.is_valid_int():
			width = int(arg)
	var resolution := Vector2i(width, {1920:1080,1360:850,1216:760,1280:720}[width])
	root.size = resolution
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.game
	# Historical behavior fixture, independent of the RC2 campaign.
	session.game_configuration=preload("res://data/phase6/game_configuration.tres")
	main._shared_rules=session.game_configuration
	main.options.skip = false
	main.options.reduced = false
	main.options.rate = 1.0
	main._presentation_preferences_changed()
	DirAccess.make_dir_recursive_absolute("res://.godot/ui-check")
	await create_timer(0.3).timeout
	_check(session.start_lab(LateRelay.to_runtime()), "production fixture starts")
	main.battle.toggle_mode()
	await _settle_layout()
	await _shot("dual-%d-ready" % width)
	var bounds := root.get_visible_rect()
	var rig = main.dual
	_check(main.battle.paired and root.get_texture().get_image().get_size() == resolution, "native dual viewport " + str(resolution))
	for side in 2:
		var board = main.boards[side]
		var rect: Rect2 = board.get_global_rect()
		var foe: Rect2 = rig.foes[side].get_global_rect()
		var fits := bounds.encloses(rect) and is_equal_approx(rect.size.x, rect.size.y) and absf(rect.get_center().x - foe.get_center().x) <= 1.0
		for tile in board.tiles:
			fits = fits and rect.encloses(tile.get_global_rect())
			var p: Vector2 = tile.get_global_rect().get_center()
			_button(p, true)
			fits = fits and board.held == tile.coordinate
			_button(p, false)
			_button(p, true)
			_button(p, false)
		var hp: Rect2 = rig.foes[side].get_node("Status/Life").get_global_rect()
		var badges: Rect2 = rig.foes[side].get_node("Status/Rules").get_global_rect()
		var shared: Rect2 = rig.get_node("Steps/StepPlate").get_global_rect()
		_check(fits and board.tiles.size() == 100 and session.stage_moves == 0, "100 cell hit centers on %d: %s" % [side,rect])
		_check(not shared.intersects(hp) and not shared.intersects(badges), "HP and skills clear of steps " + str(side))
		_check(not rect.intersects(rig.packs[side].get_global_rect()) and not rect.intersects(rig.belts[side].get_global_rect()), "both rails clear of board " + str(side))
	_check(not main.boards[0].get_global_rect().intersects(main.boards[1].get_global_rect()), "boards separated")
	main.battle.mode_changed.connect(func(): switches += 1)
	session.state_changed.connect(_wave_event)
	await _use_item(0,0,true)
	await _use_item(0,1,false)
	await _use_item(1,0,true)
	_check(session.stage_moves == 0 and session.bonus_steps == 1 and session.players[0].consumables[0].is_empty() and session.players[1].consumables[0].is_empty(), "prism, bell and hammer from real side slots")
	monitor = true
	for turn in 3:
		times.clear()
		frames.clear()
		order.clear()
		var action := _pick_relay_move()
		if action.is_empty():
			quit(1)
			return
		await _swap(action.side,action.from,action.to,true)
		_check(session.locked and main.boards[0]._marks.size() == 2 and main.boards[1]._marks.size() == 2, "both endpoints light up during swap")
		if turn == 0 and "--defer" in args:
			main.battle.toggle_mode()
			_check(main.battle.paired and switches == 0, "defer while authoritative turn is locked")
		var limit := Time.get_ticks_msec() + 20000
		while session.locked and Time.get_ticks_msec() < limit:
			await process_frame
			_observe()
		_check(not session.locked, "returns input to both boards")
		if turn == 0 and "--defer" in args:
			var deadline := Time.get_ticks_msec() + 1800
			while switches == 0 and Time.get_ticks_msec() < deadline:
				await process_frame
			_check(not main.battle.paired and switches == 1 and not main.battle_effects.has_live_motion() and not main.dual.secondary.has_live_motion(), "deferred switch consumed exactly once")
			main.battle.toggle_mode()
			await _settle_layout()
	monitor = false
	await create_timer(0.55).timeout
	print("MOVIE end ",Engine.get_frames_drawn())
	var final: Dictionary = session.snapshot()
	var metrics: Dictionary = final.lab_metrics
	_check(order == range(1,24) and metrics.peak_damage == [860,98500] and session.stage_moves == 3, "23 waves and unchanged damage")
	_check(metrics.capped_turns == 0 and metrics.saturated_turns == 0, "no safeguard triggered")
	_check(final.players[0].board == main.boards[0].rendered_cells and final.players[1].board == main.boards[1].rendered_cells, "both end boards match authority")
	_check(proof.ribbon and proof.left and proof.right and proof.slots, "cross-board trail, attacks and relic motion " + str(proof))
	if times.size() == 23:
		var elapsed := (times[-1] - times[0]) / 1000.0
		print("DUAL %d | %.3fs | %.1f rendered fps | %d ms -> %d ms | chain %d | cross %d" % [width, elapsed, (frames[-1]-frames[0])/elapsed, times[1]-times[0],times[-1]-times[-2],metrics.longest_chain,metrics.cross_triggers])
		_check(times[1]-times[0] > times[-1]-times[-2], "late tier accelerates")
	if "--defer" in args:
		var rng := [session.boards[0].rng.state, session.boards[1].rng.state]
		await _replay_skipping(final, rng)
	main._render(session.snapshot(0,false))
	main.battle.toggle_mode()
	_check(not main.battle.paired and not main.dual.visible and not main.boards[1].visible and not main.boards[1].can_input, "private viewer cannot enter solo presentation")
	print("DUAL failures ", failures)
	quit(int(failures > 0))


func _wave_event(snapshot: Dictionary) -> void:
	if not monitor:
		return
	var index: int = snapshot.wave.get("index", 0)
	if index and (order.is_empty() or order.back() != index):
		order.append(index)
		times.append(Time.get_ticks_msec())
		frames.append(Engine.get_frames_drawn())
		if index == 23:
			_shot.call_deferred("dual-%d-23" % width)


func _observe() -> void:
	for side in 2:
		var layer = main.battle_effects if side == 0 else main.dual.secondary
		if is_instance_valid(layer._main_number):
			proof["left" if side == 0 else "right"] = true
		if not main.dual.packs[side]._feedback.is_empty():
			proof.slots = true
	if not proof.ribbon:
		for actor in main.battle_effects.actors.get_children():
			if actor is Line2D and actor.points.size() > 1 and absf(actor.points[0].x - actor.points[-1].x) > 160:
				proof.ribbon = true
				_capture_link()
				break


func _capture_link() -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.godot/ui-check/dual-%d-link.png" % width)


func _use_item(side: int, slot: int, aimed: bool) -> void:
	var belt = main.dual.belts[side]
	await _settle_layout()
	var center: Vector2 = belt.items.get_child(slot).get_global_rect().get_center()
	_button(center,true)
	_button(center,false)
	if aimed:
		var target: Vector2 = main.boards[side].tiles[44].get_global_rect().get_center()
		_button(target,true)
		_button(target,false)
	await _wait_for_waves()
