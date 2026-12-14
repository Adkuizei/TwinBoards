extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Data = preload("res://scripts/core/game_data.gd")

var _failures := 0
var _checked_lock := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Game.new()
	game.swap_time = 0.0
	game.wave_time = 0.0
	var relic_prices := {}
	for id in Data.RELICS:
		relic_prices[id] = 1
	game.balance_overrides = {
		"targets": [1, 1, 1], "special_chances": {}, "relic_slots": 1, "starting_gold": 40,
		"pool_upgrade_weights": {"wood_growth": 0, "water_bomb": 0, "metal_gold": 0},
		"relic_prices": relic_prices, "opening_relic_selection": false,
	}
	root.add_child(game)
	game.start(123400)
	_choose_routes(game)
	_expect(game.boards[0].size == 10 and game.boards[1].size == 10, "10×10 default")
	_expect(game.boards[0].snapshot() != game.boards[1].snapshot(), "distinct boards")
	_expect(game.boards[0].matches().cells.is_empty() and game.boards[1].matches().cells.is_empty(), "no initial matches")

	var first_legal: Array = game.boards[0].legal_swaps()
	var second_legal: Array = game.boards[1].legal_swaps()
	var invalid: Array = []
	for x in range(9):
		var pair := [Vector2i(x, 0), Vector2i(x + 1, 0)]
		if pair not in first_legal and pair not in second_legal:
			invalid = pair
			break
	var before := game.snapshot()
	_expect(not _swap(game, 1, invalid), "reject when both boards have no match")
	_expect(game.snapshot() == before, "invalid swap preserves everything")

	var solo: Array = []
	for pair in first_legal:
		if pair not in second_legal:
			solo = pair
			break
	var other_after: Array = game.boards[1].snapshot()
	var a: int = game.boards[1].index_of(solo[0])
	var b: int = game.boards[1].index_of(solo[1])
	var tile: Dictionary = other_after[a]
	other_after[a] = other_after[b]
	other_after[b] = tile
	game.state_changed.connect(func(state: Dictionary) -> void:
		if not _checked_lock and state.locked:
			_checked_lock = true
			_expect(not _swap(game, 0, solo), "simultaneous second move rejected")
	)
	_expect(_swap(game, 1, solo), "player 2 can initiate player 1's scoring move")
	_expect(_checked_lock and game.steps == int(game.config.steps) - 1, "first effective move consumes exactly one step")
	_expect(game.players[0].damage >= 1 and game.players[1].damage == 0 and game.phase == "playing", "solo completion does not clear level")
	_expect(game.snapshot().players[0].remaining_hp == 0 and game.snapshot().players[1].remaining_hp == 1, "HP clamps at zero and stays independent")
	_expect(game.boards[1].snapshot() == other_after, "solo match preserves the other board's swap")
	_expect(_swap(game, 0, game.boards[1].legal_swaps(true)[0]), "completed player can still assist")
	_expect(game.phase == "shop", "both defeated monsters unlock shop")
	_expect(game.players[0].offers.size() == 4 and game.players[0].offers.back().kind == "upgrade", "a pool upgrade takes one of the normal shop slots")

	var second_offers: Array = game.players[1].offers.duplicate(true)
	var old_gold: int = game.players[0].gold
	var first_offer: Dictionary = game.players[0].offers[0].duplicate()
	_expect(first_offer.price == 1, "configured relic price is used in actual shop stock")
	_expect(game.submit(0, "buy", {"index": 0}), "buy first relic")
	_expect(game.players[0].gold == old_gold - first_offer.price and game.players[0].relics[0] == first_offer.id, "buy deducts only own gold and fills empty slot")
	_expect(game.players[1].offers == second_offers, "shopping leaves partner inventory unchanged")
	var second_offer: Dictionary = game.players[0].offers[0].duplicate()
	_expect(not game.submit(0, "buy", {"index": 0, "offer_id": first_offer.id}), "stale purchase cannot buy another row")
	_expect(game.submit(0, "buy", {"index": 0, "offer_id": second_offer.id}), "buy second relic into reserve")
	_expect(game.submit(0, "equip", {"id": second_offer.id, "slot": 0}), "replace equipped relic")
	_expect(game.players[0].relics[0] == second_offer.id and first_offer.id in game.players[0].inventory, "replacement preserves reserve")
	_verify_pool_purchase(game)
	old_gold = game.players[1].gold
	_expect(game.submit(1, "refresh"), "partner can refresh independently")
	_expect(game.players[1].offers != second_offers and game.players[1].gold == old_gold - game.config.refresh_cost, "refresh creates new stock and deducts fee")
	_complete_shop(game)
	_expect(game.stage == 2 and game.players[0].relics[0] == second_offer.id, "build carries forward")
	_expect(game.players[0].damage == 0 and game.players[1].damage == 0 and game.steps == int(game.config.steps), "next stage resets damage and steps")
	_expect(game.players[0].pool_upgrades.size() == 2, "pool upgrades carry forward")
	for stage in [2, 3]:
		_choose_routes(game)
		_expect(is_equal_approx(float(game.boards[0].distribution(3).weights.twin), 60.0), "next board retains both weight purchases")
		_expect(float(game.boards[1].distribution(3).weights.twin) == 0.0, "partner board did not inherit the purchases")
		while game.phase == "playing":
			var side := 0 if game.players[0].damage == 0 else 1
			_swap(game, side, game.boards[side].legal_swaps(true)[0])
		_check_damage_split(game)
		_expect(game.phase == ("shop" if stage == 2 else "won"), "clear stage %d" % stage)
		if stage == 2:
			_complete_shop(game)
	_expect(game.submit(1, "restart") and game.stage == 1 and game.phase == "route", "restart from winning result")
	_expect(game.players[0].pool_upgrades.is_empty() and float(game.players[0].pool.elements[3].weights.twin) == 0.0, "restart clears acquired generation upgrades")

	game.start(123400)
	_choose_routes(game)
	game.steps = 1
	for player in game.players:
		player.max_hp = 100000
	_swap(game, 0, game.boards[0].legal_swaps(true)[0])
	_expect(game.phase == "lost" and game.steps == 0, "insufficient final step fails")
	_expect(game.submit(0, "restart") and game.phase == "route", "restart from losing result")

	game.start_training()
	game.steps = 1
	for player in game.players:
		player.max_hp = 1
	var demonstration: Dictionary = game.snapshot().training
	_expect(_swap(game, 1, [demonstration.from, demonstration.to]), "deterministic cross-chain move")
	_expect(game.phase == "won" and game.steps == 0, "both completing on the last step wins before failure check")
	_check_damage_split(game)
	_verify_openings(game)
	print("SESSION FLOW %s" % ("PASS" if _failures == 0 else "FAILED (%d)" % _failures))
	game.queue_free()
	await process_frame
	quit(0 if _failures == 0 else 1)


func _choose_routes(game: Node) -> void:
	var state: Dictionary = game.snapshot()
	var left: Array = state.players[0].routes
	var right: Array = state.players[1].routes
	for option in left:
		_expect(option.element != right[0].element and option.element != right[1].element, "route candidates are disjoint")
	_expect(game.submit(0, "route", {"index": 0}) and game.phase == "route", "player 1 independently chooses route")
	_expect(game.submit(1, "route", {"index": 1}) and game.phase == "playing", "player 2 independently chooses route")
	_expect(game.players[0].monster != game.players[1].monster and game.players[0].max_hp == game.players[1].max_hp, "different monsters, equal max HP")


func _verify_pool_purchase(game: Node) -> void:
	var player: Dictionary = game.players[0]
	var enemy_pool: Dictionary = game.players[1].pool.duplicate(true)
	var slots: Array = player.relics.duplicate()
	var backpack: Array = player.inventory.duplicate()
	for repeat in 2:
		var upgrade: Dictionary = player.offers.back()
		var preview: Dictionary = upgrade.preview
		var used_weight := float(30 * repeat)
		var new_weight := used_weight + 30.0
		var old_chance := used_weight / (100.0 + used_weight)
		var new_chance := new_weight / (100.0 + new_weight)
		var element_odds: float = player.pool.elements[3].chance
		_expect(upgrade.id == "fire_twin" and is_equal_approx(preview.old_weight, used_weight) and is_equal_approx(preview.new_weight, new_weight), "upgrade preview includes cumulative actual weight")
		_expect(is_equal_approx(preview.old_conditional, old_chance) and is_equal_approx(preview.new_conditional, new_chance), "conditional odds use exact pool normalization")
		_expect(is_equal_approx(preview.new_overall, element_odds * new_chance), "total odds include the independent element roll")
		var gold: int = player.gold
		_expect(game.submit(0, "buy", {"index": player.offers.size() - 1, "offer_id": upgrade.id, "stock_token": upgrade.stock_token}), "purchase permanent pool upgrade")
		_expect(player.gold == gold - upgrade.price and player.relics == slots and player.inventory == backpack, "pool purchase costs gold and uses no inventory or relic slot")
		_expect(is_equal_approx(float(game.boards[0].distribution(3).probabilities.twin), float(preview.new_conditional)), "live pool immediately matches preview")
		if repeat == 0:
			_expect(game.submit(0, "refresh"), "refresh restocks repeatable upgrade")
			_expect(not game.submit(0, "buy", {"index": player.offers.size() - 1, "offer_id": upgrade.id, "stock_token": upgrade.stock_token}), "stale purchase cannot buy a rerolled same-ID upgrade")
	_expect(game.players[1].pool == enemy_pool, "pool purchase does not alter the partner's chances")


func _check_damage_split(game: Node) -> void:
	for player in game.players:
		var attributed: int = player.untyped_damage
		for damage in player.damage_by_element:
			attributed += int(damage)
		_expect(attributed == player.damage, "stage damage projections reconcile exactly")


func _verify_openings(game: Node) -> void:
	var fixture_seed := 171799
	game.balance_overrides = {"targets": [1, 1], "opening_relic_selection": false}
	game.start(fixture_seed)
	var baseline_routes := [game.players[0].routes.duplicate(true), game.players[1].routes.duplicate(true)]
	_expect(not game.snapshot().opening_relic_selection, "opening selection can be disabled")
	_choose_routes(game)
	var initial_boards := [game.boards[0].snapshot(), game.boards[1].snapshot()]

	game.balance_overrides.opening_relic_selection = true
	game.balance_overrides.opening_relic_pool = ["metal_stamp", "triad", "element_aid", "bogus", "triad"]
	game.start(fixture_seed)
	_expect(game.snapshot().opening_relic_selection, "opening is present on first route screen")
	_expect(game.players[0].routes == baseline_routes[0] and game.players[1].routes == baseline_routes[1], "opening draws leave paired routes identical")
	for player in game.players:
		_expect(player.opening_options.size() == 3 and "bogus" not in player.opening_options and player.opening_choice.is_empty(), "each player receives unique valid candidates")
	_expect(not game.submit(0, "opening_relic", {"id": "bogus"}), "an unoffered relic is rejected")
	_expect(game.submit(1, "route", {"index": 1}) and game.phase == "route", "route may precede relic")
	var starting_gold: int = game.players[0].gold
	_expect(game.submit(0, "opening_relic", {"id": "triad"}) and game.phase == "route", "relic may precede route")
	_expect(game.players[0].relics[0] == "triad" and game.players[0].inventory == ["triad"], "starter goes to the existing equipped slot and inventory")
	_expect(game.players[0].gold == starting_gold and game.players[1].inventory.is_empty(), "starter costs no gold and does not affect the other player")
	_expect(not game.submit(0, "opening_relic", {"id": "metal_stamp"}), "cannot pick another starter")
	_expect(game.submit(0, "route", {"index": 0}) and game.phase == "route", "both routes alone do not skip an enabled opening choice")
	_expect(game.submit(1, "opening_relic", {"id": "element_aid"}) and game.phase == "playing", "both independent choices enter the first encounter")
	_expect(game.boards[0].snapshot() == initial_boards[0] and game.boards[1].snapshot() == initial_boards[1], "opening draws leave paired boards identical for non-pool starts")
	while game.phase == "playing":
		var side := 0 if game.players[0].damage == 0 else 1
		_swap(game, side, game.boards[side].legal_swaps(true)[0])
	_expect(game.phase == "shop", "starter game remains playable")
	_complete_shop(game)
	_expect(not game.snapshot().opening_relic_selection and game.players[0].opening_options.is_empty(), "later routes have no opening choice")
	_expect(game.players[0].relics[0] == "triad" and game.players[1].relics[0] == "element_aid", "starters persist as normal relics")
	_choose_routes(game)
	game.steps = 1
	for player in game.players:
		player.max_hp = 100000
	_swap(game, 0, game.boards[0].legal_swaps(true)[0])
	_expect(game.phase == "lost" and game.submit(0, "restart"), "starter run can retry from results")
	_expect(game.snapshot().opening_relic_selection and game.players[0].opening_choice.is_empty() and game.players[0].inventory.is_empty()
		and game.players[1].opening_choice.is_empty() and game.players[1].inventory.is_empty(), "retry redraws choices and resets both inventories")


func _complete_shop(game: Node) -> void:
	_expect(game.submit(0, "ready") and game.phase == "shop", "individual shop completion")
	_expect(game.submit(1, "ready") and game.phase == "route", "both ready opens next routes")


func _swap(game: Node, player: int, pair: Array) -> bool:
	return pair.size() == 2 and game.submit(player, "swap", {"from": pair[0], "to": pair[1]})


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
