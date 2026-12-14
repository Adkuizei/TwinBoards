extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Lan = preload("res://scripts/core/lan_session.gd")
const Data = preload("res://scripts/core/game_data.gd")
const GameConfig = preload("res://scripts/data/game_configuration.gd")
const SHOP_RELIC := "market_corridor_pass"

var _game: Game
var _net: Lan
var _host := false
var _failed := false
var _done := false
var _buy_sent := false
var _relic_buy_sent := false
var _refresh_sent := false
var _refresh_gold := 0
var _first_stock := 0
var _tested_shop := false
var _item_command: Dictionary = {}
var _replay_sent := false
var _replay_checked := false
var _used := false
var _saw_enemy := false
var _saw_host_rule := false
var _drive_queued := false
var _last_command_revision := -1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args[0] not in ["host", "client"]:
		push_error("Use -- host|client PORT [ADDRESS]")
		quit(2)
		return
	_host = args[0] == "host"
	_game = Game.new()
	_game.name = "GameSession"
	_game.swap_time = 0.04
	_game.wave_time = 0.05
	if _host:
		var custom := Data.DEFAULT_CONFIG.duplicate() as GameConfig
		custom.expedition_settings = custom.expedition_settings.duplicate()
		custom.expedition_settings.refresh_cost = 6
		custom.expedition_settings.relic_shop_pool = [SHOP_RELIC]
		custom.expedition_settings.relic_prices = {SHOP_RELIC: 2}
		custom.expedition_settings.relic_rarity_weights = {"common": 0, "rare": 1, "epic": 0, "legendary": 0}
		custom.expanded_relics = custom.expanded_relics.duplicate()
		for index in custom.expanded_relics.entries.size():
			var entry = custom.expanded_relics.entries[index]
			if entry.id == SHOP_RELIC:
				var edited = entry.duplicate()
				edited.rules = entry.rules.duplicate(true)
				edited.rules.append({"on": "wave", "op": "gold", "amount": 3, "target": "ally", "limit": 1})
				custom.expanded_relics.entries[index] = edited
				break
		_game.game_configuration = custom
	_game.balance_overrides = {
		"opening_relic_selection": false,
		"campaign_item_pool": ["bell"],
		"campaign_stages": {1: {"hp": 1, "steps": 4, "skills": []}, 2: {"hp": 100000, "steps": 4, "skills": ["freeze"]}},
		"campaign_skill_overrides": {"freeze": {"count": 1, "every": 1}},
	}
	root.add_child(_game)
	_net = Lan.new()
	_net.name = "LanSession"
	root.add_child(_net)
	_net.setup(_game)
	_net.state_changed.connect(_state_received)
	var address := args[2] if args.size() >= 3 else "127.0.0.1"
	var result := _net.host(int(args[1]), false, 13061, "campaign") if _host else _net.join(address, int(args[1]))
	if result != OK:
		_expect(false, "ENet initialization failed")
		_finish()
		return
	await create_timer(12.0).timeout
	if not _done:
		_expect(false, "campaign LAN timed out in %s" % _net.snapshot().get("phase", ""))
		_finish()


func _state_received(state: Dictionary) -> void:
	if _done:
		return
	if state.phase == "disconnected":
		_expect(_host and _replay_checked and _saw_enemy and _saw_host_rule, "host receives departure after testing replay, skill and host-only relic rule")
		_finish.call_deferred()
		return
	if state.players.size() != 2:
		return
	_expect(state.run_mode == "campaign" and state.stage_count == 24, "host chooses campaign for both peers")
	_expect(state.refresh_cost == 6 and state.catalog_ui.relics[SHOP_RELIC].price == 2
		and not state.catalog_ui.relics[SHOP_RELIC].has("rules"), "both peers get only authoritative catalog display metadata")
	var opponent: Dictionary = state.players[1 - _net.local_player]
	_expect(opponent.board.is_empty() and opponent.consumables.is_empty() and opponent.offers.is_empty(), "opponent board, consumables and stock stay private")
	if state.stage == 2:
		for effect: Dictionary in state.wave.get("effects", []):
			if effect.get("relic") == SHOP_RELIC:
				_saw_host_rule = true
				_expect(effect.source == 1 and effect.target == 0 and effect.amount == 3,
					"host-only wave rule targets partner and syncs its actual reward")
	if state.stage == 2 and state.stage_moves == 1 and not state.board_events.is_empty():
		_saw_enemy = true
		_expect(state.base_steps == 3 and state.bonus_steps == 1 and not state.shared_locked.is_empty(), "skill uses accepted base move and exposes the shared lock mask")
		for event: Dictionary in state.board_events:
			if event.get("source", 0) == -1 and event.target != _net.local_player:
				_expect(event.coord == Vector2i(-1, -1) and not event.has("coords"), "private enemy event hides the opponent-only cells")
	if not state.locked and not _drive_queued:
		_drive_queued = true
		_drive.call_deferred()


func _drive() -> void:
	_drive_queued = false
	if _done:
		return
	var state := _net.snapshot()
	if state.locked or state.players.size() != 2 or state.revision == _last_command_revision:
		return
	var side := _net.local_player
	var own: Dictionary = state.players[side]
	match state.phase:
		"route":
			if own.route_index == -1:
				_last_command_revision = state.revision
				if _host and state.stage == 1:
					_game.game_configuration.expedition_settings.refresh_cost = 99
				_expect(_net.submit(side, "route", {"index": side}), "independent route submitted")
		"shop":
			if own.ready:
				return
			_last_command_revision = state.revision
			if _host:
				_expect(_net.submit(side, "ready"), "host finishes shop")
			else:
				_drive_client_shop(own)
		"playing":
			if state.stage == 1 and _host:
				_last_command_revision = state.revision
				_expect(_host_swap(), "host clears first stage")
			elif state.stage == 2:
				_drive_round_two(state)


func _drive_round_two(state: Dictionary) -> void:
	var side := _net.local_player
	var own: Dictionary = state.players[side]
	if state.bonus_steps == 0 and not _host and not _used:
		_used = true
		_expect(not _net.submit(0, "use_item", _item_command), "client cannot use item on behalf of opponent")
		_expect(_net.submit(1, "use_item", _item_command), "client uses own bell")
		_net._receive_command.rpc_id(1, _net._request_id, state.phase_id, state.move_id, "use_item", _item_command)
	elif state.bonus_steps == 1 and not _host and not _replay_sent:
		_replay_sent = true
		_expect(own.consumables[0].is_empty() and state.stage_moves == 0 and state.base_steps == 4, "bell consumed with no skill clock or base deduction")
		_expect(_net.submit(1, "use_item", _item_command), "client transmits replay with fresh request serial")
	elif state.bonus_steps == 1 and _host and not _replay_checked:
		_replay_checked = true
		await create_timer(0.20).timeout
		_expect(_game.bonus_steps == 1 and _game.stage_moves == 0 and _game.players[1].consumables[0].is_empty(), "authority discarded duplicate request and consumed token")
		_expect(_host_swap(1), "host submits a move matching on the client's board after item")
	elif _saw_enemy and not _host:
		_expect(_used and _replay_sent and _tested_shop and _saw_host_rule,
			"client observed custom shop, item, hostile skill and host-only wave rule replication")
		_net.leave()
		await create_timer(0.20).timeout
		_finish()


func _drive_client_shop(own: Dictionary) -> void:
	var offers: Array = own.offers
	if not _relic_buy_sent:
		_relic_buy_sent = true
		var index := offers.find_custom(func(offer: Dictionary) -> bool: return offer.kind == "relic")
		if index < 0:
			_expect(false, "host sent a restricted relic offer")
			return
		var offer: Dictionary = offers[index]
		_expect(offer.id == SHOP_RELIC and offer.rarity == "rare" and offer.price == 2, "host filters rarity stock and quotes inspector price")
		_expect(_net.submit(1, "buy", {"index": index,"destination":4,"serial":own.get("trade_serial",0)}), "client buys restricted relic into last slot")
	elif SHOP_RELIC in own.inventory and not _refresh_sent:
		_expect(own.relics[4]==SHOP_RELIC,"host retained destination")
		_refresh_sent = true
		_refresh_gold = own.gold
		_first_stock = offers[0].stock_token
		_expect(own.refresh_price == 5, "client receives first-use discount from server")
		_expect(_net.submit(1, "refresh", {"expected_price": 6}), "client transmits stale refresh quote")
		_expect(_net.submit(1, "refresh"), "client requests fresh discounted refresh")
	elif _refresh_sent and offers[0].stock_token != _first_stock and not _buy_sent:
		_buy_sent = true
		_tested_shop = true
		_expect(own.gold == _refresh_gold - 5 and own.refresh_price == 5, "stale quote is ignored and exactly one discounted refresh is paid")
		var index := offers.find_custom(func(offer: Dictionary) -> bool: return offer.kind == "item")
		_expect(index >= 0 and _net.submit(1, "buy", {"index": index,"destination":2,"serial":own.trade_serial}), "client buys offered bell into third slot")
	elif not own.consumables[2].is_empty():
		var request={"serial":own.trade_serial,"slot":2,"to":0,"target":0,"token":own.consumables[2].token}
		_expect(not _net.submit(0,"move_item",request),"guest cannot move host items")
		_expect(_net.submit(1,"move_item",request),"guest rearranges item")
		_expect(_net.submit(1,"move_item",request),"send stale move with a fresh envelope")
	elif not own.consumables[0].is_empty():
		_item_command = {"slot": 0, "token": own.consumables[0].token}
		_expect(_net.submit(1, "ready"), "client finishes shop with held bell")


func _host_swap(side: int = -1) -> bool:
	var wanted := side if side >= 0 else (0 if _game.players[0].damage < _game.players[0].max_hp else 1)
	var choices: Array = _game.boards[wanted].legal_swaps(true)
	return not choices.is_empty() and _net.submit(0, "swap", {"from": choices[0][0], "to": choices[0][1]})


func _finish() -> void:
	if _done:
		return
	_done = true
	print("CAMPAIGN LAN %s %s" % ["HOST" if _host else "CLIENT", "FAILED" if _failed else "PASS"])
	quit(1 if _failed else 0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
