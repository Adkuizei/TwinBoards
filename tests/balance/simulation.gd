extends RefCounted

const Session = preload("res://scripts/core/game_session.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Board = preload("res://scripts/core/board_model.gd")
const AXES := [Vector2i.RIGHT, Vector2i.DOWN]
const NONE := Vector2i(-1, -1)


class HeadlessSession extends Session:
	signal transaction_resolved(transaction: Dictionary)
	var trace:Array
	var recording:=false
	func submit(side:int,action:String,payload:Dictionary={}) -> bool:
		var ok=super.submit(side,action,payload)
		if ok and recording:
			trace.append([side,action,payload.duplicate(true),stage,phase,_route_random.state,_shop_random[0].state,_shop_random[1].state,players[0].gold,players[1].gold])
		return ok

	func _publish() -> void:
		revision += 1

	func _present_transaction(transaction: Dictionary, token: int) -> void:
		if token == move_id:
			transaction_resolved.emit(transaction)
			_finish_transaction(transaction)


var _game: HeadlessSession
var _result: Dictionary
var _stage: Dictionary
var _policy_rng := RandomNumberGenerator.new()
var _seen_ids := [{}, {}]
var _purchase_tiles := [{}, {}]
var _growth_tiles := [{}, {}]
var _seen_stock := {}
var _campaign := false
var max_stage := 24
var first_move_only := false


func run(tree: SceneTree, seed_value: int, options: Dictionary = {}) -> Dictionary:
	_game = HeadlessSession.new()
	_game.recording=options.has("trace")
	_game.trace=options.get("trace",[])
	_game.swap_time = 0.0
	_game.wave_time = 0.0
	_game.balance_overrides = options.get("config", {}).duplicate(true)
	var source: Variant = options.get("game_configuration", Data.DEFAULT_CONFIG)
	if source is String:
		source = ResourceLoader.load(source)
	if source == null or not source.has_method("to_runtime"):
		_game.free()
		return {"seed": seed_value, "won": false, "completed": 0, "broken": "invalid GameConfiguration source"}
	_game.game_configuration = source
	tree.root.add_child(_game)
	_policy_rng.seed = seed_value ^ 176931
	_campaign = options.get("run_mode", "quick") == "campaign"
	_result = {
		"seed": seed_value, "won": false, "completed": 0, "stages": [], "steps_used": 0, "steps_left": 0,
		"damage": [0, 0], "enemy_kills": [0, 0], "generated": [{}, {}], "removed": [{}, {}],
		"cross": {}, "cross_targets": {}, "cross_turns": 0, "effect_counts": {}, "enhancements": {},
		"relics": {}, "relic_turns": {}, "gold": {
			"start": [0, 0], "earned": [0, 0], "spent": [0, 0], "left": [0, 0],
			"enhanced": [0, 0], "bought": [0, 0], "refreshes": [0, 0],
			"interest": [0, 0], "remaining_steps": [0, 0], "sale_income": [0, 0],
		},
		"purchases": [], "shop_entries": [], "offer_counts": {}, "affordable_offers": {}, "opening": ["", ""],
		"waves": 0, "forced_removed": [0, 0], "natural_removed": [0, 0],
		"growth_applied": [0, 0], "growth_realized": [0, 0], "echo_base": [0, 0],
		"capped_turns": 0, "limited_turns": 0, "reshuffles": 0, "broken": "",
		"relic_sales": 0, "relic_replacements": 0, "items_used": {}, "enemy_events": {},
		"max_hit": [0, 0], "max_team_hit": 0, "max_waves": 0, "largest_turn_gap": 0,
		"damage_gap": 0, "damage_gap_ratio": 0.0, "formation": [{}, {}],
		"cross_count": 0, "numeric_saturation_turns": 0,
		"shop_relic_ids": [{}, {}],
	}
	_seen_stock.clear()
	_stage = {}
	_game.transaction_resolved.connect(_observe_turn)
	_game.start(seed_value, "campaign" if _campaign else "quick")
	if _game.players.size() != 2:
		_game.free()
		_result.broken = "configuration rejected"
		return _result
	_result.gold.start = [_game.players[0].gold, _game.players[1].gold]
	if options.get("fixed_from_start", false):
		for side in 2:
			_equip_control(side, _profile(options, side))
	_observe_formation(options, _game.stage)
	while _game.phase == "route":
		_begin_stage()
		for side in range(2):
			var route_index := _route(side, options.get("route_policy", "reward"))
			if not _game.submit(side, "route", {"index": route_index}):
				_result.broken = "route rejected"
				break
			_stage.route_indices[side] = route_index
			_stage.monsters[side] = int(_game.players[side].monster)
			var choices: Array = _game.players[side].get("opening_options", [])
			if _game.stage == 1 and not choices.is_empty():
				var desired: String = _profile(options, side).get("opening", options.get("opening_relic", ""))
				var choice := _opening_choice(choices, desired, int(_game.players[side].monster))
				if not _game.submit(side, "opening_relic", {"id": choice}):
					_result.broken = "opening relic rejected"
					break
				_result.opening[side] = choice
		if not _result.broken.is_empty() or _game.phase != "playing":
			if _result.broken.is_empty():
				_result.broken = "route did not start play"
			break
		_observe_formation(options, _game.stage)
		for side in range(2):
			for tile in _game.boards[side].tiles:
				_generated(side, tile)
		if _campaign:
			var encounter: Dictionary = _game.snapshot()
			_stage.boss = encounter.get("boss", {}).get("id", "")
			_stage.skills = [encounter.players[0].enemy_skills, encounter.players[1].enemy_skills]
		while _game.phase == "playing":
			if _campaign and _use_campaign_item(options):
				continue
			var move := _choose_move(options.get("strategy", "basic"))
			if move.is_empty():
				_result.broken = "no legal move"
				break
			_result.steps_used += 1
			_stage.steps_used += 1
			for side in range(2):
				for relic: String in _game.players[side].relics:
					if not relic.is_empty():
						_increment(_result.relic_turns, relic)
			if not _game.submit(move.side, "swap", {"from": move.a, "to": move.b}):
				_result.broken = "selected move rejected"
				break
			if first_move_only:
				break
		_record_stage()
		if _game.stage >= max_stage:
			break
		if not _result.broken.is_empty() or _game.phase != "shop":
			break
		_shop(options)
		if not _result.broken.is_empty():
			break
	_result.won = _game.phase == "won"
	_result.steps_left = _game.steps
	_result.gold.left = [_game.players[0].gold, _game.players[1].gold]
	_result.damage_gap = absi(int(_result.damage[0]) - int(_result.damage[1]))
	var combined_damage := int(_result.damage[0]) + int(_result.damage[1])
	_result.damage_gap_ratio = float(_result.damage_gap) / maxi(1, combined_damage)
	for side in range(2):
		_result.gold.earned[side] = _result.gold.left[side] - _result.gold.start[side] + _result.gold.spent[side]
	for purchase in _result.purchases:
		purchase.exposure_steps = _result.steps_used - int(purchase.bought_at_move)
	_game.free()
	return _result


func _begin_stage() -> void:
	_seen_ids = [{}, {}]
	_purchase_tiles = [{}, {}]
	_growth_tiles = [{}, {}]
	_stage = {
		"stage": _game.stage, "reached": true, "won": false, "steps_used": 0, "steps_left": 0,
		"damage": [0, 0], "hp": [0, 0], "damage_by_element": [[], []], "enemy_kills": [0, 0],
		"entered_gold": [_game.players[0].gold, _game.players[1].gold], "left_gold": [0, 0],
		"cross": {}, "cross_turns": 0, "waves": 0, "max_waves": 0, "max_hit": [0, 0],
		"route_indices": [-1, -1], "monsters": [-1, -1],
		"growth_applied": [0, 0], "growth_realized": [0, 0], "echo_base": [0, 0],
	}


func _record_stage() -> void:
	_stage.won = _game.phase in ["shop", "won"]
	_stage.steps_left = _game.steps
	for side in range(2):
		var player: Dictionary = _game.players[side]
		_stage.damage[side] = int(player.damage)
		_stage.hp[side] = int(player.max_hp)
		_stage.damage_by_element[side] = player.damage_by_element.duplicate()
		_stage.enemy_kills[side] = int(player.damage >= player.max_hp)
		_stage.left_gold[side] = int(player.gold)
		_result.damage[side] += _stage.damage[side]
		_result.enemy_kills[side] += _stage.enemy_kills[side]
		if _campaign:
			var reward: Dictionary = player.get("reward", {})
			_result.gold.interest[side] += int(reward.get("interest", 0))
			_result.gold.remaining_steps[side] += int(reward.get("steps", 0))
	if _campaign:
		_stage.upgrades = [_game.players[0].pool_upgrades.size(), _game.players[1].pool_upgrades.size()]
		_stage.pool_rates = [_imprint_probabilities(0), _imprint_probabilities(1)]
	_result.completed += int(_stage.won)
	_result.stages.append(_stage)


func _imprint_probabilities(side: int) -> Dictionary:
	var probabilities := {}
	for id: String in _game.config.get("imprint_catalog", Data.POOL_UPGRADES):
		var upgrade := Data.pool_upgrade(id, _game.config)
		var entry: Dictionary = _game.boards[side].distribution(int(upgrade.element))
		probabilities[id] = float(entry.chance) * float(entry.probabilities.get(upgrade.property, 0.0))
	return probabilities


func _route(side: int, route_policy: String) -> int:
	var player: Dictionary = _game.players[side]
	var routes: Array = player.routes
	var opening: Array = player.get("opening_options", []) if _game.stage == 1 and route_policy == "compatible" else []
	var richest := 0
	var best := -1
	for i in range(routes.size()):
		var weakness := Data.counter_for(int(routes[i].element), _game.config)
		var compatible := (weakness == Data.Element.METAL and "metal_stamp" in opening
			or weakness == Data.Element.WATER and "water_echo" in opening)
		var score := int(routes[i].gold) + (1000000 if compatible else 0)
		if score > best:
			richest = i
			best = score
	return richest


func _opening_choice(choices: Array, desired: String, monster: int) -> String:
	if desired in choices:
		return desired
	var weakness := Data.counter_for(monster, _game.config)
	if weakness == Data.Element.METAL and "metal_stamp" in choices:
		return "metal_stamp"
	if weakness == Data.Element.WATER and "water_echo" in choices and "metal_stamp" not in choices:
		return "water_echo"
	for id in ["triad", "element_aid", "metal_stamp", "twin_stamp", "water_echo"]:
		if id in choices:
			return id
	return str(choices[0])


func _choose_move(strategy: String) -> Dictionary:
	var candidates := {}
	var unfinished := [false, false]
	var need := [0.0, 0.0]
	for side in range(2):
		var player: Dictionary = _game.players[side]
		unfinished[side] = int(player.damage) < int(player.max_hp)
		need[side] = 1.0 + (float(player.max_hp) - float(player.damage)) / float(player.max_hp) if unfinished[side] else 0.02
		for pair in _game.boards[side].legal_swaps():
			if _campaign and (_game.boards[1 - side].is_locked(pair[0]) or _game.boards[1 - side].is_locked(pair[1])):
				continue
			var packed := Vector4i(pair[0].x, pair[0].y, pair[1].x, pair[1].y)
			if not candidates.has(packed):
				candidates[packed] = {"a": pair[0], "b": pair[1], "legal": [false, false], "side": side}
			candidates[packed].legal[side] = true
	if candidates.is_empty():
		return {}
	var all: Array = candidates.values()
	if strategy == "random":
		return all[_policy_rng.randi_range(0, all.size() - 1)]
	var actor := (_game.stage + int(_stage.steps_used)) % 2
	if not unfinished[actor]:
		actor = 1 - actor
	var private_side := actor if strategy == "private" else -1
	if private_side >= 0 and not all.any(func(move: Dictionary) -> bool: return move.legal[private_side]):
		private_side = 1 - private_side
	var best := -1.0
	var winners: Array = []
	var counter := [Data.counter_for(_game.players[0].monster, _game.config), Data.counter_for(_game.players[1].monster, _game.config)]
	for move: Dictionary in all:
		if private_side >= 0 and not move.legal[private_side]:
			continue
		var value := 0.0
		for side in range(2):
			if (private_side < 0 or side == private_side) and move.legal[side]:
				value += (float(unfinished[side]) if strategy == "immediate" else need[side]) * _estimate(_game.boards[side], move.a, move.b, counter[side])
		if value > best and not is_equal_approx(value, best):
			best = value
			winners = [move]
		elif is_equal_approx(value, best):
			winners.append(move)
	var selected: Dictionary = winners[_policy_rng.randi_range(0, winners.size() - 1)]
	selected.side = actor if selected.legal[actor] else 1 - actor
	return selected


func _estimate(board: Board, a: Vector2i, b: Vector2i, counter: int) -> float:
	var cells := {}
	board.swap(a, b)
	for center in [a, b]:
		var element := board.element_at(center)
		for axis: Vector2i in AXES:
			var start: Vector2i = center
			var last: Vector2i = center
			while board.element_at(start - axis) == element:
				start -= axis
			while board.element_at(last + axis) == element:
				last += axis
			if (last - start).length_squared() < 4:
				continue
			while start != last + axis:
				cells[start] = true
				start += axis
	var damage := 0.0
	for coord: Vector2i in cells:
		var tile := board.at(coord)
		var multiplier := float(_game.config.counter_multiplier) if tile.element == counter else 1.0
		damage += float(tile.value) * multiplier
	board.swap(a, b)
	return damage


func _profile(options: Dictionary, side: int) -> Dictionary:
	var profiles: Array = options.get("builds", [])
	return profiles[side] if side < profiles.size() else {}


func _shop(options: Dictionary) -> void:
	var mode: String = options.get("shopping", "regular")
	var fixed_after := int(options.get("fixed_after_stage", 1))
	for side in range(2):
		var profile := _profile(options, side)
		_record_shop_entry(side)
		_observe_offers(side)
		if mode == "fixed" and _game.stage == fixed_after:
			_equip_control(side, profile)
		elif mode == "fixed" and _game.stage > fixed_after and options.get("spend_after_fixed", false):
			_spend_after_fixed(side, profile)
		elif mode in ["regular", "hunt"]:
			_shop_side(side, mode, profile, int(options.get("hunt_refreshes", 2)), options.get("hunt_growth", false))
			if _campaign and options.get("use_items", true):
				_buy_for(side, {"items": ["bell", "hammer", "dye", "prism", "seed", "compass", "twin_dice", "chaos_dice"]}, "item")
			if _campaign and mode == "regular" and options.get("replace_relics", true):
				_replace_relic(side)
		_observe_formation(options, _game.stage + 1)
		_stage["empty"] = _stage.get("empty", 0) + int(_game.players[side].offers.is_empty())
		if not _game.submit(side, "ready"):
			_result.broken = "shop ready rejected"
			return


func _record_shop_entry(side: int) -> void:
	var player: Dictionary = _game.players[side]
	var entry := {
		"side": side, "stage": _game.stage, "gold": int(player.gold), "stock_cost": 0,
		"stock_size": player.offers.size(), "imprint_price": -1, "cheapest_relic": -1,
	}
	for offer in player.offers:
		var price := int(offer.price)
		entry.stock_cost += price
		if offer.kind == "upgrade":
			entry.imprint_price = price
		elif offer.kind == "relic" and (entry.cheapest_relic < 0 or price < entry.cheapest_relic):
			entry.cheapest_relic = price
	_result.shop_entries.append(entry)


func _equip_control(side: int, profile: Dictionary) -> void:
	var player: Dictionary = _game.players[side]
	var relics: Array = profile.get("relics", [])
	var slot := 0
	for relic: String in relics:
		if not Data.relic(relic, _game.config).is_empty() and slot < player.relics.size():
			var old: int = player.relics.find(relic)
			if old >= 0:
				player.relics[old] = ""
			player.relics[slot] = relic
			if relic not in player.inventory:
				player.inventory.append(relic)
			slot += 1
	for id: String in profile.get("upgrades", []):
		var upgrade := Data.pool_upgrade(id, _game.config)
		if not upgrade.is_empty() and float(upgrade.amount) > 0.0:
			upgrade.id = id
			player.pool_upgrades.append(upgrade)
	for id: String in profile.get("fixed_items", []):
		_game._put_item(player, id, 0)


func _shop_side(side: int, mode: String, profile: Dictionary, refresh_limit: int, continue_growth: bool) -> void:
	var player: Dictionary = _game.players[side]
	if mode == "regular":
		# Buy an affordable imprint first, then one relic if money and a free slot remain.
		_buy_for(side, profile, "upgrade")
		if "" in player.relics:
			_buy_for(side, profile, "relic")
		return
	var imprint_bought := false
	for attempt in range(maxi(0, refresh_limit) + 1):
		_buy_for(side, profile, "upgrade", true)
		_buy_for(side, profile, "relic", true)
		if continue_growth and not imprint_bought:
			imprint_bought = _buy_for(side, profile, "upgrade", true, true, 7)
		if attempt >= refresh_limit or not _missing_profile_item(player, profile):
			return
		if not _refresh_shop(side):
			return


func _spend_after_fixed(side: int, profile: Dictionary) -> void:
	var player: Dictionary = _game.players[side]
	for visit in range(2):
		_buy_for(side, profile, "upgrade")
		while "" in player.relics:
			var count: int = player.inventory.size()
			_buy_for(side, profile, "relic")
			if player.inventory.size() == count:
				break
		if visit == 1 or not _can_spend_after_refresh(player) or not _refresh_shop(side):
			return


func _can_spend_after_refresh(player: Dictionary) -> bool:
	var budget := int(player.gold) - maxi(0, int(_game.config.refresh_cost))
	if "" in player.relics:
		var prices: Dictionary = _game.config.get("relic_prices", {})
		var relics: Dictionary = _game.config.get("relic_catalog", Data.RELICS)
		for id in relics:
			if id not in player.inventory and maxi(0, int(prices.get(id, relics[id].price))) <= budget:
				return true
	for id in _game.config.get("imprint_catalog", Data.POOL_UPGRADES):
		var offer := Data.pool_upgrade(id, _game.config)
		if float(offer.amount) > 0.0 and int(offer.price) <= budget:
			return true
	return false


func _refresh_shop(side: int) -> bool:
	var player: Dictionary = _game.players[side]
	var cost := _game._refresh_price(side)
	var old_gold: int = player.gold
	if not _game.submit(side, "refresh"):
		return false
	_result.gold.spent[side] += old_gold - int(player.gold)
	_stage["refresh_cost"] = _stage.get("refresh_cost", 0) + cost
	_result.gold.refreshes[side] += 1
	_observe_offers(side)
	return true


func _missing_profile_item(player: Dictionary, profile: Dictionary) -> bool:
	for id: String in profile.get("relics", []):
		if id not in player.inventory:
			return true
	for id: String in profile.get("upgrades", []):
		if not _owns_upgrade(player, id):
			return true
	return false


func _owns_upgrade(player: Dictionary, id: String) -> bool:
	return player.pool_upgrades.any(func(upgrade: Dictionary) -> bool: return upgrade.id == id)


func _observe_formation(options: Dictionary, available_stage: int) -> void:
	for side in 2:
		if not _result.formation[side].is_empty():
			continue
		var profile := _profile(options, side)
		var relics: Array = profile.get("relics", [])
		var imprints: Array = profile.get("upgrades", [])
		if relics.is_empty() and imprints.is_empty():
			continue
		var player: Dictionary = _game.players[side]
		if relics.all(func(id: String) -> bool: return id in player.relics) and imprints.all(func(id: String) -> bool: return _owns_upgrade(player, id)):
			_result.formation[side] = {"stage": available_stage, "move": _result.steps_used}


func _buy_for(side: int, profile: Dictionary, kind: String, requested_only: bool = false,
		repeat_imprint: bool = false, reserve: int = 0) -> bool:
	var player: Dictionary = _game.players[side]
	var field: String = {"upgrade": "upgrades", "item": "items", "relic": "relics"}[kind]
	var preferences: Array = profile.get(field, [])
	if kind == "item" and not player.consumables.any(func(entry: Dictionary) -> bool: return entry.is_empty()):
		return false
	var selected := -1
	var priority := 0
	for index in range(player.offers.size()):
		var offer: Dictionary = player.offers[index]
		if offer.kind != kind or int(offer.price) > int(player.gold) - reserve:
			continue
		if requested_only and (offer.id not in preferences or (kind == "upgrade" and not repeat_imprint and _owns_upgrade(player, offer.id))):
			continue
		var weight := preferences.size() - preferences.find(offer.id) if offer.id in preferences else 1
		if weight > priority:
			selected = index
			priority = weight
	if selected < 0:
		return false
	var offer: Dictionary = player.offers[selected].duplicate()
	var before_gold: int = player.gold
	if not _game.submit(side, "buy", {"index": selected, "offer_id": offer.id, "stock_token": offer.stock_token}):
		_result.broken = "visible affordable purchase rejected"
		return false
	_result.gold.spent[side] += before_gold - int(player.gold)
	_result.gold.bought[side] += 1
	if kind == "relic":
		_increment(_result.shop_relic_ids[side], offer.id)
	_result.purchases.append({
		"id": offer.id, "kind": kind, "side": side, "stage": _game.stage, "price": offer.price,
		"bought_at_move": _result.steps_used, "exposure_steps": 0, "first_spawn": -1, "first_clear": -1,
		"element": offer.get("element", -1), "property": offer.get("property", ""),
	})
	return true


func _observe_offers(side: int) -> void:
	var player: Dictionary = _game.players[side]
	for offer in player.offers:
		var key := "%d/%d/%s" % [side, int(offer.stock_token), str(offer.id)]
		if _seen_stock.has(key):
			continue
		_seen_stock[key] = true
		_increment(_result.offer_counts, offer.id)
		if int(offer.price) <= int(player.gold):
			_increment(_result.affordable_offers, offer.id)


func _observe_turn(transaction: Dictionary) -> void:
	var cross := false
	var wave_count: int = transaction.waves.size()
	var first_hit: int = transaction.damage[0]
	var second_hit: int = transaction.damage[1]
	_result.max_team_hit = maxi(_result.max_team_hit, first_hit + second_hit)
	_result.largest_turn_gap = maxi(_result.largest_turn_gap, absi(first_hit - second_hit))
	_result.max_waves = maxi(_result.max_waves, wave_count)
	_stage.max_waves = maxi(_stage.max_waves, wave_count)
	for event: Dictionary in transaction.get("board_events", []):
		var skill: String = event.get("skill", "")
		if not skill.is_empty():
			_increment(_result.enemy_events, skill)
	for wave: Dictionary in transaction.waves:
		if _observe_wave(wave):
			cross = true
	_result.cross_turns += int(cross)
	_stage.cross_turns += int(cross)
	_result.capped_turns += int(transaction.capped)
	_result.limited_turns += int(transaction.safety_limited)
	_result.numeric_saturation_turns += int(transaction.get("numeric_saturated", false))
	_result.reshuffles += int(transaction.reshuffled)
	for side in range(2):
		_result.max_hit[side] = maxi(_result.max_hit[side], int(transaction.damage[side]))
		_stage.max_hit[side] = maxi(_stage.max_hit[side], int(transaction.damage[side]))
		_result.gold.enhanced[side] += int(transaction.gold[side])
		if transaction.reshuffled:
			for tile in transaction.boards[side]:
				_generated(side, tile)


func _replace_relic(side: int) -> void:
	var player: Dictionary = _game.players[side]
	if "" in player.relics:
		return
	var ranks := ["adversity_moon", "triad", "fire_water", "twin_star", "twin_sun", "element_aid",
		"four_signs", "metal_stamp", "water_echo", "chain_echo", "twin_stamp", "wood_root", "blast_stamp", "gold_seed"]
	var worst: String = player.relics[0]
	for id: String in player.relics:
		if ranks.find(id) < ranks.find(worst):
			worst = id
	var candidate := ""
	var sales: Dictionary = _game.snapshot().players[side].get("relic_sales", {})
	var sale: Dictionary = sales.get(worst, {})
	if sale.is_empty():
		return
	for offer: Dictionary in player.offers:
		if offer.kind == "relic" and ranks.find(offer.id) > maxi(ranks.find(candidate), ranks.find(worst)) and int(offer.price) <= int(player.gold) + int(sale.refund):
			candidate = offer.id
	if candidate.is_empty():
		return
	var prior: int = player.gold
	if _game.submit(side, "sell", {"kind": "relic", "id": worst, "token": sale.token}):
		_stage["refund"] = _stage.get("refund", 0) + int(sale.refund)
		_result.relic_sales += 1
		_result.gold.sale_income[side] += int(player.gold) - prior
		_buy_for(side, {"relics": [candidate]}, "relic", true)
		_result.relic_replacements += int(candidate in player.relics)


func _use_campaign_item(options: Dictionary) -> bool:
	if not options.get("use_items", true) or _game.steps > 3:
		return false
	for side in 2:
		var player: Dictionary = _game.players[side]
		if player.damage >= player.max_hp and _game.players[1 - side].damage >= _game.players[1 - side].max_hp:
			return false
		for slot in player.consumables.size():
			var item: Dictionary = player.consumables[slot]
			if item.is_empty():
				continue
			var payload := _item_payload(side, item, options.get("strategy") == "private")
			if payload.is_empty() and item.target != "none":
				continue
			payload.slot = slot
			payload.token = item.token
			if _game.submit(side, "use_item", payload):
				_increment(_result.items_used, item.id)
				return true
	return false


func _item_payload(side: int, item: Dictionary, private_view: bool) -> Dictionary:
	var board: Board = _game.boards[side]
	var best: Dictionary = {}
	var best_weight := -1
	if item.target == "none":
		return best
	for y in range(1, board.size - 1):
		for x in range(1, board.size - 1):
			var coord := Vector2i(x, y)
			var tile: Dictionary = board.at(coord)
			if item.id == "hammer":
				var weight := int(tile.value) + (20 if not str(tile.special).is_empty() else 0)
				if weight > best_weight:
					best = {"cell": coord}
					best_weight = weight
			elif item.id == "seed" and not board.is_blocked(coord) and str(tile.special).is_empty():
				return {"cell": coord}
			elif item.id == "prism" and not board.is_blocked(coord):
				var other: Board = _game.boards[1 - side]
				if not other.is_blocked(coord) and (private_view or other.at(coord).element != tile.element):
					return {"cell": coord}
			elif item.id in ["dye", "compass"] and not board.is_locked(coord):
				for axis: Vector2i in AXES:
					var color := board.element_at(coord - axis)
					if color < 0 or color == tile.element or color != board.element_at(coord + axis):
						continue
					if item.id == "dye":
						return {"cell": coord, "element": color}
					for index in board.tiles.size():
						var from := Vector2i(index % board.size, index / board.size)
						if (from - coord).abs().x + (from - coord).abs().y > 1 and not board.is_locked(from) and board.element_at(from) == color:
							return {"from": from, "to": coord}
	return best


func _observe_wave(wave: Dictionary) -> bool:
	_result.waves += 1
	_stage.waves += 1
	var size := int(_game.config.board_size)
	for side in range(2):
		for drop in wave.drops[side]:
			if drop.from.y < 0:
				_generated(side, wave.after_drop[side][drop.to.y * size + drop.to.x])
		for coord: Vector2i in wave.removed[side]:
			var tile: Dictionary = wave.before[side][coord.y * size + coord.x]
			_count_tile(_result.removed[side], tile)
			_mark_purchased_clear(side, tile)
			var growth := int(_growth_tiles[side].get(tile.id, 0))
			if growth > 0:
				_result.growth_realized[side] += growth
				_stage.growth_realized[side] += growth
				_growth_tiles[side].erase(tile.id)
			if not str(tile.special).is_empty():
				_increment(_result.enhancements, tile.special)
		for match_group in wave.matches[side]:
			_result.natural_removed[side] += int(match_group.count)
		_result.forced_removed[side] += wave.forced[side].size()
	var origins := {}
	for effect: Dictionary in wave.effects:
		var enhancement_id: String = effect.get("special", "")
		var relic_id: String = effect.get("relic", "")
		_increment(_result.effect_counts, enhancement_id if not enhancement_id.is_empty() else (relic_id if not relic_id.is_empty() else effect.kind))
		if effect.kind == "growth":
			var side := int(effect.target)
			var amount := int(effect.amount)
			var tile_id := int(effect.target_tile_id)
			_growth_tiles[side][tile_id] = int(_growth_tiles[side].get(tile_id, 0)) + amount
			_result.growth_applied[side] += amount
			_stage.growth_applied[side] += amount
		elif effect.kind == "echo":
			_result.echo_base[effect.source] += int(effect.amount)
			_stage.echo_base[effect.source] += int(effect.amount)
		if not relic_id.is_empty():
			_increment(_result.relics, relic_id)
		if effect.source == effect.target:
			continue
		var id: String = relic_id if not relic_id.is_empty() else enhancement_id
		var origin: Vector2i = effect.get("origin", NONE)
		var key := "%s/%d/%d/%d" % [id, int(effect.source), origin.x, origin.y]
		_increment(_result.cross_targets, id)
		if origins.has(key):
			continue
		origins[key] = true
		_increment(_result.cross, id)
		_increment(_stage.cross, id)
		_result.cross_count += 1
	return not origins.is_empty()


func _generated(side: int, tile: Dictionary) -> void:
	var id := int(tile.id)
	if _seen_ids[side].has(id):
		return
	_seen_ids[side][id] = true
	_count_tile(_result.generated[side], tile)
	_mark_purchased_spawn(side, tile)


func _mark_purchased_spawn(side: int, tile: Dictionary) -> void:
	if str(tile.special).is_empty():
		return
	var matching: Array[int] = []
	for index in range(_result.purchases.size()):
		var entry: Dictionary = _result.purchases[index]
		if int(entry.side) == side and int(entry.element) == int(tile.element) and entry.property == tile.special:
			if int(entry.first_spawn) < 0:
				entry.first_spawn = int(_result.steps_used) - int(entry.bought_at_move)
			if int(entry.first_clear) < 0:
				matching.append(index)
	if not matching.is_empty():
		_purchase_tiles[side][tile.id] = matching


func _mark_purchased_clear(side: int, tile: Dictionary) -> void:
	for index in _purchase_tiles[side].get(tile.id, []):
		var entry: Dictionary = _result.purchases[index]
		if int(entry.first_clear) < 0 and entry.property == tile.special:
			entry.first_clear = int(_result.steps_used) - int(entry.bought_at_move)
	_purchase_tiles[side].erase(tile.id)


func _count_tile(histogram: Dictionary, tile: Dictionary) -> void:
	var element := str(tile.element)
	if not histogram.has(element):
		histogram[element] = {}
	var property: String = tile.special
	_increment(histogram[element], "normal" if property.is_empty() else property)


func _increment(histogram: Dictionary, key: String) -> void:
	histogram[key] = int(histogram.get(key, 0)) + 1
