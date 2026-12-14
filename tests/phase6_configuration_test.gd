extends SceneTree

const Data = preload("res://scripts/core/game_data.gd")
const Game = preload("res://scripts/core/game_session.gd")
const WideShop = preload("res://data/phase6/game_configuration.tres")
const LowerRefresh = preload("res://data/phase6/refresh_configuration.tres")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := Data.defaults(Data.DEFAULT_CONFIG, "campaign")
	var candidate := Data.defaults(WideShop, "campaign")
	var lower_refresh := Data.defaults(LowerRefresh, "campaign")
	_expect(Data.DEFAULT_CONFIG.validation_errors().is_empty() and WideShop.validation_errors().is_empty()
		and LowerRefresh.validation_errors().is_empty(),
		"both native configuration resources validate")
	_expect(original.shop_size == 4 and candidate.shop_size == 5,
		"candidate adds a shop slot while preserving the baseline source")
	_expect(original.refresh_cost == 2 and lower_refresh.refresh_cost == 1, "refresh control changes only its quote")
	for key: String in original:
		if key != "shop_size":
			_expect(original[key] == candidate[key], "only shop size changes; verified " + key)
		if key != "refresh_cost":
			_expect(original[key] == lower_refresh[key], "only refresh price changes; verified " + key)
	_expect(original.relic_catalog.size() == 64 and Data.RELICS.size() == 14,
		"previous and candidate resource support the original comparison pool")
	_check_stock(Data.DEFAULT_CONFIG, 3, 2)
	_check_stock(WideShop, 4, 2)
	_check_stock(LowerRefresh, 3, 1)
	print("PHASE SIX CONFIG %s" % ("PASS" if _failures == 0 else "FAILED %d" % _failures))
	quit(int(_failures > 0))


func _check_stock(resource: Resource, relic_count: int, refresh_price: int) -> void:
	var game := Game.new()
	game.game_configuration = resource
	game.swap_time = 0.0
	game.wave_time = 0.0
	game.balance_overrides = {"opening_relic_selection": false, "campaign_stages": {1: {"hp": 1}}}
	root.add_child(game)
	game.start(6360, "campaign")
	game.submit(0, "route", {"index": 0})
	game.submit(1, "route", {"index": 0})
	while game.phase == "playing" and game.steps > 0:
		var side := 0 if game.players[0].damage < game.players[0].max_hp else 1
		var legal: Array = game.boards[side].legal_swaps(true)
		if legal.is_empty() or not game.submit(side, "swap", {"from": legal[0][0], "to": legal[0][1]}):
			break
	_expect(game.phase == "shop", "win reaches the real campaign shop")
	for side in 2:
		var counts := {"relic": 0, "item": 0, "upgrade": 0}
		for offer: Dictionary in game.players[side].offers:
			counts[offer.kind] += 1
		_expect(counts == {"relic": relic_count, "item": 2, "upgrade": 1},
			"stock change only adds one relic offer per player")
	var wallet: int = game.players[0].gold
	_expect(game.submit(0, "refresh", {"expected_price": refresh_price}) and game.players[0].gold == wallet - refresh_price,
		"live shop charges its selected Resource price")
	game.free()


func _expect(ok: bool, details: String) -> void:
	if not ok:
		_failures += 1
		push_error(details)
