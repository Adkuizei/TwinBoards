extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Presets := [
	preload("res://data/lab/relay.tres"),
	preload("res://data/lab/late_relay.tres"),
	preload("res://data/lab/growth_echo.tres"),
	preload("res://data/lab/gold_obstacles.tres"),
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Game.new()
	game.swap_time = 0.0
	game.wave_time = 0.0
	root.add_child(game)
	var results := {}
	var failures := 0
	for preset in Presets:
		var setup: Dictionary = preset.to_runtime()
		if not game.start_lab(setup):
			push_error("Invalid lab case %s: %s" % [preset.resource_path, game.lab_validation_errors(setup)])
			failures += 1
			continue
		var accepted_items := _use_setup_items(game)
		var turns: Array[Dictionary] = []
		for action in 100:
			if game.phase != "playing":
				break
			var move := _pick(game)
			if move.is_empty() or not game.submit(move.side, "swap", {"from": move.from, "to": move.to}):
				break
			var current: Dictionary = game.snapshot().lab_metrics
			turns.append(current.last)
		var metrics: Dictionary = game.snapshot().lab_metrics
		var name: String = preset.resource_path.get_file().get_basename()
		var result := {
			"preset": preset.resource_path, "seed": setup.seed, "outcome": game.phase, "swaps": game.stage_moves,
			"damage": [game.players[0].damage, game.players[1].damage],
			"hp": [game.players[0].max_hp, game.players[1].max_hp],
			"items": accepted_items, "turns": turns, "metrics": metrics,
		}
		results[name] = result
		print("%s seed %d %s swaps=%d items=%s damage=%s metrics=%s" % [
			name, setup.seed, game.phase, game.stage_moves, accepted_items, result.damage, metrics])
		if game.phase not in ["won", "lost"] or game.stage_moves <= 0 or metrics.saturated_turns != 0:
			failures += 1
			push_error("Lab case did not finish with valid finite combat metrics: " + name)
	DirAccess.make_dir_recursive_absolute("res://.godot/balance")
	var file := FileAccess.open("res://.godot/balance/phase6-lab-cases.json", FileAccess.WRITE)
	if file == null:
		failures += 1
	else:
		file.store_string(JSON.stringify(results, "\t"))
		file.close()
	game.free()
	quit(int(failures > 0))


func _use_setup_items(game: Game) -> Array:
	var used := []
	var center := Vector2i(4, 4)
	for side in 2:
		var board = game.boards[side]
		var items: Array = game.players[side].consumables.duplicate()
		for slot in items.size():
			var item: Dictionary = items[slot]
			if item.is_empty():
				continue
			var payload := {"slot": slot, "token": item.token, "cell": center, "to": Vector2i(7, 7),
				"element": posmod(board.element_at(center) + 1, 5)}
			if item.id == "seed" and board.at(center).special != "":
				for index in board.tiles.size():
					if board.tiles[index].special.is_empty():
						payload.cell = Vector2i(posmod(index, board.size), floori(float(index) / board.size))
						break
			if game.submit(side, "use_item", payload):
				used.append(item.id)
	return used


func _pick(game: Game) -> Dictionary:
	var deficits := [game.players[0].max_hp - game.players[0].damage,
		game.players[1].max_hp - game.players[1].damage]
	var preferred := 0 if deficits[0] >= deficits[1] else 1
	for side in [preferred, 1 - preferred]:
		for pair: Array in game.boards[side].legal_swaps():
			if not game.boards[1 - side].is_locked(pair[0]) and not game.boards[1 - side].is_locked(pair[1]):
				return {"side": side, "from": pair[0], "to": pair[1]}
	return {}
