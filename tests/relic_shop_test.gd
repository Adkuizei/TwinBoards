extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Data = preload("res://scripts/core/game_data.gd")
const PRICES := {"common": 4, "rare": 5, "epic": 6, "legendary": 7}

var trades := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Game.new()
	if "rc2" in OS.get_cmdline_user_args(): game.game_configuration=preload("res://data/rc2/lean.tres")
	game.swap_time = 0
	game.wave_time = 0
	game.balance_overrides = {"campaign_stages": {1: {"hp": 1, "skills": []}},
		"opening_relic_selection": false, "refresh_cost": 0}
	root.add_child(game)
	var catalog: Dictionary = Data.defaults(game.game_configuration, "campaign").relic_catalog
	var expanded := 0
	for id: String in catalog:
		var relic: Dictionary = catalog[id]
		expanded += int(not relic.is_legacy)
		_check(relic.price == PRICES[relic.rarity], id, "rarity tier price")
		_trade(game, id, int(relic.price), relic.rarity, 74301 + expanded)
	_check(expanded == 50 and trades == 64, "catalog", "all 64 entries traded, including 50 additions")
	_check_default_stock(game, catalog)
	print("PHASE FIVE SHOP: %d/64 purchase, equip, sale and replay checks; %d failures" % [trades, failures])
	game.free()
	quit(int(failures > 0))


func _trade(game: Game, id: String, price: int, rarity: String, game_seed: int) -> void:
	game.balance_overrides.relic_shop_pool = [id]
	game.start(game_seed, "campaign")
	if not _reach_shop(game):
		_check(false, id, "cannot reach native shop")
		return
	var player: Dictionary = game.players[0]
	var slot: int = player.offers.find_custom(func(offer: Dictionary) -> bool: return offer.id == id and offer.kind == "relic")
	if slot < 0:
		_check(false, id, "native stock did not offer relic")
		return
	var offer: Dictionary = player.offers[slot]
	var coins: int = player.gold
	var buy := {"index": slot, "offer_id": id, "stock_token": offer.stock_token, "expected_price": price}
	if not _check(offer.price == price and offer.rarity == rarity and game.submit(0, "buy", buy), id, "price, rarity and purchase"):
		return
	var refund: Dictionary = player.relic_sales[id]
	_check(player.gold == coins - price and player.relics[0] == id and id in player.inventory
		and id not in game.players[1].inventory, id, "gold, automatic equip and inventory isolation")
	_check(game.submit(0, "unequip", {"slot": 0}) and player.relics[0] == "" and id in player.inventory,
		id, "unequip keeps ownership")
	_check(game.submit(0, "equip", {"id": id, "slot": 4}) and player.relics[4] == id, id, "manual equip into fifth slot")
	var sale := {"kind": "relic", "id": id, "token": refund.token}
	var sale_bonus := 1 if id == "secondhand_drawer" else 0
	_check(game.submit(0, "sell", sale) and player.gold == coins - price + int(refund.refund) + sale_bonus
		and id not in player.inventory and id not in player.relics, id, "native sale and equipped state cleanup")
	_check(not game.submit(0, "sell", sale), id, "duplicate sale rejected")
	trades += 1


func _check_default_stock(game: Game, catalog: Dictionary) -> void:
	game.balance_overrides.erase("relic_shop_pool")
	game.start(85530, "campaign")
	if not _reach_shop(game):
		_check(false, "catalog", "cannot reach unrestricted shop")
		return
	var seen := {}
	var rarities := {}
	for iteration in 350:
		for offer: Dictionary in game.players[0].offers:
			if offer.kind == "relic":
				seen[offer.id] = true
				rarities[offer.rarity] = int(rarities.get(offer.rarity, 0)) + 1
		if iteration < 349:
			game.submit(0, "refresh", {"expected_price": 0})
	_check(seen.size() == catalog.size() and seen.has("metal_stamp"), "catalog", "all 64 appear in unrestricted shop refreshes")
	_check(int(rarities.get("common", 0)) > int(rarities.get("rare", 0))
		and int(rarities.get("rare", 0)) > int(rarities.get("epic", 0))
		and int(rarities.get("epic", 0)) > int(rarities.get("legendary", 0)), "catalog", "rarity weights affect real stock")
	print("PHASE FIVE STOCK: %d unique offers across 350 shops, draws by tier %s" % [seen.size(), str(rarities)])


func _reach_shop(game: Game) -> bool:
	game.submit(0, "route", {"index": 0})
	game.submit(1, "route", {"index": 0})
	for attempt in 8:
		if game.phase != "playing":
			break
		var side := 0 if game.players[0].damage < game.players[0].max_hp else 1
		var moves: Array = game.boards[side].legal_swaps(true)
		if moves.is_empty():
			break
		var move: Array = moves[0]
		if not game.submit(side, "swap", {"from": move[0], "to": move[1]}):
			break
	return game.phase == "shop"


func _check(ok: bool, id: String, details: String) -> bool:
	if not ok:
		failures += 1
		push_error("%s: %s" % [id, details])
	return ok
