extends "res://tests/ui_smoke.gd"


func _run() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	var verify_items := "--items" in OS.get_cmdline_user_args()
	var compact := "--compact" in OS.get_cmdline_user_args()
	root.size = Vector2i(1216, 760) if compact else Vector2i(1360, 850)
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.get_node("GameSession")
	# Historical behavior fixture, independent of the RC2 campaign.
	session.game_configuration=preload("res://data/phase6/game_configuration.tres")
	main._shared_rules=session.game_configuration
	await _settle_layout()
	await _check_windows("menu", main.menu.get_node("Stack"))
	main.menu.get_node("Stack/Choices/Options/Campaign").pressed.emit()
	_check(main.state.get("run_mode") == "campaign" and main.state.get("stage_count") == 24, "campaign button opens the 24-stage expedition")
	if failures > 0:
		quit(1)
		return
	var seed_value := 6201
	for argument in OS.get_cmdline_user_args():
		if argument.is_valid_int():
			seed_value = int(argument)
	session.start(seed_value, "campaign")
	session.swap_time = 0
	session.wave_time = 0
	var equipped_expanded := {}
	var relic_wave_count := [0]
	session.state_changed.connect(func(snapshot: Dictionary) -> void:
		var wave: Dictionary = snapshot.get("wave", {})
		for effect: Dictionary in wave.get("effects", []):
			var id: String = effect.get("relic", "")
			if equipped_expanded.has(id):
				relic_wave_count[0] += 1
	)
	for stage in range(1, 25):
		if stage == 1:
			await _check_windows("routes", main.routes.get_node("Stack"))
		if stage in [1, 4, 13, 24]:
			await _shot("campaign-%02d-route" % stage)
		_choose_routes()
		await _settle_layout()
		if stage == 2 and verify_items:
			await _use_scene_item(0)
		var guard := 0
		while session.phase == "playing" and guard < 20:
			var pair := _pick(false)
			if pair.is_empty():
				break
			await _swap(guard % 2, pair[0], pair[1], guard % 2 == 0)
			guard += 1
			if stage in [4, 12, 24] and guard == 2 and session.phase == "playing":
				await _shot("campaign-%02d-board" % stage)
		var expected := "shop" if stage < 24 else "won"
		_check(session.phase == expected, "seed %d encounter %d/24 ends at %s with damage %d/%d after %d swaps" % [
			seed_value, stage, session.phase, session.players[0].damage, session.players[1].damage, guard])
		if session.phase != expected:
			break
		if stage < 24:
			await _settle_layout()
			if stage == 1:
				await _check_windows("market", main.market.get_node("Stack"))
			if stage in [1, 4, 23]:
				await _shot("campaign-%02d-shop" % stage)
			for side in 2:
				main._switch_shop(side)
				var shop: Control = main.market.get_node("Stack/Shops/P%d" % side)
				if compact and stage == 1:
					var finish: Button = shop.get_node("Finish")
					_check(main.state.players[side].offers.size() == 7 and
						root.get_visible_rect().encloses(finish.get_global_rect()),
						"wide shop shows seven offers and reachable checkout at default window size")
				_buy(shop, side, "upgrade")
				if "" in session.players[side].relics:
					var id := _buy(shop, side, "relic")
					if not id.is_empty() and not Data.relic(id, session.config).is_legacy:
						equipped_expanded[id] = true
				if stage == 1 and side == 0 and verify_items:
					_buy(shop, side, "item")
				shop.get_node("Finish").pressed.emit()
	if session.phase == "won":
		_check(not equipped_expanded.is_empty() and relic_wave_count[0] > 0,
			"native shops equipped %d new relics and gameplay published %d of their wave effects" % [
				equipped_expanded.size(), relic_wave_count[0]])
		for side in 2:
			var team_label: Label = main.outcome.get_node("Content/Stack/Rewards/" + ("A" if side == 0 else "B"))
			_check(team_label.text.contains("结算后金币 %d" % session.players[side].gold), "victory displays the settled balance")
		await _check_windows("victory", main.outcome.get_node("Content"))
		await _shot("campaign-won")
		var more: Button = main.outcome.get_node("Content/Stack/More")
		more.button_pressed = true
		_check(main.outcome.get_node("Content/Stack/Rewards").is_visible_in_tree(), "detailed rewards expand")
		await _check_windows("records", main.outcome.get_node("Content"))
		more.button_pressed = false
		main.outcome.get_node("Content/Stack/Again").pressed.emit()
		_check(session.stage == 1 and main.state.get("run_mode") == "campaign", "campaign victory restarts in campaign")
	session.balance_overrides = {"campaign_stages": {1: {"hp": 100000000, "steps": 1, "skills": []}}, "opening_relic_selection": false}
	session.start(seed_value, "campaign")
	_choose_routes()
	await _settle_layout()
	var pair := _pick(false)
	if not pair.is_empty():
		await _swap(0, pair[0], pair[1], true)
		_check(session.phase == "lost", "campaign defeat appears on the native result screen")
		await _shot("campaign-lost")
		main.outcome.get_node("Content/Stack/Again").pressed.emit()
		_check(session.stage == 1 and main.state.get("run_mode") == "campaign", "campaign defeat restarts in campaign")
	await _verify_native_sale(seed_value)
	await create_timer(0.4).timeout
	print("CAMPAIGN UI %s" % ("PASS" if failures == 0 else "FAILED %d" % failures))
	quit(int(failures > 0))


func _verify_native_sale(seed_value: int) -> void:
	session.balance_overrides = {"campaign_stages": {1: {"hp": 1, "steps": 8, "skills": []}}, "opening_relic_selection": false}
	session.start(seed_value, "campaign")
	_choose_routes()
	await _settle_layout()
	for attempt in 8:
		if session.phase != "playing":
			break
		var pair := _pick(false)
		if pair.is_empty():
			break
		await _swap(0, pair[0], pair[1], true)
	_check(session.phase == "shop", "sale fixture reaches the real campaign shop")
	if session.phase != "shop":
		return
	var shop: Control = main.market.get_node("Stack/Shops/P0")
	var id := _buy(shop, 0, "relic")
	var player: Dictionary = session.players[0]
	var owned: int = player.inventory.find(id)
	_check(owned >= 0 and id in player.relics, "native purchase places the relic in an empty equipped slot")
	if owned < 0:
		return
	var gold: int = player.gold
	var other_gold: int = session.players[1].gold
	var refund: int = player.relic_sales[id].refund
	shop.pick(shop.get_node("Satchel/Equip%d"%player.relics.find(id)))
	_check(shop.get_node("Sell").is_visible_in_tree() and str(refund) in shop.get_node("SellLabel").text, "sale tray shows real refund")
	shop.pick(shop.get_node("Sell"))
	_check(id not in player.inventory and id not in player.relics and player.gold == gold + refund
		and session.players[1].gold == other_gold, "native sale removes equipped relic and refunds only its owner")


func _buy(shop: Control, side: int, kind: String) -> String:
	var offers: Array = main.state.players[side].offers
	for index in offers.size():
		if offers[index].kind != kind or int(offers[index].price) > int(main.state.players[side].gold):
			continue
		main._switch_shop(side)
		var cell=shop._select_offer(index)
		shop.pick(cell)
		if kind=="item":
			var ix:int=session.players[side].consumables.find({})
			if ix<0:return ""
			shop.pick(shop.get_node("Satchel/Item%d"%ix))
		elif kind=="upgrade": shop.pick(shop.get_node("Satchel/Seal"))
		else:
			var ix:int=session.players[side].relics.find("")
			shop.pick(shop.get_node("Satchel/Equip%d"%ix) if ix>=0 else shop.bag.get_child(0))
		return offers[index].id
	return ""


func _use_scene_item(side: int) -> void:
	var bag: Array = main.state.players[side].consumables
	var slot := bag.find_custom(func(item: Dictionary) -> bool: return not item.is_empty())
	_check(slot >= 0, "first shop paid for a consumable through native controls")
	if slot < 0:
		return
	var item: Dictionary = bag[slot]
	var before: int = session.steps
	var board = session.boards[side]
	var cell := Vector2i(4, 4)
	main.battle.focus_player(side)
	await _settle_layout()
	main.right_rail.get_node("Items/Slot%d" % slot).pressed.emit()
	if item.target != "none":
		_check(not main.pending_items[side].is_empty(), "consumable can target the native grid")
		if item.id == "dye":
			var element: OptionButton = main.right_rail.get_node("Element")
			element.item_selected.emit((board.element_at(cell) + 1) % 5)
		elif item.id == "seed":
			for x in board.size:
				if str(board.at(Vector2i(x, 4)).special).is_empty():
					cell.x = x
					break
		_click_cell(side, cell)
		if item.target == "pair":
			_click_cell(side, Vector2i(8, 8))
	await _settle_layout()
	_check(session.players[side].consumables[slot].is_empty() and session.steps == before + int(item.id == "bell"),
		"native consumable " + str(item.id) + " consumes no shared exchange")
	await _shot("campaign-item-used")


func _click_cell(side: int, cell: Vector2i) -> void:
	var board: PanelContainer = main.boards[side]
	var point: Vector2 = board.tiles[cell.y * board.dimension + cell.x].get_global_rect().get_center()
	_button(point, true)
	_button(point, false)



func _check_windows(label: String, content: Control) -> void:
	if not "--gallery" in OS.get_cmdline_user_args():
		return
	var saved := root.size
	await create_timer(1.2 if label in ["market", "victory"] else 0.10).timeout
	for resolution in [Vector2i(1920,1080), Vector2i(1360,850), Vector2i(1216,760), Vector2i(1280,720)]:
		root.mode = Window.MODE_WINDOWED
		root.size = resolution
		for retry in 5:
			await create_timer(0.18).timeout
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().get_size() == resolution:
				break
			root.size = resolution
		_check(root.get_texture().get_image().get_size() == resolution, "actual viewport matches %s" % resolution)
		await _shot("ui9-%s-%d" % [label, resolution.x])
		_check(root.get_visible_rect().encloses(content.get_global_rect()), "%s fits %s %s" % [label, resolution, content.get_global_rect()])
	root.size = saved
	await _settle_layout()
