extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Board = preload("res://scripts/core/board_model.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Game.new()
	game.swap_time = 0.0
	game.wave_time = 0.0
	var stages := {}
	for stage in range(1, 25):
		stages[stage] = {"hp": 1, "steps": 4, "reward": 5, "skills": [], "route_rewards": [3]}
	stages[1].hp = 100000
	stages[1].skills = ["freeze"]
	game.balance_overrides = {
		"opening_relic_selection": false, "campaign_stages": stages, "campaign_bosses": ["compression"],
		"campaign_skill_overrides": {"freeze": {"every": 1, "count": 1, "duration": 2}},
		"refresh_cost": 0,
	}
	root.add_child(game)
	game.start(13061, "campaign")
	_expect(game.snapshot().stage_count == 24 and game.snapshot().chapter == 1, "campaign starts a six-by-four progression")
	_expect(game.snapshot().upcoming_boss.id == "compression" and game.snapshot().upcoming_boss.stage == 4, "chapter start previews the known Boss")
	_choose_routes(game)
	_expect(game.base_steps == 4 and game.bonus_steps == 0 and game.players[0].enemy_skills[0].id == "freeze", "route selects skill and configurable clock")
	var first := _pick_shared(game)
	_expect(_move(game, first), "open a valid shared move")
	var activated := game.snapshot()
	_expect(activated.stage_moves == 1 and activated.base_steps == 3, "accepted move spends one base step and advances skill clock")
	_expect(activated.board_events.size() == 2 and activated.shared_locked.size() >= 1, "one live enemy applier per board and published lock mask")
	var blocked: Vector2i = activated.shared_locked[0]
	var neighboring := blocked + (Vector2i.LEFT if blocked.x > 0 else Vector2i.RIGHT)
	_expect(not _move(game, [blocked, neighboring]) and game.snapshot().stage_moves == 1 and game.base_steps == 3,
		"shared lock rejects both corresponding cells without ticking")
	for i in 2:
		game.players[i].max_hp = 1
		game.players[i].gold = 12 + i * 4
	_clear_encounter(game)
	_expect(game.phase == "shop" and game.stage_moves <= 3, "both dead enemies enter independent campaign shop")
	for i in 2:
		var reward: Dictionary = game.players[i].reward
		_expect(reward.interest == (2 if i == 0 else 3) and reward.steps == game.base_steps and reward.route == 3,
			"pre-award interest and only unused base steps are paid")
		_expect(reward.total == reward.base + reward.steps + reward.route + reward.interest
			and game.players[i].gold == reward.gold_before + reward.total, "reward sum and separate battle income reconcile")
	var preview: Array = game.players[0].next_routes.duplicate(true)
	_expect(preview.size() == 2 and preview[0].stage == 2 and preview[0].max_hp == 1, "shop previews the actual next route stock")

	var relic: Dictionary = game.players[0].offers[0]
	_expect(relic.kind == "relic", "campaign preserves first relic stock")
	_expect(game.submit(0, "buy", {"index": 0, "offer_id": relic.id, "stock_token": relic.stock_token}), "buy a native campaign relic")
	var resale: Dictionary = game.players[0].relic_sales[relic.id]
	var saved_gold: int = game.players[0].gold
	_expect(game.submit(0, "sell", {"kind": "relic", "id": relic.id, "token": resale.token}), "sell the equipped relic")
	_expect(game.players[0].gold == saved_gold + floori(float(relic.price) / 2.0)
		and relic.id not in game.players[0].inventory and relic.id not in game.players[0].relics,
		"sale pays normal refund and removes equipment")
	_expect(not game.submit(0, "sell", {"kind": "relic", "id": relic.id, "token": resale.token}), "replay sale does not pay twice")
	var bell := _buy_item(game, "bell")
	var hammer := _buy_item(game, "hammer")
	if bell.is_empty() or hammer.is_empty():
		_finish(game)
		return
	var hammer_sell := {"kind": "item", "slot": hammer.slot, "token": hammer.token}
	_expect(game.submit(0, "sell", hammer_sell), "sell a held consumable")
	var reissued := _buy_item(game, "hammer")
	if reissued.is_empty():
		_finish(game)
		return
	_expect(reissued.slot == hammer.slot and reissued.token != hammer.token and not game.submit(0, "sell", hammer_sell), "same-ID replacement rejects its prior inventory token")
	game.config.relic_shop_pool = ["night_road_iou"]
	_expect(game.submit(0, "refresh") and game.players[0].offers[0].id == "night_road_iou"
		and game.submit(0, "buy", {"index": 0}), "buy an authored Boss-entry relic through the normal stock action")
	_shop_done(game)
	_expect(game.stage == 2 and game.players[0].routes == preview, "shop preview survives unchanged into route selection")
	_choose_routes(game)
	_expect(game.submit(0, "use_item", bell) and game.bonus_steps == 1 and game.base_steps == 4 and game.stage_moves == 0,
		"bell adds bonus clock without consuming or ticking a shared step")
	_expect(not game.submit(0, "use_item", bell) and game.bonus_steps == 1, "consumed bell cannot replay")
	reissued.cell = Vector2i(-1, -1)
	_expect(not game.submit(0, "use_item", reissued) and not game.players[0].consumables[reissued.slot].is_empty(), "invalid targeting preserves item")
	reissued.cell = Vector2i(0, 0)
	_expect(game.submit(0, "use_item", reissued) and game.players[0].damage > 0 and game.stage_moves == 0
		and game.base_steps == 4 and game.bonus_steps == 1 and game.players[0].consumables[reissued.slot].is_empty(),
		"hammer resolves board damage through the shared no-swap path")
	_clear_encounter(game)
	_expect(game.phase == "shop" and game.bonus_steps == 1 and game.players[0].reward.steps == game.base_steps,
		"unused bonus remains excluded from the clear reward")
	for current in range(3, 25):
		_shop_done(game)
		var gold: int = game.players[0].gold
		_choose_routes(game)
		var on_boss := current % 4 == 0
		_expect(game.stage == current and game.snapshot().boss.is_empty() != on_boss and game.base_steps == (2 if on_boss else 4),
			"chapter structure and compression at stage %d" % current)
		_expect(game.bonus_steps == (1 if on_boss else 0) and game.players[0].gold == (maxi(0, gold - 2) if on_boss else gold),
			"authored Boss-only entry rule pays gold and adds a bonus step only at the correct phase")
		_clear_encounter(game)
		_expect(game.phase == ("won" if current == 24 else "shop"), "complete campaign stage %d" % current)
		if game.phase not in ["won", "shop"]:
			break
	_expect(game.phase == "won" and game.players[0].reward.total > 0, "stage 24 grants final Boss reward and closes the full run")
	_expect(game.submit(1, "restart") and game.run_mode == "campaign" and game.stage == 1 and game.players[0].consumables.all(func(item: Dictionary) -> bool: return item.is_empty()),
		"fresh campaign restart keeps mode and clears items")
	_check_rarity_draws(game)
	_finish(game)


func _check_rarity_draws(game: Node) -> void:
	var catalog: Dictionary = game.config.relic_catalog
	var counts := {}
	var weights: Dictionary = game.config.relic_rarity_weights
	var total_weight := 0.0
	for rarity in weights:
		total_weight += float(weights[rarity])
	var random := RandomNumberGenerator.new()
	random.seed = 17071
	const SAMPLES := 4000
	for sample in SAMPLES:
		var picks: Array = game._weighted_relic_stock(catalog.keys(), [], 1, random)
		if picks.is_empty():
			_expect(false, "campaign rarity draw has available stock")
			return
		var rarity: String = catalog[picks[0]].rarity
		counts[rarity] = int(counts.get(rarity, 0)) + 1
	for rarity in weights:
		var observed := float(counts.get(rarity, 0)) / float(SAMPLES)
		var expected := float(weights[rarity]) / total_weight
		_expect(absf(observed - expected) < 0.035, "weighted %s draw follows configured rarity rate" % rarity)
	print("RARITY STOCK %d draws %s" % [SAMPLES, counts])


func _buy_item(game: Node, wanted: String) -> Dictionary:
	for attempt in 16:
		var offers: Array = game.players[0].offers
		for i in offers.size():
			var offer: Dictionary = offers[i]
			if offer.kind == "item" and offer.id == wanted and game.submit(0, "buy", {"index": i, "stock_token": offer.stock_token}):
				var bag: Array = game.players[0].consumables
				for slot in bag.size():
					if bag[slot].get("id") == wanted:
						return {"slot": slot, "token": bag[slot].token}
		game.submit(0, "refresh")
	_expect(false, "could not buy %s" % wanted)
	return {}


func _pick_shared(game: Node) -> Array:
	var first: Array = game.boards[0].legal_swaps()
	var second: Array = game.boards[1].legal_swaps()
	var needed := -1
	for i in 2:
		if game.players[i].damage < game.players[i].max_hp:
			needed = i
			break
	for pair in first:
		if pair in second and Board.shared_swap_allowed(game.boards, pair[0], pair[1]):
			return pair
	for pair in (second + first if needed == 1 else first + second):
		if Board.shared_swap_allowed(game.boards, pair[0], pair[1]):
			return pair
	return []


func _clear_encounter(game: Node) -> void:
	while game.phase == "playing":
		if not _move(game, _pick_shared(game)):
			_expect(false, "no accepted move while trying to clear stage %d" % game.stage)
			break


func _move(game: Node, pair: Array) -> bool:
	return pair.size() == 2 and game.submit(0, "swap", {"from": pair[0], "to": pair[1]})


func _choose_routes(game: Node) -> void:
	_expect(game.submit(0, "route", {"index": 0}) and game.submit(1, "route", {"index": 1}), "independent routes accepted")
	_expect(game.players[0].monster != game.players[1].monster and game.players[0].max_hp == game.players[1].max_hp, "different targets start with equal HP")


func _shop_done(game: Node) -> void:
	_expect(game.submit(0, "ready") and game.submit(1, "ready") and game.phase == "route", "both independently finish campaign shop")


func _finish(game: Node) -> void:
	game.queue_free()
	print("CAMPAIGN FLOW %s" % ("PASS" if _failures == 0 else "FAILED (%d)" % _failures))
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
