extends "res://tests/solo_flow_test.gd"

func _run() -> void:
	capture = true
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.game
	session.swap_time = 0
	session.wave_time = 0
	await _settle_layout()
	await _shot("solo-menu")
	await _press(main.choices.get_node("Settings"))
	_check(main.options.visible, "open settings by mouse")
	main.options.hide()
	await _press(main.choices.get_node("Coop"))
	await _shot("solo-coop")
	await _press(main.choices.get_node("Lan"))
	_check(main.lobby.visible, "co-op offers LAN")
	await _press(main.lobby.get_node("Card/Stack/Back"))
	await _press(main.choices.get_node("Solo"))
	_check(main.solo and session.phase == "route", "mouse starts solo")
	if not main.solo:
		quit(1)
		return
	session.start(6201, "campaign")
	_draft()
	await _windows("routes", main.routes.get_node("Stack"))
	await _press(main.routes.get_node("Stack/Confirm"))
	_check(session.phase == "playing", "mouse enters battle")
	await _windows("battle", main.battle)
	var stable: Array = [session.revision,session.steps,session.boards[0].rng.state,session.boards[1].rng.state]
	await _key(KEY_V)
	_check(not main.battle.paired, "V focus")
	var old: int = main.battle.focused_player
	await _key(KEY_TAB)
	_check(main.battle.focused_player == 1-old, "Tab focuses opposite board")
	await _windows("focus", main.battle)
	await _press(main.battle.get_node("ViewMode"))
	_check(main.battle.paired and stable == [session.revision,session.steps,session.boards[0].rng.state,session.boards[1].rng.state], "mouse returns with no simulation changes")
	for attempt in 8:
		if session.phase != "playing":
			break
		var pair := _pick(false)
		await _swap(attempt % 2, pair[0], pair[1], true)
	if session.phase != "shop":
		_check(false, "expected shop")
		quit(1)
		return
	await create_timer(1.1).timeout
	await _windows("market", main.market.get_node("Stack"))
	await _press(main.market.get_node("Stack/Shops/P0/Finish"))
	_check(session.phase == "route" and session.stage == 2, "one mouse checkout")
	main.queue_free()
	await process_frame
	var preview = load("res://scenes/SoloPreview.tscn").instantiate()
	root.add_child(preview)
	main = preview.game
	session = preview.session
	await _settle_layout()
	await _windows("full", main.battle)
	preview.show_case(2)
	await _settle_layout()
	await _shot("solo-obstacles")
	preview.show_case(3)
	await _settle_layout()
	await _shot("solo-boss")
	preview.show_case(5)
	await create_timer(0.45).timeout
	await _shot("solo-rich")
	await _press(main.dual.belts[1].items.get_child(0))
	await _windows("aim", main.dual.belts[1].cancel)
	_check(not main.boards[0].can_input and main.boards[1].can_input, "targeting isolates the owning board")
	await _key(KEY_ESCAPE)
	_check(main.boards[0].can_input and main.boards[1].can_input, "escape restores both boards")
	print("SOLO LAYOUT failures ",failures)
	quit(int(failures > 0))


func _key(key: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.pressed = true
	root.push_input(ev,true)
	await _settle_layout()


func _press(button: Control) -> void:
	await _settle_layout()
	var p := button.get_global_rect().get_center()
	_hover(p)
	_button(p,true)
	_button(p,false)
	_hover(Vector2(3,3))
	await _settle_layout()


func _windows(label: String, content: Control) -> void:
	for resolution in [Vector2i(1920,1080), Vector2i(1360,850), Vector2i(1216,760), Vector2i(1280,720)]:
		for retry in 4:
			root.mode = Window.MODE_WINDOWED
			root.size = resolution
			await create_timer(0.19).timeout
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().get_size() == resolution:
				break
		var fits := root.get_visible_rect().encloses(content.get_global_rect())
		if label == "battle" or label == "full":
			for side in 2:
				var rect: Rect2 = main.boards[side].get_global_rect()
				fits = fits and root.get_visible_rect().encloses(rect) and is_equal_approx(rect.size.x, rect.size.y)
				fits = fits and not rect.intersects(main.dual.belts[side].get_global_rect())
				fits = fits and not rect.intersects(main.dual.packs[side].get_global_rect())
		_check(fits and root.get_texture().get_image().get_size() == resolution and content.is_visible_in_tree(), "%s in %s" % [label,resolution])
		await _shot("solo-%s-%d" % [label,resolution.x])
