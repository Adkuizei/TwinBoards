extends RefCounted

const Data = preload("res://scripts/core/game_data.gd")
const RelicEffects = preload("res://scripts/core/relic_effects.gd")
const DIRECTIONS := [Vector2i.RIGHT, Vector2i.DOWN]
const NEIGHBORS := [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]
const ELEMENT_COUNT := 5
const OBSTACLES := ["freeze", "rock", "vine"]
const CELL_OVERLAYS := ["freeze", "rock", "vine", "fog"]
const MAX_TILE_DAMAGE := 9223372036854775807

var size: int
var tiles: Array[Dictionary] = []
var weights: Array[float] = []
var values: Array[int] = []
var special_chances: Dictionary = {}
var enhancement_weights: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var _id_namespace := 0
var _tile_serial := 0
var _enhancement_config: Dictionary = {}
var _specials: Dictionary = {}
var _cell_overlays: Dictionary = {}
var _tile_overlays: Dictionary = {}


func _init(board_size: int = 10, seed_value: int = 0, tile_namespace: int = 0) -> void:
	size = maxi(3, board_size)
	rng.seed = seed_value
	_id_namespace = (tile_namespace if tile_namespace > 0 else seed_value) & 0x7fffffff
	configure([])


func configure(relic_ids: Array, base_value: int = -1, config: Dictionary = {}, permanent_pool_mods: Array = []) -> void:
	var default_weights: Array = Data.DEFAULTS.element_weights
	var configured_weights: Array = config.get("element_weights", default_weights)
	var configured_values: Array = config.get("element_values", Data.DEFAULTS.element_values)
	var configured_enhancements: Dictionary = config.get("special_weights", Data.DEFAULTS.get("special_weights", {}))
	var normal_weight := _weight(config.get("normal_weight", Data.DEFAULTS.normal_weight), 1.0)
	var fallback_damage := base_value if base_value >= 0 else int(config.get("base_value", Data.DEFAULTS.base_value))
	special_chances = config.get("special_chances", Data.DEFAULTS.get("special_chances", {})).duplicate()
	_enhancement_config = config.duplicate()
	_specials = Data.specials(config)
	weights.clear()
	values.clear()
	enhancement_weights.clear()
	for element in range(ELEMENT_COUNT):
		var weight := float(configured_weights[element]) if element < configured_weights.size() else float(default_weights[element])
		weights.append(_weight(weight, 0.001))
		var value: Variant = configured_values[element] if element < configured_values.size() else fallback_damage
		values.append(_damage_after_change(0, value))
		var configured: Dictionary = configured_enhancements.get(element, configured_enhancements.get(str(element), {}))
		var property_weights := {"": _weight(configured.get("", normal_weight), 1.0)}
		for property in _specials:
			property_weights[property] = _weight(configured.get(property, 0.0), 0.0)
		if configured.is_empty():
			_apply_legacy_chances(property_weights, special_chances)
		enhancement_weights.append(property_weights)
	var pool_mods := permanent_pool_mods.duplicate()
	for relic_id in relic_ids:
		var relic: Dictionary = Data.relic(str(relic_id), config)
		pool_mods.append_array(relic.get("pool_mods", []))
	for mod: Dictionary in pool_mods:
		add_pool_modifier(mod)
	for relic_id in relic_ids:
		var relic: Dictionary = Data.relic(str(relic_id), config)
		if relic.get("trigger") != "pool":
			continue
		match relic.effect:
			"weight":
				var element := int(relic.condition.element)
				weights[element] = _weight(weights[element] * float(relic.amount), 0.001)
			"special":
				var eligible := int(relic.condition.get("element", -1))
				for element in range(ELEMENT_COUNT):
					if (eligible < 0 or eligible == element) and _specials.has(relic.property):
						var property_weights := enhancement_weights[element]
						property_weights[relic.property] = _weight(float(property_weights[relic.property]) + float(relic.amount), 0.0)
	_apply_relic_pool_rules(relic_ids, config)


func _apply_relic_pool_rules(relic_ids: Array, config: Dictionary) -> void:
	var players := [{"relics": relic_ids}]
	if not RelicEffects.active(players, config):
		return
	for element in range(ELEMENT_COUNT):
		var use := {}
		for action in RelicEffects.actions("pool", 0, players, {"element": element}, use, config, false):
			if action.target != 0 or int(action.get("element", element)) != element:
				continue
			var amount := float(action.get("amount", 0.0))
			match action.op:
				"element_weight":
					weights[element] = _weight(weights[element] * amount, 0.001)
				"element_damage":
					values[element] = _damage_after_change(values[element], action.get("amount", 0))
				"enhancement_weight":
					var property: String = action.get("property", "")
					if _specials.has(property):
						enhancement_weights[element][property] = _weight(float(enhancement_weights[element][property]) + amount, 0.0)


func add_pool_modifier(mod: Dictionary) -> void:
	var element := int(mod.get("element", -1))
	if element < 0 or element >= ELEMENT_COUNT:
		return
	var property := str(mod.get("property", ""))
	if _specials.has(property):
		var property_weights := enhancement_weights[element]
		property_weights[property] = _weight(float(property_weights[property]) + float(mod.get("amount", 0.0)), 0.0)
	weights[element] = _weight(weights[element] + float(mod.get("element_weight_delta", 0.0)), 0.001)
	values[element] = _damage_after_change(values[element], mod.get("damage_delta", 0))


static func _weight(amount: Variant, minimum: float) -> float:
	var weight := float(amount)
	return clampf(weight, minimum, 1000000.0) if is_finite(weight) else minimum


func _apply_legacy_chances(property_weights: Dictionary, chances: Dictionary) -> void:
	var total := 0.0
	for property in _specials:
		var amount := _weight(chances.get(property, 0.0), 0.0)
		property_weights[property] = minf(amount, 1.0 - total)
		total += float(property_weights[property])
	var scale := float(property_weights[""]) / maxf(0.001, 1.0 - total)
	for property in _specials:
		property_weights[property] *= scale


func distribution(element: int) -> Dictionary:
	if element < 0 or element >= ELEMENT_COUNT:
		return {}
	var property_weights := enhancement_weights[element]
	var property_total := _total_weight(property_weights.values())
	var probabilities := {}
	for property in property_weights:
		probabilities[property] = float(property_weights[property]) / property_total
	return {
		"element": element, "weight": weights[element], "chance": weights[element] / _total_weight(weights),
		"base_damage": values[element], "weights": property_weights.duplicate(), "probabilities": probabilities,
	}


func pool_snapshot() -> Dictionary:
	var elements: Array[Dictionary] = []
	for element in range(ELEMENT_COUNT):
		elements.append(distribution(element))
	return {"elements": elements}


static func _total_weight(entries: Array) -> float:
	var total := 0.0
	for entry in entries:
		total += float(entry)
	return total


func contains(coord: Vector2i) -> bool:
	return coord.x >= 0 and coord.y >= 0 and coord.x < size and coord.y < size


func index_of(coord: Vector2i) -> int:
	return coord.y * size + coord.x


func at(coord: Vector2i) -> Dictionary:
	return tiles[index_of(coord)]


func element_at(coord: Vector2i) -> int:
	if not contains(coord) or (not _cell_overlays.is_empty() and is_blocked(coord)):
		return -1
	return int(at(coord).get("element", -1))


func snapshot() -> Array:
	var result := tiles.duplicate(true)
	if not _cell_overlays.is_empty() or not _tile_overlays.is_empty():
		for index in range(result.size()):
			var coord := Vector2i(index % size, floori(float(index) / size))
			var overlays := overlay_at(coord)
			if not overlays.is_empty():
				result[index].overlays = overlays.duplicate(true)
	return result


func overlay_at(coord: Vector2i) -> Dictionary:
	if not contains(coord):
		return {}
	var result: Dictionary = _cell_overlays.get(coord, {}).duplicate()
	result.merge(_tile_overlays.get(int(at(coord).get("id", -1)), {}))
	return result


func has_overlay(coord: Vector2i, id: String) -> bool:
	var storage := _cell_overlays if id in CELL_OVERLAYS else _tile_overlays
	if storage.is_empty() or not contains(coord):
		return false
	var overlays: Dictionary = storage.get(_overlay_key(coord, id), {})
	return overlays.has(id)


func set_overlay(coord: Vector2i, id: String, amount: int = 1, duration: int = 0, params: Dictionary = {}) -> bool:
	if not contains(coord) or id not in CELL_OVERLAYS + ["curse", "seal"]:
		return false
	if is_blocked(coord) or (id in OBSTACLES and is_locked(coord)):
		return false
	var key: Variant = _overlay_key(coord, id)
	if key is int and key == -1:
		return false
	var storage := _cell_overlays if id in CELL_OVERLAYS else _tile_overlays
	var overlays: Dictionary = storage.get(key, {})
	var entry := params.duplicate(true)
	entry.health = maxi(1, amount)
	entry.duration = maxi(0, duration)
	overlays[id] = entry
	storage[key] = overlays
	return true


func remove_overlay(coord: Vector2i, id: String) -> bool:
	if not has_overlay(coord, id):
		return false
	var storage := _cell_overlays if id in CELL_OVERLAYS else _tile_overlays
	var key: Variant = _overlay_key(coord, id)
	storage[key].erase(id)
	if storage[key].is_empty():
		storage.erase(key)
	return true


func _overlay_key(coord: Vector2i, id: String) -> Variant:
	if id in CELL_OVERLAYS:
		return coord
	return int(at(coord).get("id", -1))


func damage_overlay(coord: Vector2i, amount: int = 1) -> bool:
	return not hit_obstacle(coord, amount).is_empty()


func hit_obstacle(coord: Vector2i, amount: int = 1) -> Dictionary:
	if amount <= 0 or not _cell_overlays.has(coord):
		return {}
	var overlays: Dictionary = _cell_overlays[coord]
	for id: String in OBSTACLES:
		if overlays.has(id):
			var entry: Dictionary = overlays[id]
			var inflicted := mini(amount, int(entry.health))
			entry.health -= inflicted
			var hit := {"coord": coord, "obstacle": id, "amount": inflicted, "remaining": int(entry.health)}
			if entry.health == 0:
				remove_overlay(coord, id)
			return hit
	return {}


func tick_overlays() -> Array[Dictionary]:
	var expired: Array[Dictionary] = []
	if _cell_overlays.is_empty() and _tile_overlays.is_empty():
		return expired
	for y in range(size):
		for x in range(size):
			var coord := Vector2i(x, y)
			for id: String in overlay_at(coord):
				var storage := _cell_overlays if id in CELL_OVERLAYS else _tile_overlays
				var entry: Dictionary = storage[_overlay_key(coord, id)][id]
				if entry.duration > 0:
					entry.duration -= 1
					if entry.duration == 0:
						remove_overlay(coord, id)
						expired.append({"coord": coord, "id": id})
	return expired


func is_blocked(coord: Vector2i) -> bool:
	if _cell_overlays.is_empty():
		return false
	var layers: Dictionary = _cell_overlays.get(coord, {})
	return layers.has("rock") or layers.has("vine")


func is_locked(coord: Vector2i) -> bool:
	if _cell_overlays.is_empty():
		return false
	var layers: Dictionary = _cell_overlays.get(coord, {})
	return layers.has("freeze") or layers.has("rock") or layers.has("vine")


func has_obstacles() -> bool:
	for coord in _cell_overlays:
		if is_locked(coord):
			return true
	return false


func has_tile_overlays() -> bool:
	return not _tile_overlays.is_empty()


func generate(force_move: bool = false) -> void:
	_cell_overlays.clear()
	_tile_overlays.clear()
	tiles.clear()
	for tile_index in range(size * size):
		tiles.append({})
	if force_move:
		var matching := _sample_element([])
		var gap := _sample_element([matching])
		for coord in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(1, 1)]:
			tiles[index_of(coord)] = _new_tile(matching)
		tiles[1] = _new_tile(gap)
	for y in range(size):
		for x in range(size):
			var coord := Vector2i(x, y)
			if not at(coord).is_empty():
				continue
			var excluded: Array[int] = []
			for element in range(ELEMENT_COUNT):
				if _line_at(coord, element):
					excluded.append(element)
			tiles[index_of(coord)] = _new_tile(_sample_element(excluded))


func _sample_element(excluded: Array) -> int:
	var total := 0.0
	for element in range(ELEMENT_COUNT):
		if element not in excluded:
			total += weights[element]
	var pick := rng.randf() * total
	var fallback := 0
	for element in range(ELEMENT_COUNT):
		if element in excluded:
			continue
		fallback = element
		pick -= weights[element]
		if pick < 0.0:
			return element
	return fallback


func _new_tile(element: int) -> Dictionary:
	var property_weights := enhancement_weights[element]
	var pick := rng.randf() * _total_weight(property_weights.values())
	for property in _specials:
		pick -= float(property_weights[property])
		if pick < 0.0:
			return make_tile(element, property)
	return make_tile(element)


func make_tile(element: int, property: String = "", overrides: Dictionary = {}) -> Dictionary:
	_tile_serial += 1
	var damage := values[element]
	var tile := {
		"id": (_id_namespace << 32) | _tile_serial,
		"element": element, "value": damage,
	}
	set_enhancement(tile, property, overrides)
	return tile


func set_enhancement(tile: Dictionary, property: String, overrides: Dictionary = {}) -> void:
	var definition: Dictionary = _specials.get(property, {})
	var params: Dictionary = definition.get("params", {}).duplicate(true)
	if property == "mirror" and _enhancement_config.has("mirror_element"):
		params.element = int(_enhancement_config.mirror_element)
	if property == "gold" and int(_enhancement_config.get("gold_tile_reward", -1)) >= 0:
		params.gold = int(_enhancement_config.gold_tile_reward)
	var configured_params: Dictionary = _enhancement_config.get("enhancement_params", {})
	params.merge(configured_params.get(property, {}), true)
	params.merge(overrides, true)
	tile.special = property if not definition.is_empty() else ""
	tile.params = params if not definition.is_empty() else {}


static func add_damage(tile: Dictionary, amount: Variant) -> void:
	tile.value = _damage_after_change(int(tile.value), amount)


static func _damage_after_change(value: int, amount: Variant) -> int:
	if amount is int:
		return value + clampi(amount, -value, MAX_TILE_DAMAGE - value)
	var change := float(amount)
	if is_nan(change):
		return value
	if change >= float(MAX_TILE_DAMAGE - value):
		return MAX_TILE_DAMAGE
	if change <= -float(value):
		return 0
	return value + int(change)


func valid_pair(a: Vector2i, b: Vector2i) -> bool:
	return contains(a) and contains(b) and (a - b).abs().x + (a - b).abs().y == 1


func can_swap(a: Vector2i, b: Vector2i) -> bool:
	return valid_pair(a, b) and not is_locked(a) and not is_locked(b)


func swap(a: Vector2i, b: Vector2i) -> void:
	var first := index_of(a)
	var second := index_of(b)
	var tile := tiles[first]
	tiles[first] = tiles[second]
	tiles[second] = tile


func _line_at(coord: Vector2i, element: int) -> bool:
	for direction: Vector2i in DIRECTIONS:
		var left := element_at(coord - direction) == element
		var right := element_at(coord + direction) == element
		if left and (right or element_at(coord - direction * 2) == element):
			return true
		if right and element_at(coord + direction * 2) == element:
			return true
	return false


func _creates_match(a: Vector2i, b: Vector2i) -> bool:
	if element_at(a) == element_at(b):
		return false
	swap(a, b)
	var creates := _line_at(a, element_at(a)) or _line_at(b, element_at(b))
	swap(a, b)
	return creates


func legal_swaps(first_only: bool = false) -> Array:
	var pairs: Array = []
	for y in range(size):
		for x in range(size):
			var a := Vector2i(x, y)
			if is_locked(a):
				continue
			for direction: Vector2i in DIRECTIONS:
				var b := a + direction
				if contains(b) and not is_locked(b) and _creates_match(a, b):
					pairs.append([a, b])
					if first_only:
						return pairs
	return pairs


static func has_shared_move(boards: Array) -> bool:
	var has_locked_cells := false
	for board in boards:
		if board.has_obstacles():
			has_locked_cells = true
			break
	for board in boards:
		for pair in board.legal_swaps(not has_locked_cells):
			if not has_locked_cells or shared_swap_allowed(boards, pair[0], pair[1]):
				return true
	return false


static func shared_swap_allowed(boards: Array, a: Vector2i, b: Vector2i) -> bool:
	for board in boards:
		if not board.can_swap(a, b):
			return false
	return true


static func shared_locked(boards: Array) -> Array[Vector2i]:
	var coordinates := {}
	for board in boards:
		for coord in board._cell_overlays:
			if board.is_locked(coord):
				coordinates[coord] = true
	var locked: Array[Vector2i] = []
	locked.assign(coordinates.keys())
	locked.sort_custom(_row_order)
	return locked


func matches() -> Dictionary:
	var groups: Array[Dictionary] = []
	var all_cells := {}
	for y in range(size):
		for x in range(size):
			var start := Vector2i(x, y)
			var element := element_at(start)
			if element < 0:
				continue
			for direction: Vector2i in DIRECTIONS:
				if element_at(start - direction) == element:
					continue
				var cells := {}
				var cursor := start
				while element_at(cursor) == element:
					cells[cursor] = true
					cursor += direction
				if cells.size() >= 3:
					_merge_run(groups, cells, element, direction)
					all_cells.merge(cells)
	for group in groups:
		var cells: Array = group.cells.keys()
		cells.sort_custom(_row_order)
		group.cells = cells
		group.origin = cells[0]
		group.count = cells.size()
		group.shape = "cross" if group.axes == 3 else "line"
		group.erase("axes")
	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _row_order(a.origin, b.origin))
	return {"groups": groups, "cells": all_cells}


func _merge_run(groups: Array[Dictionary], cells: Dictionary, element: int, direction: Vector2i) -> void:
	var lengths := [cells.size()]
	var axes := 1 if direction == Vector2i.RIGHT else 2
	for index in range(groups.size() - 1, -1, -1):
		var group := groups[index]
		if not _intersects(cells, group.cells):
			continue
		cells.merge(group.cells)
		lengths.append_array(group.runs)
		axes |= int(group.axes)
		groups.remove_at(index)
	groups.append({"element": element, "cells": cells, "runs": lengths, "axes": axes})


static func _intersects(a: Dictionary, b: Dictionary) -> bool:
	for key in a:
		if b.has(key):
			return true
	return false


static func _row_order(a: Vector2i, b: Vector2i) -> bool:
	if a.y == b.y:
		return a.x < b.x
	return a.y < b.y


func drop(removed: Dictionary) -> Array:
	var moves: Array = []
	if not _tile_overlays.is_empty():
		for coord in removed:
			_tile_overlays.erase(int(at(coord).get("id", -1)))
	if has_obstacles():
		for x in range(size):
			var bottom := size - 1
			for y in range(size - 1, -1, -1):
				if is_locked(Vector2i(x, y)):
					_drop_segment(x, y + 1, bottom, removed, moves)
					bottom = y - 1
			_drop_segment(x, 0, bottom, removed, moves)
		return moves
	for x in range(size):
		_drop_segment(x, 0, size - 1, removed, moves)
	return moves


func _drop_segment(x: int, top: int, floor_y: int, removed: Dictionary, moves: Array) -> void:
	var bottom := floor_y
	for y in range(floor_y, top - 1, -1):
		var coord := Vector2i(x, y)
		if removed.has(coord):
			continue
		if y != bottom:
			var dest := Vector2i(x, bottom)
			tiles[index_of(dest)] = at(coord)
			moves.append({"from": coord, "to": dest})
		bottom -= 1
	var spawn_y := -1
	while bottom >= top:
		var dest := Vector2i(x, bottom)
		tiles[index_of(dest)] = _new_tile(_sample_element([]))
		var move := {"from": Vector2i(x, spawn_y), "to": dest}
		if top > 0:
			move.entry_y = top
		moves.append(move)
		bottom -= 1
		spawn_y -= 1


func reshuffle(force_move: bool = false) -> void:
	if _shuffle_until_stable(force_move, false):
		return
	if has_obstacles():
		for coord in _cell_overlays.keys():
			for id: String in OBSTACLES:
				remove_overlay(coord, id)
		if _shuffle_until_stable(force_move, false):
			return
	generate(force_move)


func shuffle_tiles(force_move: bool = false, allow_matches: bool = false) -> bool:
	return _shuffle_until_stable(force_move, true, allow_matches)


func _shuffle_until_stable(force_move: bool, rollback: bool, allow_matches: bool = false) -> bool:
	var indexes: Array[int] = []
	for y in range(size):
		for x in range(size):
			var coord := Vector2i(x, y)
			if not is_locked(coord):
				indexes.append(index_of(coord))
	var original := tiles.duplicate()
	var random_state := rng.state
	for attempt in range(24):
		_shuffle_indexes(indexes)
		if ((not rollback or tiles != original) and (allow_matches or matches().cells.is_empty())
				and (not force_move or not legal_swaps(true).is_empty())):
			return true
	if rollback:
		tiles.assign(original)
		rng.state = random_state
	return false


func shuffle_region(center: Vector2i, radius: int, max_tiles: int = 0) -> Array[Vector2i]:
	var coordinates: Array[Vector2i] = []
	for y in range(maxi(0, center.y - radius), mini(size, center.y + radius + 1)):
		for x in range(maxi(0, center.x - radius), mini(size, center.x + radius + 1)):
			var coord := Vector2i(x, y)
			if not is_locked(coord):
				coordinates.append(coord)
	if max_tiles > 0 and max_tiles < coordinates.size():
		coordinates.resize(max_tiles)
	var indexes: Array[int] = []
	for coord in coordinates:
		indexes.append(index_of(coord))
	if indexes.size() < 2:
		return []
	var before: Array[Dictionary] = []
	for index in indexes:
		before.append(tiles[index])
	_shuffle_indexes(indexes)
	var changed := false
	for offset in range(indexes.size()):
		if tiles[indexes[offset]] != before[offset]:
			changed = true
			break
	if not changed:
		swap(coordinates[0], coordinates[1])
	return coordinates


func _shuffle_indexes(indexes: Array[int]) -> void:
	for index in range(indexes.size() - 1, 0, -1):
		var first := indexes[index]
		var other := indexes[rng.randi_range(0, index)]
		var tile := tiles[first]
		tiles[first] = tiles[other]
		tiles[other] = tile
