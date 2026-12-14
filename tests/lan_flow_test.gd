extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Lan = preload("res://scripts/core/lan_session.gd")
const Board = preload("res://scripts/core/board_model.gd")

var _game: Game
var _lan: Lan
var _host := false
var _opening_enabled := false
var _checked_opening := false
var _drop_link := false
var _deliberate_drop := false
var _failures := 0
var _done := false
var _first_token := -1
var _checked_lock := false
var _verified_replay := false
var _sent_replay := false
var _saw_wave := false
var _saw_peer_view := false
var _bought := false
var _purchased_relic_id := ""
var _bought_upgrade := false
var _checked_upgrade := false
var _won := false
var _restart_sent := false
var _driving := false
var _last_command_revision := -1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args[0] not in ["host", "client"]:
		push_error("Use -- host|client PORT [ADDRESS] [drop] [opening]")
		quit(2)
		return
	_host = args[0] == "host"
	var port := int(args[1])
	var address := args[2] if args.size() >= 3 else "127.0.0.1"
	_drop_link = "drop" in args
	_opening_enabled = "opening" in args
	_game = Game.new()
	_game.name = "GameSession"
	_game.balance_overrides = {"targets": [150, 60, 100], "opening_relic_selection": _opening_enabled}
	if _opening_enabled:
		_game.balance_overrides.opening_relic_pool = ["metal_stamp", "triad", "four_signs"]
	_game.swap_time = 0.04
	_game.wave_time = 0.05
	root.add_child(_game)
	_lan = Lan.new()
	_lan.name = "LanSession"
	root.add_child(_lan)
	_lan.setup(_game)
	_lan.state_changed.connect(_observe)
	var result := _lan.host(port, false, 123400) if _host else _lan.join(address, port)
	if result != OK:
		_expect(false, "ENet initialization: %s" % error_string(result))
		_finish()
		return
	await create_timer(18.0).timeout
	if not _done:
		_expect(false, "timed out in phase %s" % _lan.snapshot().get("phase", "unknown"))
		_finish()


func _observe(state: Dictionary) -> void:
	if _done:
		return
	if state.phase == "disconnected":
		if _host:
			_expect(_won and _restart_sent and _verified_replay and _saw_wave and _checked_lock and _checked_upgrade, "host verified the full flow before disconnect")
			_expect(not _opening_enabled or _checked_opening, "host saw synchronized opening loadouts")
			_expect(not _lan.submit(0, "route", {"index": 0}), "disconnected host cannot continue a solo run")
			if _drop_link:
				_expect(state.recent.begins_with("队友连接中断"), "ENet times out a silently dropped link")
			_finish.call_deferred()
		else:
			if _deliberate_drop:
				return
			_expect(false, "unexpected disconnect before client left")
			_finish.call_deferred()
		return
	if state.players.size() != 2:
		return
	var side := _lan.local_player
	var own: Dictionary = state.players[side]
	var other: Dictionary = state.players[1 - side]
	_expect(state.viewer == side, "snapshot applies the local player identity")
	_expect(other.offers.is_empty() and other.inventory.is_empty() and other.pool.is_empty(), "opponent's shop data stays private")
	for player in [own, other]:
		var attributed: int = player.untyped_damage
		for damage in player.damage_by_element:
			attributed += int(damage)
		_expect(player.remaining_hp == maxi(0, player.max_hp - player.damage) and player.damage == attributed, "network HP derives from reconciled damage")
	if state.stage >= 2 and not own.pool_upgrades.is_empty() and not other.pool_upgrades.is_empty():
		_checked_upgrade = true
	if state.phase == "playing":
		_expect(own.board.size() == 100, "receive player's full board")
		if _opening_enabled and state.stage == 1 and not _checked_opening:
			_checked_opening = true
			_expect(not own.opening_choice.is_empty() and own.relics[0] == own.opening_choice and not other.opening_choice.is_empty()
				and other.relics[0] == other.opening_choice, "both opening selections are synchronized to the peer")
		if not state.observe_both:
			_expect(other.board.is_empty() and state.seed == 0, "default view withholds opponent board and seed")
		else:
			_expect(other.board.size() == 100, "observation mode shares the second board")
			_saw_peer_view = true
		if not state.wave.is_empty():
			_saw_wave = true
			_expect(state.wave.index >= 1 and state.wave.boards[side].size() == 100 and state.wave.damage_by_element[side].size() == 5, "receive real wave data and five-element damage split")
			if not state.observe_both:
				for key in ["before", "after_drop", "boards", "matches", "removed", "drops", "forced"]:
					_expect(state.wave[key][1 - side].is_empty(), "private wave field %s" % key)
		if _host and not _checked_lock and state.locked:
			_checked_lock = true
			_expect(state.active_player == 1 and state.steps == int(_game.config.steps) - 1, "remote player acquired shared lock and spent one step")
			_expect(not _lan.submit(0, "swap", state.swap), "simultaneous host move is rejected under lock")
	if not state.locked and not _driving:
		_driving = true
		_drive.call_deferred()


func _drive() -> void:
	_driving = false
	if _done:
		return
	var state: Dictionary = _lan.snapshot()
	if state.locked or state.players.size() != 2:
		return
	var side := _lan.local_player
	var own: Dictionary = state.players[side]
	match state.phase:
		"route":
			if _won and state.stage == 1:
				_restart_sent = true
				if not _host:
					_expect(_saw_wave and _saw_peer_view and _bought and _sent_replay and _checked_upgrade, "client processed wave, dual view, pool upgrade and replay test")
					_expect(own.inventory.is_empty() and own.pool_upgrades.is_empty() and own.damage == 0, "remote restart opened a fresh run")
					_expect(not _opening_enabled or (_checked_opening and state.opening_relic_selection and own.opening_choice.is_empty()
						and not own.opening_options.is_empty()), "restart opens fresh independent choices on client")
					if _drop_link:
						_deliberate_drop = true
						_lan._peer.get_peer(1).reset()
					else:
						_lan.leave()
					await create_timer(0.25).timeout
					_finish()
				return
			if state.opening_relic_selection and own.opening_choice.is_empty() and (not _host or own.route_index >= 0) and _claim_revision(state):
				var id: String = own.opening_options[0]
				_expect(not _lan.submit(1 - side, "opening_relic", {"id": id}), "a peer cannot select the partner's relic")
				_expect(_lan.submit(side, "opening_relic", {"id": id}), "opening relic submitted")
			elif own.route_index == -1 and _claim_revision(state):
				_expect(not _lan.submit(1 - side, "route", {"index": 0}), "a peer cannot select the partner's route")
				_expect(_lan.submit(side, "route", {"index": side}), "selection submitted")
		"playing":
			if _first_token == -1:
				_first_token = state.move_id
				if not _host:
					var pair := _first_legal(own.board)
					var command := _swap_payload(pair)
					_expect(_lan.submit(side, "swap", command), "client-initiated move sent")
			elif _host:
				if not _verified_replay and _checked_lock and not state.observe_both:
					_check_replays(state.move_id)
				elif _verified_replay and _claim_revision(state):
					var target_side := 0 if _game.players[0].damage < _game.players[0].max_hp else 1
					var pair: Array = _game.boards[target_side].legal_swaps(true)[0]
					_expect(_lan.submit(0, "swap", _swap_payload(pair)), "host follow-up swap")
			elif state.observe_both and not _sent_replay:
				_send_replays(state)
		"shop":
			if not _claim_revision(state):
				return
			if not _bought and not own.offers.is_empty():
				_bought = true
				_purchased_relic_id = own.offers[0].id
				_expect(_lan.submit(side, "buy", {"index": 0}), "peer sends independent shop purchase")
			elif not _bought_upgrade and _purchased_relic_id in own.inventory:
				var index: int = own.offers.size() - 1
				var offer: Dictionary = own.offers[index]
				_expect(offer.kind == "upgrade" and offer.preview.new_conditional > offer.preview.old_conditional, "host sends real pool upgrade quote")
				_bought_upgrade = true
				_expect(_lan.submit(side, "buy", {"index": index, "offer_id": offer.id}), "peer sends pool upgrade purchase")
			elif not own.ready and _purchased_relic_id in own.inventory and not own.pool_upgrades.is_empty():
				var bought: Dictionary = own.pool_upgrades[0]
				_expect(own.pool.elements[bought.element].weights[bought.property] >= bought.amount and bought.id not in own.inventory, "synchronized purchase affects pool and leaves backpack alone")
				_expect(_lan.submit(side, "ready"), "peer finishes own shopping")
		"won":
			_won = true
			if not _host and not _restart_sent:
				_restart_sent = true
				_expect(_lan.submit(side, "restart"), "client requests restart")
		"lost":
			_expect(false, "test run exhausted its shared steps")
			_finish()


func _check_replays(token: int) -> void:
	var expected_steps := int(_game.config.steps) - 1
	_expect(token == _first_token + 1 and _game.steps == expected_steps, "one effective shared swap")
	_expect(_lan.set_observe_both(true), "host enables observation mode")
	await create_timer(0.25).timeout
	_expect(_game.move_id == token and _game.steps == expected_steps, "duplicate serial and expired move token are discarded")
	_verified_replay = true
	_lan.set_observe_both(false)


func _send_replays(state: Dictionary) -> void:
	_sent_replay = true
	var command := _swap_payload(_first_legal(state.players[1].board))
	var serial := _lan._request_id
	_lan._receive_command.rpc_id(1, serial, state.phase_id, state.move_id, "swap", command)
	_lan._receive_command.rpc_id(1, serial + 1, state.phase_id, _first_token, "swap", command)
	_lan._request_id += 1


func _first_legal(tiles: Array) -> Array:
	var board := Board.new(10)
	board.tiles.assign(tiles)
	return board.legal_swaps(true)[0]


func _swap_payload(pair: Array) -> Dictionary:
	return {"from": pair[0], "to": pair[1]}


func _claim_revision(state: Dictionary) -> bool:
	if _last_command_revision == state.revision:
		return false
	_last_command_revision = state.revision
	return true


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _finish() -> void:
	if _done:
		return
	_done = true
	print("LAN %s %s" % ["HOST" if _host else "CLIENT", "PASS" if _failures == 0 else "FAILED (%d)" % _failures])
	quit(0 if _failures == 0 else 1)
