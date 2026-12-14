extends RefCounted

const Board = preload("res://scripts/core/board_model.gd")
const Campaign = preload("res://scripts/core/campaign_data.gd")


static func enemy_turn(boards: Array, players: Array, skills: Array, turn: int, config: Dictionary = {}) -> Dictionary:
	var effects: Array[Dictionary] = []
	if turn <= 0:
		return {"effects": effects, "forced": [{}, {}]}
	for side in range(boards.size()):
		var board: Board = boards[side]
		for expired in board.tick_overlays():
			effects.append(_event(side, expired.coord, expired.id, "expired", turn))
		if side >= players.size() or int(players[side].get("damage", 0)) >= int(players[side].get("max_hp", 0)):
			continue
		_spread_vines(board, side, turn, effects, config)
		if side >= skills.size():
			continue
		var descriptor: Variant = skills[side]
		var selected: Array = descriptor if descriptor is Array else [descriptor]
		for skill in selected:
			var rule: Dictionary = skill if skill is Dictionary else Campaign.skill(str(skill), config)
			var interval := int(rule.get("every", 0))
			if interval > 0 and turn % interval == 0:
				_apply_skill(board, side, rule, turn, effects)
	return {"effects": effects, "forced": [{}, {}]}


static func max_steps(default_steps: int, bosses: Array) -> int:
	var reduction := 0
	for boss in bosses:
		if boss is Dictionary and boss.get("id") == "compression":
			reduction = maxi(reduction, int(boss.get("steps", 0)))
	return maxi(1, default_steps - reduction)


static func _apply_skill(board: Board, side: int, rule: Dictionary, turn: int, effects: Array[Dictionary]) -> void:
	var id: String = rule.get("id", "")
	var count := clampi(int(rule.get("count", 0)), 0, board.size * board.size)
	if id == "vine":
		var existing := 0
		for coord in Board.shared_locked([board]):
			existing += int(board.has_overlay(coord, "vine"))
		count = mini(count, maxi(0, int(rule.get("spread_cap", 1)) - existing))
	var candidates: Array[Vector2i] = []
	for y in range(board.size):
		for x in range(board.size):
			var coord := Vector2i(x, y)
			if _can_target(board, coord, id, rule):
				candidates.append(coord)
	for pick in range(mini(count, candidates.size())):
		var index := board.rng.randi_range(0, candidates.size() - 1)
		var coord: Vector2i = candidates[index]
		candidates.remove_at(index)
		var event := _event(side, coord, id, "applied", turn)
		match id:
			"dye":
				var tile := board.at(coord)
				var element := int(rule.get("element", -1))
				if element < 0 or element >= Board.ELEMENT_COUNT:
					element = posmod(int(tile.element) + board.rng.randi_range(1, Board.ELEMENT_COUNT - 1), Board.ELEMENT_COUNT)
				event.previous_element = int(tile.element)
				event.element = element
				tile.element = element
			"confusion":
				var changed := board.shuffle_region(coord, clampi(int(rule.get("radius", 1)), 1, board.size - 1), int(rule.get("max_tiles", 0)))
				if changed.is_empty():
					continue
				event.coords = changed
			_:
				var params := {"entered_turn": turn}
				if id == "curse":
					params.amount = maxi(0, int(rule.get("amount", 0)))
				if id == "vine":
					params.spread_every = maxi(0, int(rule.get("spread_every", 0)))
					params.spread_cap = maxi(1, int(rule.get("spread_cap", 1)))
				if not board.set_overlay(coord, id, int(rule.get("health", 1)), int(rule.get("duration", 0)), params):
					continue
		effects.append(event)


static func _can_target(board: Board, coord: Vector2i, id: String, rule: Dictionary) -> bool:
	if board.is_blocked(coord) or board.has_overlay(coord, id):
		return false
	if id in ["freeze", "rock", "vine", "confusion"] and board.is_locked(coord):
		return false
	return id != "dye" or board.element_at(coord) != int(rule.get("element", -1))


static func _spread_vines(board: Board, side: int, turn: int, effects: Array[Dictionary], config: Dictionary) -> void:
	var vines: Array[Vector2i] = []
	for coord in Board.shared_locked([board]):
		if board.has_overlay(coord, "vine"):
			vines.append(coord)
	var count := vines.size()
	var default := Campaign.skill("vine", config)
	for source in vines:
		var previous: Dictionary = board.overlay_at(source).vine
		var interval := maxi(0, int(previous.get("spread_every", default.spread_every)))
		var cap := maxi(1, int(previous.get("spread_cap", default.spread_cap)))
		var age := turn - int(previous.get("entered_turn", 0))
		if count >= cap or interval == 0 or age <= 0 or age % interval != 0:
			continue
		var neighbors: Array[Vector2i] = []
		for offset: Vector2i in Board.NEIGHBORS:
			var coord := source + offset
			if board.contains(coord) and not board.is_locked(coord):
				neighbors.append(coord)
		if neighbors.is_empty():
			continue
		var dest := neighbors[board.rng.randi_range(0, neighbors.size() - 1)]
		if board.set_overlay(dest, "vine", int(default.health), int(default.duration),
				{"entered_turn": turn, "spread_every": interval, "spread_cap": cap}):
			var event := _event(side, dest, "vine", "spread", turn)
			event.origin = source
			effects.append(event)
			count += 1


static func _event(side: int, coord: Vector2i, skill: String, action: String, turn: int) -> Dictionary:
	return {
		"source": -1, "target": side, "coord": coord, "origin": coord, "kind": "enemy",
		"skill": skill, "action": action, "turn": turn, "relic": "", "special": "", "element": -1,
	}
