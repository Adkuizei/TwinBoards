extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Board = preload("res://scripts/core/board_model.gd")

var _seen := {}
var _failures := 0
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_boss_events()
	_check_clear_events()
	_check_shop_events()
	_check_item_events()
	_check(_seen.size() == 15, "all 15 authored session rules applied to live transactions")
	var keys := _seen.keys()
	keys.sort()
	print("RELIC SESSION EVENTS: %d/15 rules, %d checks, %d failures" % [_seen.size(), _checks, _failures])
	print("RELIC SESSION RULES: %s" % ", ".join(keys))
	quit(0 if _failures == 0 else 1)


func _fixture(relics: Array, overrides: Dictionary = {}) -> Game:
	var game := Game.new()
	game.swap_time = 0.0
	game.wave_time = 0.0
	var stages := {}
	for i in range(1, 25):
		stages[i] = {"hp": 1, "steps": 4, "skills": [], "reward": 5, "route_rewards": [3]}
	game.balance_overrides = {
		"campaign_stages": stages, "campaign_bosses": ["compression"],
		"opening_relic_selection": false, "starting_gold": 30, "refresh_cost": 2,
	}
	game.balance_overrides.merge(overrides, true)
	root.add_child(game)
	game.start(13061, "campaign")
	for slot in relics.size():
		var id: String = relics[slot]
		game.players[0].relics[slot] = id
		game.players[0].inventory.append(id)
	return game


func _check_boss_events() -> void:
	var game := _fixture(["brass_demarcation", "night_road_iou"])
	for encounter in range(1, 17):
		var gold: int = game.players[0].gold
		if not _routes(game):
			break
		if encounter % 4 == 0:
			_check(game.base_steps == 2 and game.bonus_steps == 1 and game.players[0].gold == gold - 2,
				"Boss %d charges coin and adds one bonus step" % encounter)
			_event(game, "night_road_iou", "gold", -2)
			_event(game, "night_road_iou", "steps", 1)
			var compass := _held(game, "compass")
			if encounter < 16:
				_event(game, "brass_demarcation", "award_item", 1)
				_check(not compass.is_empty(), "Boss entry actually creates a compass in the bag")
				if not compass.is_empty():
					compass.merge({"from": Vector2i(0, 0), "to": Vector2i(1, 1)})
					_check(game.submit(0, "use_item", compass), "compass frees its bag slot for the next Boss")
			else:
				_check(compass.is_empty(), "the fourth Boss cannot exceed the run limit")
		else:
			_check(game.bonus_steps == 0 and game.players[0].gold == gold, "ordinary encounter does not apply Boss entry effects")
		if not _clear(game) or not _leave_shop(game):
			break
	game.free()


func _check_clear_events() -> void:
	var game := _fixture(["fire_tariff_seal", "last_light_token", "return_path_policy", "spare_hammer_receipt"])
	if _routes(game):
		game.players[0].gold = 12
		game.players[1].gold = 11
		game.players[1].relics[0] = "fire_tariff_seal"
		game.steps = 1
		_check(_clear(game) and game.base_steps == 0 and game.phase == "shop", "both monsters die on the final shared step")
		var a: Dictionary = game.players[0].reward
		var b: Dictionary = game.players[1].reward
		_check(a.relic_bonus == 8 and a.total == a.base + a.route + a.steps + a.interest + 8,
			"actual clear total adds tariff, last-light and return-policy gold")
		_check(a.gold_before == 12 and b.gold_before == 11 and b.relic_bonus == 0, "tariff checks gold before settlement")
		_check(not _held(game, "bell").is_empty() and not _held(game, "hammer").is_empty(), "clear and shop open add both actual items to the surviving bag")
		_event(game, "fire_tariff_seal", "gold", 3)
		_event(game, "last_light_token", "gold", 2)
		_event(game, "return_path_policy", "gold", 3)
		_event(game, "return_path_policy", "award_item", 1)
		_event(game, "spare_hammer_receipt", "award_item", 1)
	game.free()


func _check_shop_events() -> void:
	var game := _fixture(["market_corridor_pass", "pocket_ledger", "secondhand_drawer"],
		{"relic_shop_pool": ["triad"], "campaign_item_pool": ["hammer"]})
	if _routes(game) and _clear(game):
		var other_gold: int = game.players[1].gold
		for purchase in 3:
			var gold: int = game.players[0].gold
			var offer := _offer(game, "hammer")
			if offer.is_empty():
				break
			_check(_buy(game, offer), "buy hammer using its real stock token")
			var rebate := 1 if purchase < 2 else 0
			_check(game.players[0].gold == gold - int(offer.price) + rebate, "ledger rebate has a two-purchase cap")
			if rebate > 0:
				_event(game, "pocket_ledger", "gold", 1)
			var price := 1 if purchase < 2 else 2
			var quote: int = game.snapshot().players[0].refresh_price
			var second_quote: int = game.snapshot().players[0].refresh_price
			_check(quote == price and second_quote == price, "asking for a quote does not consume a refresh discount")
			var before: int = game.players[0].gold
			_check(not game.submit(0, "refresh", {"expected_price": price + 1}), "outdated refresh quote is rejected")
			_check(game.submit(0, "refresh", {"expected_price": price}) and game.players[0].gold == before - price,
				"refresh charges the authoritative discounted or full fee")
			if price == 1:
				_event(game, "market_corridor_pass", "discount", 1)
		for sale in 2:
			var relic := _offer(game, "triad")
			if relic.is_empty() or not _buy(game, relic):
				break
			var quote: Dictionary = game.players[0].relic_sales.triad
			var gold: int = game.players[0].gold
			_check(game.submit(0, "sell", {"kind": "relic", "id": "triad", "token": quote.token}), "sell bought relic using receipt token")
			_check(game.players[0].gold == gold + int(quote.refund) + (1 if sale == 0 else 0), "seller's extra coin applies only on first sale")
			if sale == 0:
				_event(game, "secondhand_drawer", "gold", 1)
				_check(game.submit(0, "refresh"), "restock the sold eligible relic")
		_check(game.players[1].gold == other_gold, "independent shop effects leave the partner wallet alone")
	game.free()


func _check_item_events() -> void:
	var stages := {
		1: {"hp": 1, "steps": 4, "skills": []}, 2: {"hp": 1000000, "steps": 4, "skills": []},
	}
	var game := _fixture(["frozen_quay_manifest", "tideforged_lodestone"],
		{"campaign_stages": stages, "campaign_item_offer_count": 3, "campaign_item_pool": ["hammer", "prism", "compass"]})
	if not _routes(game) or not _clear(game):
		game.free()
		return
	for id in ["hammer", "prism", "compass"]:
		_check(_buy(game, _offer(game, id)), "buy %s through normal item stock" % id)
	if not _leave_shop(game) or not _routes(game):
		game.free()
		return
	var hammer := _held(game, "hammer")
	var prism := _held(game, "prism")
	var compass := _held(game, "compass")
	if not hammer.is_empty() and not prism.is_empty() and not compass.is_empty():
		hammer.cell = Vector2i(-1, -1)
		_check(not game.submit(0, "use_item", hammer), "invalid hammer attempt neither consumes nor triggers")
		hammer.cell = Vector2i(0, 0)
		var gold: int = game.players[0].gold
		_check(game.submit(0, "use_item", hammer) and game.players[0].gold == gold + 2
			and not _held(game, "seed").is_empty(), "actual hammer returns coin and creates a seed in its vacant slot")
		_event(game, "frozen_quay_manifest", "gold", 2)
		_event(game, "frozen_quay_manifest", "award_item", 1)
		for index in game.boards[0].tiles.size():
			if game.boards[0].tiles[index].element != game.boards[1].tiles[index].element:
				var size: int = game.boards[0].size
				prism.cell = Vector2i(index % size, floori(float(index) / size))
				break
		_check(game.submit(0, "use_item", prism) and game.base_steps == 4 and game.bonus_steps == 1
			and game.stage_moves == 0, "prism actually adds a bonus step without advancing the enemy clock")
		_event(game, "tideforged_lodestone", "steps", 1)
		compass.merge({"from": Vector2i(0, 0), "to": Vector2i(2, 2)})
		gold = game.players[0].gold
		_check(game.submit(0, "use_item", compass) and game.players[0].gold == gold + 2, "actual compass returns coin")
		_event(game, "tideforged_lodestone", "gold", 2)
	else:
		_check(false, "all three paid items remain available at the next encounter")
	game.free()


func _event(game: Game, relic: String, op: String, amount: int) -> void:
	var events: Array = game.snapshot().relic_events
	var found := events.any(func(event: Dictionary) -> bool:
		return event.relic == relic and event.op == op and event.amount == amount)
	_check(found, "%s / %s produced an applied session event" % [relic, op])
	if found:
		_seen["%s/%s" % [relic, op]] = true


func _offer(game: Game, id: String) -> Dictionary:
	for index in game.players[0].offers.size():
		var offer: Dictionary = game.players[0].offers[index]
		if offer.id == id:
			var entry := offer.duplicate()
			entry.index = index
			return entry
	_check(false, "%s must be in fixture stock" % id)
	return {}


func _buy(game: Game, offer: Dictionary) -> bool:
	return not offer.is_empty() and game.submit(0, "buy", {"index": offer.index,
		"offer_id": offer.id, "stock_token": offer.stock_token, "expected_price": offer.price})


func _held(game: Game, id: String) -> Dictionary:
	for slot in game.players[0].consumables.size():
		var item: Dictionary = game.players[0].consumables[slot]
		if item.get("id", "") == id:
			return {"slot": slot, "token": item.token}
	return {}


func _routes(game: Game) -> bool:
	return _check(game.submit(0, "route", {"index": 0}) and game.submit(1, "route", {"index": 1})
		and game.phase == "playing", "both players enter test encounter")


func _leave_shop(game: Game) -> bool:
	return _check(game.submit(0, "ready") and game.submit(1, "ready") and game.phase == "route",
		"both players leave the shop")


func _clear(game: Game) -> bool:
	while game.phase == "playing":
		var left: Array = game.boards[0].legal_swaps()
		var right: Array = game.boards[1].legal_swaps()
		var pairs := left.filter(func(pair: Array) -> bool: return pair in right)
		var needed := 0 if game.players[0].damage < game.players[0].max_hp else 1
		pairs.append_array(right + left if needed == 1 else left + right)
		var choice: Array = pairs.filter(func(pair: Array) -> bool: return Board.shared_swap_allowed(game.boards, pair[0], pair[1]))
		if choice.is_empty() or not game.submit(0, "swap", {"from": choice[0][0], "to": choice[0][1]}):
			return _check(false, "fixture has an accepted shared move")
	return _check(game.phase == "shop", "fixture reaches shop")


func _check(condition: bool, message: String) -> bool:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)
	return condition
