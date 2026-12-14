extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Board = preload("res://scripts/core/board_model.gd")
const Catalog = preload("res://scripts/core/campaign_data.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Game.new()
	root.add_child(game)
	game.swap_time = 0
	game.wave_time = 0
	game.balance_overrides = {"campaign_stages": {1: {"hp": 1, "skills": []},
		2: {"hp": 1000000, "skills": []}}, "opening_relic_selection": false, "refresh_cost": 0}
	var index := 0
	for id: String in Catalog.ITEMS:
		index += 1
		_test_purchase(game, id, 3500 + index)
	print("CAMPAIGN ITEMS %s" % ("PASS 8/8" if failures == 0 else "FAIL (%d)" % failures))
	game.free()
	quit(int(failures > 0))


func _test_purchase(game: Game, id: String, seed_value: int) -> void:
	game.start(seed_value, "campaign")
	_routes(game)
	while game.phase == "playing":
		var needed := 0 if game.players[0].damage < game.players[0].max_hp else 1
		var pair: Array = game.boards[needed].legal_swaps(true)[0]
		if not game.submit(needed, "swap", {"from": pair[0], "to": pair[1]}):
			_check(false, "could not reach store")
			return
	_check(game.phase == "shop", "win reaches store")
	var held := _purchase(game, id)
	if held.is_empty():
		return
	_check(game.players[1].consumables.all(func(slot: Dictionary) -> bool: return slot.is_empty()), "item inventory is independent")
	game.submit(0, "ready")
	game.submit(1, "ready")
	_routes(game)
	var board: Board = game.boards[0]
	var cell := Vector2i(4, 4)
	if id == "hammer":
		board.set_enhancement(board.at(cell), "twin")
	var payload := {"slot": held.slot, "token": held.token, "cell": cell,
		"element": (board.element_at(cell) + 1) % 5, "from": cell, "to": Vector2i(8, 8)}
	var shared_steps := game.steps
	var stage_moves := game.stage_moves
	var accepted := game.submit(0, "use_item", payload)
	_check(accepted and game.players[0].consumables[held.slot].is_empty(), "consume " + id)
	_check(game.steps == shared_steps + int(id == "bell") and game.stage_moves == stage_moves, "step accounting " + id)
	_check(not game.submit(0, "use_item", payload), "reject duplicate item token " + id)
	if id == "seed":
		_check(board.at(cell).special == "growth", "seed enriches tile")
	if id == "hammer":
		_check(game.players[1].damage > 0, "hammer-triggered twin resolves partner damage on the same free action")


func _purchase(game: Game, id: String) -> Dictionary:
	for attempt in 32:
		var stock: Array = game.players[0].offers
		for slot in stock.size():
			var offer: Dictionary = stock[slot]
			if offer.kind != "item" or offer.id != id:
				continue
			var coins: int = game.players[0].gold
			if not game.submit(0, "buy", {"index": slot, "offer_id": offer.id, "stock_token": offer.stock_token}):
				continue
			_check(game.players[0].gold == coins - int(offer.price), "exact purchase cost " + id)
			var bag: Array = game.players[0].consumables
			for bag_slot in bag.size():
				if bag[bag_slot].get("id") == id:
					return {"slot": bag_slot, "token": bag[bag_slot].token}
		game.submit(0, "refresh")
	_check(false, "cannot find or buy " + id)
	return {}


func _routes(game: Game) -> void:
	_check(game.submit(0, "route", {"index": 0}) and game.submit(1, "route", {"index": 1}), "choose route")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

