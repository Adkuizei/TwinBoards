class_name TwinLanSession
extends Node

signal state_changed(state: Dictionary)
signal request_rejected(player: int, reason: String)
signal status_changed(message: String)

const Game = preload("res://scripts/core/game_session.gd")
const SERVER_ID := MultiplayerPeer.TARGET_PEER_SERVER
const LINK_TIMEOUT_MIN_MS := 4000
const LINK_TIMEOUT_MAX_MS := 8000

var mode := "offline"
var local_player := -1
var status_text := ""

var _game: Game
var _peer: ENetMultiplayerPeer
var _partner_id := 0
var _observe_both := false
var _latest: Dictionary = {}
var _request_id := 0
var _last_remote_request := 0
var _pending_seed := 0
var _pending_run_mode := "quick"
var _connection_generation := 0


func setup(session: Node) -> void:
	if _game != null:
		return
	_game = session
	_game.state_changed.connect(_authority_state_changed)
	_game.request_rejected.connect(_authority_request_rejected)
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	multiplayer.connected_to_server.connect(_connected_to_server)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)


func host(port: int, observe_both: bool = false, seed_value: int = 0, run_mode: String = "quick") -> Error:
	if port < 1 or port > 65535:
		_set_status("端口必须在 1 至 65535 之间。")
		return ERR_INVALID_PARAMETER
	if mode != "offline" or _game == null:
		return ERR_ALREADY_IN_USE
	var issues := _game.configuration_errors()
	if not issues.is_empty():
		_set_status("游戏配置无效，请在检查器校验配置。")
		push_error("双生棋盘配置无效：%s" % "\n".join(issues))
		return ERR_INVALID_DATA
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_server(port, 1)
	if result != OK:
		_set_status("无法建立房间（%s）。" % error_string(result))
		return result
	_peer = peer
	_observe_both = observe_both
	_pending_seed = seed_value
	_pending_run_mode = "campaign" if run_mode == "campaign" else "quick"
	mode = "host"
	local_player = 0
	_partner_id = 0
	_last_remote_request = 0
	_connection_generation += 1
	multiplayer.multiplayer_peer = _peer
	_set_status("房间已创建 · UDP %d · 等待队友。" % port)
	_game.wait_for_partner(_pending_run_mode)
	return OK


func join(address: String, port: int) -> Error:
	address = address.strip_edges()
	if address.is_empty() or port < 1 or port > 65535:
		_set_status("请输入主机地址和有效端口。")
		return ERR_INVALID_PARAMETER
	if mode != "offline" or _game == null:
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_client(address, port)
	if result != OK:
		_set_status("无法连接主机（%s）。" % error_string(result))
		return result
	_peer = peer
	mode = "client"
	local_player = 1
	_partner_id = 0
	_request_id = 0
	_connection_generation += 1
	multiplayer.multiplayer_peer = _peer
	_set_status("正在连接 %s:%d…" % [address, port])
	_game.wait_for_partner()
	_publish(_game.snapshot(local_player, false))
	_connect_timeout(_connection_generation)
	return OK


func leave() -> void:
	if mode != "offline" and _partner_id > 0 and _peer != null:
		_notice_departure.rpc_id(_partner_id)
		_peer.host.flush()
	mode = "offline"
	local_player = -1
	_partner_id = 0
	_connection_generation += 1
	_close_peer()
	_set_status("")
	if _game != null:
		_game.reset()
		_publish(_game.snapshot())


func snapshot() -> Dictionary:
	return _game.snapshot() if mode == "offline" and _game != null else _latest.duplicate(true)


func set_observe_both(enabled: bool) -> bool:
	if mode != "host":
		return false
	_observe_both = enabled
	_broadcast()
	return true


func submit(player: int, action: String, payload: Dictionary = {}) -> bool:
	if mode == "offline":
		return _game.submit(player, action, payload) if _game != null else false
	if player != local_player or _partner_id <= 0:
		return false
	if mode == "host":
		return _game.submit(0, action, payload)
	if _latest.is_empty() or _latest.phase == "disconnected":
		return false
	if _is_board_action(action) and bool(_latest.locked):
		return false
	var request_payload := payload.duplicate(true)
	if action == "buy":
		var index: Variant = payload.get("index")
		if not index is int or index < 0 or _latest.players.size() != 2 or index >= _latest.players[1].offers.size():
			return false
		var offer: Dictionary = _latest.players[1].offers[index]
		request_payload.offer_id = payload.get("offer_id", offer.id)
		request_payload.stock_token = payload.get("stock_token", offer.stock_token)
		request_payload.expected_price = payload.get("expected_price", offer.price)
	elif action == "refresh" and _latest.players.size() == 2:
		request_payload.expected_price = payload.get("expected_price", _latest.players[1].refresh_price)
	_request_id += 1
	_receive_command.rpc_id(SERVER_ID, _request_id, int(_latest.phase_id), int(_latest.move_id), action, request_payload)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _receive_command(serial: int, phase_token: int, move_token: int, action: String, payload: Dictionary) -> void:
	if mode != "host" or multiplayer.get_remote_sender_id() != _partner_id or serial <= _last_remote_request:
		return
	_last_remote_request = serial
	if phase_token != _game.phase_id or (_is_board_action(action) and (move_token != _game.move_id or _game.locked)):
		return
	_game.submit(1, action, payload)


func _is_board_action(action: String) -> bool:
	return action in ["swap", "use_item"]


@rpc("authority", "call_remote", "reliable")
func _receive_state(state: Dictionary) -> void:
	if mode != "client" or _partner_id != SERVER_ID:
		return
	_publish(state)


@rpc("authority", "call_remote", "reliable")
func _receive_rejection(message: String) -> void:
	if mode == "client" and _partner_id == SERVER_ID:
		request_rejected.emit(1, message)


@rpc("any_peer", "call_remote", "reliable")
func _notice_departure() -> void:
	if _partner_id <= 0 or multiplayer.get_remote_sender_id() != _partner_id:
		return
	if mode == "host":
		_handle_lost_partner("队友已离开房间。本局已结束。")
	elif mode == "client":
		_handle_lost_host("主机已关闭房间。本局已结束。")


func _authority_state_changed(_state: Dictionary) -> void:
	if mode == "host":
		_broadcast()


func _authority_request_rejected(player: int, message: String) -> void:
	if mode != "host":
		return
	if player == local_player:
		request_rejected.emit(player, message)
	elif player == 1 and _partner_id > 0:
		_receive_rejection.rpc_id(_partner_id, message)


func _broadcast() -> void:
	if _partner_id > 0:
		_receive_state.rpc_id(_partner_id, _game.snapshot(1, _observe_both))
	_publish(_game.snapshot(0, _observe_both))


func _peer_connected(id: int) -> void:
	if mode != "host" or _partner_id != 0 or _game.phase != "waiting":
		return
	_partner_id = id
	_last_remote_request = 0
	_peer.refuse_new_connections = true
	_apply_link_timeout(id)
	_set_status("队友已加入 · 局域网房主")
	_game.start(_pending_seed, _pending_run_mode)


func _peer_disconnected(id: int) -> void:
	if mode == "host" and id == _partner_id:
		_handle_lost_partner("队友连接中断。本局已结束。")


func _connected_to_server() -> void:
	if mode == "client":
		_partner_id = SERVER_ID
		_apply_link_timeout(SERVER_ID)
		_set_status("已连接主机 · 局域网队友")


func _connection_failed() -> void:
	if mode == "client" and _latest.get("phase") != "disconnected":
		_handle_lost_host("无法连接主机。请检查地址、端口和网络。")


func _server_disconnected() -> void:
	if mode == "client" and _latest.get("phase") != "disconnected":
		_handle_lost_host("与主机的连接中断。本局已结束。")


func _handle_lost_partner(message: String) -> void:
	_partner_id = 0
	_game.mark_disconnected(message)
	_set_status(message)


func _handle_lost_host(message: String) -> void:
	_partner_id = 0
	var state := _latest.duplicate(true)
	state.phase = "disconnected"
	state.locked = false
	state.wave = {}
	state.recent = message
	_publish(state)
	_set_status(message)
	_close_if_generation.call_deferred(_connection_generation)


func _connect_timeout(generation: int) -> void:
	await get_tree().create_timer(10.0).timeout
	if generation == _connection_generation and mode == "client" and _latest.get("phase") == "waiting" and _partner_id <= 0:
		_handle_lost_host("连接超时。请检查主机地址、端口和网络。")


func _close_if_generation(generation: int) -> void:
	if generation == _connection_generation:
		_close_peer()


func _apply_link_timeout(id: int) -> void:
	var packet_peer := _peer.get_peer(id)
	if packet_peer != null:
		packet_peer.set_timeout(32, LINK_TIMEOUT_MIN_MS, LINK_TIMEOUT_MAX_MS)


func _close_peer() -> void:
	if _peer != null:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		_peer.close()
		_peer = null


func _publish(state: Dictionary) -> void:
	_latest = state
	state_changed.emit(state)


func _set_status(message: String) -> void:
	status_text = message
	status_changed.emit(message)

