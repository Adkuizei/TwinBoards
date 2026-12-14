extends SceneTree

const MainScene = preload("res://scenes/Main.tscn")
const Data = preload("res://scripts/core/game_data.gd")
var main: Control
var session: Node
var failures := 0
var capture := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	root.size = Vector2i(1360, 850)
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.get_node("GameSession")
	# Historical behavior fixture, independent of the RC2 campaign.
	session.game_configuration=preload("res://data/phase6/game_configuration.tres")
	main._shared_rules=session.game_configuration
	await _settle_layout()
	await _shot("01-menu")
	main.menu.get_node("Stack/Choices/Options/Training").pressed.emit()
	await _settle_layout()
	_check(main.battle.visible and main.boards[0].tiles.size() == 100 and main.boards[1].tiles.size() == 100
		and main.boards[0].visible != main.boards[1].visible, "training keeps two 10 × 10 boards in one central view")
	await _shot("02-boards")
	var guide: Dictionary = main.state.training
	var training_steps: int = session.steps
	await _swap(0, guide.from, guide.to, true)
	await create_timer(1.8).timeout
	_check(session.steps == training_steps - 1 and session.players[0].damage > 100 and session.players[1].damage > 0, "native drag resolves training in one shared step")
	_check(main.messages.any(func(line: String): return line.contains("A → B") and line.contains("火水桥")), "A → B effect visible")
	_check(main.messages.any(func(line: String): return line.contains("B → A") and line.contains("水之回音")), "B → A effect visible")
	await _shot("03-cross-chain")

	await _verify_enhancement_training()
	main.battle.leave_requested.emit()
	await _settle_layout()
	session.start(20261202)
	session.swap_time = 0
	session.wave_time = 0
	await _settle_layout()
	var step_limit: int = session.config.steps
	for stage_number in range(1, 4):
		_check(main.routes.visible, "stage %d route screen" % stage_number)
		if stage_number == 1:
			await _shot("04-routes")
		_choose_routes()
		await _settle_layout()
		_check(main.battle.visible and session.steps == step_limit, "stage %d begins at %d steps" % [stage_number, step_limit])
		var moves := 0
		while session.phase == "playing" and moves < step_limit:
			var proposal := _pick(false)
			if proposal.is_empty():
				break
			await _swap(moves % 2, proposal[0], proposal[1], moves % 2 == 0)
			moves += 1
		var expected := "shop" if stage_number < 3 else "won"
		_check(session.phase == expected, "stage %d reaches %s after %d viewport mouse gestures (A %d / B %d damage)" % [
			stage_number, session.phase, moves, session.players[0].damage, session.players[1].damage,
		])
		if session.phase != expected:
			break
		if expected == "shop":
			await _settle_layout()
			if stage_number == 1:
				await _shot("05-shop")
				var shop: Control = main.market.get_node("Stack/Shops/P0")
				var owned_before: int = session.players[0].inventory.size()
				var partner_before: Array = session.players[1].inventory.duplicate()
				var offer_id: String = session.players[0].offers[0].id
				shop.pick(shop._select_offer(0))
				shop.pick(shop.bag.get_child(0))
				_check(session.players[0].inventory.size() == owned_before + 1 and session.players[1].inventory == partner_before, "purchase belongs to player A")
				shop.pick(shop.bag.get_child(0))
				shop.pick(shop.get_node("Satchel/Equip2"))
				_check(session.players[0].relics[2] == offer_id, "equip control moves purchased relic to slot 3")
				await _shot("06-build")
				await _verify_pool_offer(shop)
			for p in 2:
				main.market.get_node("Stack/Shops/P%d/Finish" % p).pressed.emit()

	if session.phase == "won":
		await _shot("07-won")
		main.outcome.get_node("Content/Stack/Again").pressed.emit()
		_check(session.phase == "route" and session.stage == 1, "victory starts a new run")
	session.balance_overrides = {"targets": [10000000], "steps": 1}
	session.start(113)
	_choose_routes()
	await _settle_layout()
	var invalid := _pick(true)
	if not invalid.is_empty():
		await _swap(1, invalid[0], invalid[1], false)
		_check(session.phase == "playing" and session.steps == 1 and str(main.battle.get_node("Caption/Notice").text).contains("未消耗"), "rejected click exchange is shown and keeps the step")
	var final_move := _pick(false)
	if not final_move.is_empty():
		await _swap(1, final_move[0], final_move[1], false)
		_check(session.phase == "lost" and main.outcome.visible, "last unmatched target shows failure")
		await _shot("08-lost")
		main.outcome.get_node("Content/Stack/Again").pressed.emit()
		_check(session.phase == "route", "failure can restart")
	await create_timer(2.4).timeout
	print("UI smoke finished with %d failure(s)" % failures)
	quit(int(failures > 0))


func _pick(want_invalid: bool) -> Array:
	var first: Variant = session.boards[0]
	var second: Variant = session.boards[1]
	var best := -1.0
	var candidate: Array = []
	for y: int in first.size:
		for x: int in first.size:
			var from := Vector2i(x, y)
			for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var to := from + direction
				if not first.valid_pair(from, to) or first.is_locked(from) or first.is_locked(to) or second.is_locked(from) or second.is_locked(to):
					continue
				var value := 0.0
				for i in 2:
					var board: Variant = first if i == 0 else second
					board.swap(from, to)
					var matches: Dictionary = board.matches()
					var damage := 0.0
					var weakness := Data.counter_for(session.players[i].monster)
					for coord: Vector2i in matches.cells:
						var tile: Dictionary = board.at(coord)
						damage += float(tile.value) * (float(session.config.counter_multiplier) if tile.element == weakness else 1.0)
					var hp: int = session.players[i].max_hp
					var deficit := maxi(0, hp - int(session.players[i].damage))
					value += damage * (1.0 + float(deficit) / hp if deficit > 0 else 0.02)
					board.swap(from, to)
				if value == 0 and want_invalid:
					return [from, to]
				if value > best and value > 0 and not want_invalid:
					best = value
					candidate = [from, to]
	return candidate


func _swap(player: int, from: Vector2i, to: Vector2i, drag: bool) -> void:
	main.battle.focus_player(player)
	await _settle_layout()
	var board: PanelContainer = main.boards[player]
	var from_point: Vector2 = board.tiles[from.y * board.dimension + from.x].get_global_rect().get_center()
	var to_point: Vector2 = board.tiles[to.y * board.dimension + to.x].get_global_rect().get_center()
	_button(from_point, true)
	if not drag:
		_button(from_point, false)
		_button(to_point, true)
	_button(to_point, false)
	await process_frame


func _button(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(event, true)


func _check(ok: bool, description: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", description])
	if not ok:
		failures += 1


func _settle_layout() -> void:
	await process_frame
	await process_frame


func _choose_routes() -> void:
	var opening: bool = main.state.get("opening_relic_selection", false)
	if opening:
		var right: Button = main.routes.get_node("Stack/Choices/P1/Stack/Opening/Choices/Relic0")
		_check(right.is_visible_in_tree(), "stage 1 shows the opening relic row")
		right.pressed.emit()
	for player in 2:
		var option: Button = main.routes.get_node("Stack/Choices/P%d/Stack/Option0" % player)
		option.pressed.emit()
	if opening:
		_check(session.phase == "route", "two route picks wait for the unfinished opening relic choice")
		main.routes.get_node("Stack/Choices/P0/Stack/Opening/Choices/Relic0").pressed.emit()
		_check(session.players[0].inventory.size() == 1 and session.players[1].inventory.size() == 1,
			"independent opening picks add one relic per player")


func _verify_enhancement_training() -> void:
	main.battle.leave_requested.emit()
	main.menu.get_node("Stack/Choices/Options/EnhancementTraining").pressed.emit()
	await _settle_layout()
	var guide: Dictionary = main.state.get("training", {})
	_check(not guide.is_empty() and main.battle.visible, "enhancement training opens its fixed board")
	if guide.is_empty():
		return
	var prior_steps: int = session.steps
	var observed: Array = []
	var record_wave := func(snapshot: Dictionary) -> void:
		var wave: Dictionary = snapshot.get("wave", {})
		for effect: Dictionary in wave.get("effects", []):
			if effect.source != effect.target and not effect.special.is_empty():
				observed.append(Vector2i(effect.source, effect.target))
	session.state_changed.connect(record_wave)
	await _swap(1, guide.from, guide.to, true)
	var deadline := Time.get_ticks_msec() + 6000
	while session.locked and Time.get_ticks_msec() < deadline:
		await create_timer(0.04).timeout
	session.state_changed.disconnect(record_wave)
	_check(session.steps == prior_steps - 1 and Vector2i(0, 1) in observed and Vector2i(1, 0) in observed,
			"enhanced relay crosses both directions and spends one step")
	main.battle.focus_player(0)
	var hp_label: Label = main.enemy.get_node("Status/Heading/HP")
	var hp: Dictionary = main.state.players[0]
	_check(hp_label.text.contains("%d / %d" % [hp.remaining_hp, hp.max_hp]) and hp_label.tooltip_text.contains("火"),
			"enemy HUD shows HP and element damage details in its tooltip")
	await _shot("09-enhancement-relay")


func _verify_pool_offer(shop: Control) -> void:
	var offers: Array = session.snapshot().players[0].offers
	var index := offers.find_custom(func(offer: Dictionary) -> bool: return Data.POOL_UPGRADES.has(offer.id))
	_check(index >= 0, "existing shop stock includes a permanent pool imprint")
	if index < 0:
		return
	var offer: Dictionary = offers[index]
	var old_gold: int = session.players[0].gold
	var old_inventory: Array = session.players[0].inventory.duplicate()
	var old_relics: Array = session.players[0].relics.duplicate()
	shop.pick(shop._select_offer(index))
	await _settle_layout()
	var detail = shop.get_node("Detail")
	_check(detail.text.contains("→") and detail.text.count("%") >= 4, "imprint shows before/after odds within the element and per refill")
	await _shot("10-imprint-preview")
	shop.pick(shop.get_node("Satchel/Seal"))
	_check(session.players[0].gold == old_gold - offer.price and session.players[0].inventory == old_inventory
			and session.players[0].relics == old_relics, "imprint purchase spends own gold and leaves relic inventory and slots alone")


func _shot(label: String) -> void:
	if not capture:
		return
	await _settle_layout()
	var neutral := InputEventMouseMotion.new()
	neutral.position = Vector2(4, 4)
	neutral.global_position = neutral.position
	root.push_input(neutral, true)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://.godot/ui-check")
	var result := root.get_texture().get_image().save_png("res://.godot/ui-check/" + label + ".png")
	_check(result == OK, "screenshot " + label)



