extends RefCounted

## Store committed transactions only. No RPC state, Resources or executable objects.
const Board = preload("res://scripts/core/board_model.gd")
const VERSION := 1
const SESSION := ["phase", "game_seed", "stage", "stage_moves", "base_steps", "bonus_steps",
	"players", "_stock_serial", "_inventory_serial", "_event_serial", "_next_bonus_steps",
	"_pending_routes", "_boss", "_previous_elements", "_recent", "_turn_delta", "_turn_damage_by_element"]
const GRID := ["size", "tiles", "_id_namespace", "_tile_serial", "_cell_overlays", "_tile_overlays",
	"weights", "values", "enhancement_weights", "special_chances"]
var path := "user://expedition.tb"
var available := false
var sequence := 0

func _collect(source, keys: Array) -> Dictionary:
	var row := {}
	for key in keys:
		row[key] = source.get(key)
	return row

func checkpoint(game, ui: Dictionary) -> bool:
	if game.locked or game.run_mode != "campaign" or not game._lab_spec.is_empty():
		return true
	if game.phase in ["won", "lost"]:
		return _commit({"ended": true})
	if game.phase not in ["route", "playing", "shop"]:
		return true
	var grids := []
	for board in game.boards:
		var row := _collect(board, GRID)
		row.seed = board.rng.seed
		row.state = board.rng.state
		grids.append(row)
	return _commit({"rules":game.game_configuration.resource_path,"session": _collect(game, SESSION), "ui": ui, "boards": grids,
		"route": game._route_random.state, "shop": [game._shop_random[0].state, game._shop_random[1].state]})

func _digest(bytes: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish()

func _commit(record: Dictionary) -> bool:
	sequence += 1
	record.version = VERSION
	record.sequence = sequence
	var payload := var_to_bytes(record)
	var bytes := _digest(payload)
	bytes.append_array(payload)
	# Both copies contain this exact transaction, including terminal markers.
	var ok := false
	for target in [path, path + ".bak"]:
		var tmp: String = target + ".tmp"
		var file := FileAccess.open(tmp, FileAccess.WRITE)
		if not file:
			continue
		file.store_buffer(bytes)
		file.flush()
		var complete := file.get_error() == OK and file.get_position() == bytes.size()
		file.close()
		if complete and DirAccess.rename_absolute(tmp, target) == OK:
			ok = true
	if ok:
		available = not record.has("ended")
	return ok

func _read(target: String) -> Dictionary:
	if not FileAccess.file_exists(target):
		return {}
	var f := FileAccess.open(target, FileAccess.READ)
	if not f or f.get_length() <= 32 or f.get_length() > 8388608:
		return {}
	var checksum := f.get_buffer(32)
	var payload := f.get_buffer(f.get_length() - 32)
	if checksum != _digest(payload):
		return {}
	var record = bytes_to_var(payload)
	if not record is Dictionary or record.get("version") != VERSION or not record.get("sequence") is int:
		return {}
	if record.has("ended"):
		return record
	if not record.has_all(["session", "boards", "route", "shop", "ui"]) or not record.session is Dictionary:
		return {}
	var s: Dictionary = record.session
	if not s.has_all(SESSION) or s.phase not in ["route","playing","shop"] or s.stage < 1 or s.stage > 24:
		return {}
	if s.players.size() != 2 or record.shop.size() != 2 or record.boards.size() != (0 if s.phase == "route" else 2):
		return {}
	for b in record.boards:
		if not b.has_all(GRID) or not b.has_all(["seed","state"]) or b.size != 10 or b.tiles.size() != b.size * b.size:
			return {}
	return record

func current() -> Dictionary:
	var record := _read(path)
	var backup := _read(path + ".bak")
	if backup.get("sequence", 0) > record.get("sequence", 0):
		record = backup
	sequence = record.get("sequence", 0)
	available = record.has("session")
	return record if available else {}

func restore(game) -> Dictionary:
	var record := current()
	if not available:
		return {}
	# Version 1 saves predate the rules tag. Never load a path supplied by a save file.
	if record.get("rules","") in ["","res://data/phase6/game_configuration.tres"]:
		game.game_configuration = preload("res://data/phase6/game_configuration.tres")
	elif record.rules == "res://data/rc2/lean.tres":
		game.game_configuration = preload("res://data/rc2/lean.tres")
	game.run_mode = "campaign"
	game._initialize(record.session.game_seed, false)
	for key in SESSION:
		game.set(key, record.session[key])
	game._route_random.state = record.route
	for i in 2:
		game._shop_random[i].state = record.shop[i]
	for row in record.boards:
		var board := Board.new(row.size, row.seed, row._id_namespace)
		game._configure_pool(board, game.players[game.boards.size()])
		for key in GRID:
			board.set(key, row[key])
		board.rng.state = row.state
		game.boards.append(board)
	if not game.boards.is_empty():
		game._shown_boards = game._capture_boards()
	game.phase_id += 1
	game.revision += 1
	return record.ui
