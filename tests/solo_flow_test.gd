extends "res://tests/campaign_ui_smoke.gd"

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	capture = "--capture" in args
	root.size = Vector2i(1360, 850)
	DirAccess.make_dir_recursive_absolute("res://.godot/ui-check")
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.game
	# Historical behavior fixture, independent of the RC2 campaign.
	session.game_configuration=preload("res://data/phase6/game_configuration.tres")
	main._shared_rules=session.game_configuration
	session.swap_time = 0
	session.wave_time = 0
	await _settle_layout()
	await _shot("solo-menu")
	for mode: String in ["campaign", "quick"]:
		var campaign := mode == "campaign"
		var total := 24 if campaign else 3
		var seed_id := 6201 if campaign else 20261202
		for param in args:
			if campaign and param.is_valid_int():seed_id=int(param)
		if "--en" in args: main.options.set_language(1)
		var shared = session.game_configuration
		if campaign: main.choices.get_node("Solo").pressed.emit()
		else: main.start_solo("quick")
		_check(main.solo and main.state.run_mode == mode and session.phase == "route", "solo entry " + mode)
		_check(shared == session.game_configuration, "solo inherits the co-op configuration")
		session.start(seed_id, mode)
		if not main.solo:
			quit(1)
			return
		for level in range(1, total + 1):
			_draft()
			if level == 1:
				await _shot("solo-route-" + mode)
			main.routes.get_node("Stack/Confirm").pressed.emit()
			await _settle_layout()
			_check(session.phase == "playing" and main.battle.paired, "one route confirmation opens both boards")
			if session.phase != "playing":
				quit(1)
				return
			if level in [1, 4, 24]:
				await _shot("solo-%s-%02d" % [mode, level])
			if level == 1:
				await _inspect_views()
			if level == 2 and campaign:
				await _spend_item()
			var turns := 0
			while session.phase == "playing" and turns < 20:
				var pair := _pick(false)
				if pair.is_empty():
					break
				await _swap(turns % 2, pair[0], pair[1], turns % 2 == 0)
				turns += 1
			var expected := "shop" if level < total else "won"
			_check(session.phase == expected, "%s %d/%d %s after %d swaps, damage %d/%d" % [mode,level,total,session.phase,turns,session.players[0].damage,session.players[1].damage])
			if session.phase != expected:
				quit(1)
				return
			if level < total:
				await _settle_layout()
				var finish: Button = main.market.get_node("Stack/Shops/P%d/Finish"%main.shop_side)
				_check(finish.is_visible_in_tree() and root.get_visible_rect().encloses(finish.get_global_rect()), "one reachable checkout")
				if level == 1:
					await create_timer(1.1).timeout
					await _shot("solo-market-" + mode)
					if "--sample" in args:
						quit(int(failures > 0))
						return
				for side in 2:
					var shop: Control = main.market.get_node("Stack/Shops/P%d" % side)
					var other: Dictionary = session.players[1 - side].duplicate(true)
					if campaign:
						_buy(shop, side, "upgrade")
						if "" in session.players[side].relics:
							_buy(shop, side, "relic")
						if level == 1 and side == 0:
							_buy(shop, side, "item")
					elif level == 1 and side == 0:
						shop.pick(shop._select_offer(0))
						shop.pick(shop.bag.get_child(0))
						shop.pick(shop.bag.get_child(0))
						shop.pick(shop.get_node("Satchel/Equip2"))
						await _verify_pool_offer(shop)
					_check(other.gold == session.players[1-side].gold and other.inventory == session.players[1-side].inventory and other.consumables == session.players[1-side].consumables, "purchases do not touch other wallet or bag")
				main.market.get_node("Stack/Shops/P%d/Finish"%main.shop_side).pressed.emit()
				_check(session.phase == "route" and session.stage == level + 1, "single confirmation advances once")
		await _shot("solo-win-" + mode)
		main.outcome.get_node("Content/Stack/Again").pressed.emit()
		_check(main.solo and session.phase == "route" and session.stage == 1 and session.players[0].inventory.is_empty(), "restart clears build and preserves solo")
		main._home()
		await _settle_layout()
		_check(not main.solo and session.game_configuration == shared, "leave solo restores co-op")
	session.balance_overrides = {"targets": [10000000], "steps": 1}
	main.start_solo("quick", 113)
	_draft()
	main.routes.get_node("Stack/Confirm").pressed.emit()
	await _settle_layout()
	var last := _pick(false)
	await _swap(1, last[0], last[1], false)
	_check(session.phase == "lost", "one step test fixture loses if either enemy survives")
	await _shot("solo-lost")
	main.outcome.get_node("Content/Stack/Again").pressed.emit()
	_check(main.solo and session.phase == "route", "loss restarts solo")
	main._home()
	session.balance_overrides = {}
	main.choices.get_node("Coop").pressed.emit()
	main.choices.get_node("Campaign").pressed.emit()
	super._choose_routes()
	await _settle_layout()
	_check(not main.solo and not main.battle.paired and not main.dual.visible, "local multiplayer still uses original view")
	print("SOLO FLOW failures ", failures)
	quit(int(failures > 0))


func _draft() -> void:
	var confirm: Button = main.routes.get_node("Stack/Confirm")
	_check(confirm.disabled, "new stage cannot accidentally reuse a draft")
	for side in 2:
		var stack = main.routes.get_node("Stack/Choices/P%d/Stack" % side)
		stack.get_node("Option1").pressed.emit()
		stack.get_node("Option0").pressed.emit()
		if main.state.opening_relic_selection:
			stack.get_node("Opening/Choices/Relic1").pressed.emit()
			stack.get_node("Opening/Choices/Relic0").pressed.emit()
	_check(not confirm.disabled and session.players[0].route_index == -1 and session.players[1].route_index == -1 and session.phase == "route", "changeable route draft does not submit early")


func _inspect_views() -> void:
	var stable: Array = [session.steps,session.boards[0].rng.state, session.boards[1].rng.state, session.revision]
	var a = main.boards[0]
	var b = main.boards[1]
	var point: Vector2 = a.tiles[44].get_global_rect().get_center()
	_hover(point)
	_check(b.tiles[44].linked, "paired hover")
	_button(point, true)
	_hover(a.tiles[45].get_global_rect().get_center())
	_check(b.tiles[44].linked and b.tiles[45].linked, "paired drag origin and destination")
	_button(point, false)
	_hover(Vector2(2,2))
	_check(b.tiles[44].linked, "selection remains highlighted")
	await _shot("solo-linked")
	_button(point, true)
	_button(point, false)
	main.battle.get_node("ViewMode").pressed.emit()
	await _settle_layout()
	_check(not main.battle.paired and a.visible != b.visible, "focus uses one real board")
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	event.pressed = true
	root.push_input(event, true)
	await _settle_layout()
	await _shot("solo-focus")
	main.battle.toggle_mode()
	await _settle_layout()
	_check(main.battle.paired and a.visible and b.visible and stable == [session.steps,session.boards[0].rng.state, session.boards[1].rng.state, session.revision], "V and Tab preserve RNG, moves and revision")


func _hover(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event, true)


func _spend_item() -> void:
	var rail = main.dual.belts[0]
	var bag: Array = main.state.players[0].consumables
	var slot := bag.find_custom(func(entry): return not entry.is_empty())
	if slot < 0:
		_check(false, "consumable acquired")
		return
	var item: Dictionary = bag[slot]
	var steps: int = session.steps
	var point: Vector2 = rail.items.get_child(slot).get_global_rect().get_center()
	_button(point, true)
	_button(point, false)
	if item.target != "none":
		var cell := Vector2i(4, 4)
		if item.id == "dye":
			rail.element.item_selected.emit((session.boards[0].element_at(cell) + 1) % 5)
		await _shot("solo-target")
		_click_cell(0, cell)
		if item.target == "pair":
			_click_cell(0, Vector2i(8, 8))
	await _settle_layout()
	_check(session.players[0].consumables[slot].is_empty() and session.steps == steps + int(item.id == "bell"), "native item " + str(item.id) + " no exchange")
