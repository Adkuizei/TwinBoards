extends RefCounted

const Catalog = preload("res://scripts/core/campaign_data.gd")
const Board = preload("res://scripts/core/board_model.gd")
const NO_COORD := Vector2i(-1, -1)


static func apply(boards: Array, side: int, id: String, payload: Dictionary, config: Dictionary) -> Dictionary:
	var item := Catalog.item(id, config)
	if item.is_empty():
		return _reject("消耗品不存在。")
	var board = boards[side]
	var ally = boards[1 - side]
	var result := {"ok": true, "forced": [{}, {}], "effects": [], "extra_steps": 0}
	var coord: Variant = payload.get("cell", payload.get("coord", payload.get("from", NO_COORD)))
	if item.target != "none" and (not coord is Vector2i or not board.contains(coord)):
		return _reject("请选择棋盘上的目标格。")
	match id:
		"chaos_dice":
			result.effects = _shuffle(boards, side, [side], id)
			if result.effects.is_empty():
				return _reject("自己的棋盘暂时无法打乱。")
		"twin_dice":
			result.effects = _shuffle(boards, side, [0, 1], id)
			if result.effects.is_empty():
				return _reject("两张棋盘暂时无法打乱。")
		"dye":
			var element: Variant = payload.get("element")
			if not element is int or element < 0 or element >= 5:
				return _reject("请选择染料元素。")
			if board.is_blocked(coord) or board.at(coord).element == element:
				return _reject("请选择可染成不同元素的方块。")
			board.at(coord).element = element
			result.effects.append(_effect(side, side, coord, "dye", id, element))
		"hammer":
			var touch := _effect(side, side, coord, "obstacle_hit", id)
			var strength := int(item.obstacle_damage)
			if item.break_all_layers:
				for obstacle: String in Board.OBSTACLES:
					strength = maxi(strength, int(board.overlay_at(coord).get(obstacle, {}).get("health", 0)))
			var obstacle_hit: Dictionary = board.hit_obstacle(coord, strength)
			if obstacle_hit.is_empty():
				touch.kind = "force"
				result.forced[side][coord] = [touch]
			else:
				touch.merge(obstacle_hit, true)
			result.effects.append(touch)
		"compass":
			var to: Variant = payload.get("to", NO_COORD)
			if not to is Vector2i or to == coord or not board.contains(to):
				return _reject("请选择两个不同的格子。")
			if board.is_locked(coord) or board.is_locked(to):
				return _reject("罗盘无法移动被锁定的方块。")
			board.swap(coord, to)
			var event := _effect(side, side, to, "compass", id)
			event.origin = coord
			result.effects.append(event)
		"seed":
			var tile: Dictionary = board.at(coord)
			if board.is_blocked(coord) or not str(tile.special).is_empty():
				return _reject("元素种子只能用于可以触及的普通方块。")
			var property: String = item.property
			board.set_enhancement(tile, property)
			var event := _effect(side, side, coord, "stamp", id)
			event.special = property
			result.effects.append(event)
		"prism":
			if board.is_blocked(coord) or ally.is_blocked(coord):
				return _reject("棱镜无法作用于被障碍占据的格子。")
			var element: int = board.at(coord).element
			ally.at(coord).element = element
			result.effects.append(_effect(side, 1 - side, coord, "dye", id, element))
		"bell":
			result.extra_steps = int(item.extra_steps)
			result.effects.append(_effect(side, side, NO_COORD, "extra_step", id))
	return result


static func _shuffle(boards: Array, side: int, targets: Array, id: String) -> Array:
	var original := {}
	var effects := []
	for target: int in targets:
		var board: Board = boards[target]
		original[target] = {"tiles": board.tiles.duplicate(), "rng_state": board.rng.state}
		if board.shuffle_tiles(false, true):
			effects.append(_effect(side, target, NO_COORD, "shuffle", id))
	if boards.any(func(board: Board) -> bool: return not board.matches().cells.is_empty()) or Board.has_shared_move(boards):
		return effects
	for target: int in targets:
		var board: Board = boards[target]
		board.tiles.assign(original[target].tiles)
		board.rng.state = original[target].rng_state
	return []


static func _effect(side: int, target: int, coord: Vector2i, kind: String, item: String, element: int = -1) -> Dictionary:
	return {"source": side, "target": target, "coord": coord, "origin": coord, "kind": kind,
		"item": item, "relic": "", "special": "", "element": element}


static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}

