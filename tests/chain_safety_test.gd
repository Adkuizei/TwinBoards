extends SceneTree

const Board = preload("res://scripts/core/board_model.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const OVERFLOW_FACTOR := 1.0e308
const POSITION := Vector2i(1, 0)
const TARGET := Vector2i(1, 1)

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_check_authored_chain()
	_check_repeatable_relay()
	_check_effect_scheduler_budget()
	_check_numeric_projection()
	_check_board_damage()
	print("CHAIN SAFETY: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))


func _check_authored_chain() -> void:
	var config := Data.defaults(Data.DEFAULT_CONFIG, "campaign")
	var a := Board.new(10, 179, 1)
	var b := Board.new(10, 1127, 2)
	var a_relics := ["twin_stamp", "mountain_rain_rope", "paired_oars", "pegboard_of_two", "windtower_handshake"]
	var b_relics := ["blast_stamp", "harmony_weights", "counterbeat_ratchet", "ash_bellows", "thunder_net"]
	a.configure(a_relics, -1, config, _imprints("fire_twin", 4, config))
	b.configure(b_relics, -1, config, _imprints("water_bomb", 4, config))
	a.generate(true)
	b.generate(true)
	var players := [{"monster": 0, "relics": a_relics}, {"monster": 3, "relics": b_relics}]
	var result := Resolver.new().resolve([a, b], POSITION, TARGET, players, config)
	_check(result.valid and result.damage == [143, 27858] and result.waves.size() == 22,
		"Authored twin and blast loadouts retain a deterministic 22-wave high-damage cascade")
	_check(not result.capped and not result.safety_limited and not result.numeric_saturated,
		"A normal explosive build completes without triggering any safety fallback")
	_check(_consistent_damage(result) and _stable([a, b]), "The normal long chain preserves score and board invariants")
	print("AUTHORED CHAIN: %d waves, damage %s, cross effects %d" % [
		result.waves.size(), result.damage, _cross_effects(result)])


func _check_repeatable_relay() -> void:
	var config := Data.defaults(Data.DEFAULT_CONFIG, "campaign")
	config.relic_catalog.repeat_for_lab_test = {"rules": [
		{"on": "tile", "op": "force", "target": "ally", "select": "origin"},
	]}
	var players := _players(["repeat_for_lab_test"], ["repeat_for_lab_test"])
	var boards := [_pattern(101), _pattern(828)]
	var result := Resolver.new().resolve_board_changes(boards, players, config, [[Vector2i(3, 3)], []])
	_check(result.capped and result.waves.size() == config.wave_cap and result.reshuffled,
		"An endlessly repeatable cross-board force stops at the production wave cap")
	_check(not result.safety_limited and not result.numeric_saturated and _cross_effects(result) >= config.wave_cap,
		"A repeatable relay is identified by its wave cap, independent of effect fanout and magnitude")
	_check(_consistent_damage(result) and _stable(boards),
		"Pending removals cannot award phantom damage and cap recovery yields a legal next swap")
	print("REPEATING RELAY: %d waves, damage %s, cross effects %d" % [
		result.waves.size(), result.damage, _cross_effects(result)])
	var legal: Array = boards[0].legal_swaps(true)
	if legal.is_empty():
		legal = boards[1].legal_swaps(true)
	if not legal.is_empty():
		var next := Resolver.new().resolve(boards, legal[0][0], legal[0][1], _players(), config)
		_check(next.valid and not next.capped and _stable(boards), "The recovered boards can play a normal next move")
	else:
		_check(false, "A recovered board has a legal swap")


func _check_effect_scheduler_budget() -> void:
	var config := Data.defaults(Data.DEFAULT_CONFIG, "campaign")
	config.wave_cap = 8
	config.max_effects_per_wave = 11
	config.relic_catalog.fanout_for_lab_test = {"rules": [
		{"on": "tile", "op": "force", "target": "ally", "select": "any", "count": 64},
	]}
	var boards := [_pattern(69, 20), _pattern(197, 20)]
	var cells := []
	for y in 20:
		for x in 20:
			cells.append(Vector2i(x, y))
	var result := Resolver.new().resolve_board_changes(boards, _players(["fanout_for_lab_test"]), config, [cells, []])
	_check(result.safety_limited and result.waves[0].effects.size() == 11 and result.waves[0].removed[0].size() == 400,
		"Full-size fanout keeps scoring source tiles while bounding scheduled effects")
	_check(_consistent_damage(result) and _stable(boards), "Fanout recovery leaves consistent score and playable boards")
	print("FANOUT: %d source tiles, %d queued effects at budget %d" % [
		result.waves[0].removed[0].size(), result.waves[0].effects.size(), config.max_effects_per_wave])


func _check_numeric_projection() -> void:
	var result := _numeric_resolve([1.0e10])
	_check(not result.numeric_saturated and result.damage[0] == 300000000000,
		"A large but representable score remains untouched")
	result = _numeric_resolve([OVERFLOW_FACTOR])
	_check(result.numeric_saturated and not result.capped and not result.safety_limited
		and result.damage[0] == Resolver.MAX_EXACT_DAMAGE, "Unrepresentable score saturates without altering chain completion")
	_check(_consistent_damage(result) and result.damage_by_element[0][3] * 2 == result.damage_by_element[0][4],
		"Overflow preserves the one-to-two relative contributions of two elements")
	var above_float := _numeric_resolve([OVERFLOW_FACTOR, OVERFLOW_FACTOR])
	_check(above_float.numeric_saturated and above_float.damage == result.damage
		and _consistent_damage(above_float) and is_finite(float(above_float.waves.back().multiplier[0])),
		"Even an infinite intermediate multiplier produces a finite public score and display")
	var zero := _numeric_resolve([OVERFLOW_FACTOR, OVERFLOW_FACTOR, 0.0])
	_check(not zero.numeric_saturated and zero.damage[0] == 0,
		"An explicit zero multiplier correctly cancels an overflowed intermediate")
	print("NUMERIC: damage %s, element split %s" % [result.damage, result.damage_by_element[0]])


func _numeric_resolve(multipliers: Array) -> Dictionary:
	var config := Data.defaults(Data.DEFAULT_CONFIG, "campaign")
	config.counter_multiplier = 1.0
	var rules: Array = []
	for multiplier in multipliers:
		rules.append({"on": "settle", "op": "multiply", "amount": multiplier})
	config.relic_catalog.multiplier_for_lab_test = {"rules": rules}
	var a := _pattern(1)
	a.at(Vector2i(0, 9)).value = 10
	a.at(Vector2i(1, 9)).value = 20
	return Resolver.new().resolve_board_changes([a, _pattern(2)], _players(["multiplier_for_lab_test"]),
		config, [[Vector2i(0, 9), Vector2i(1, 9)], []])


func _check_board_damage() -> void:
	var board := _pattern(491)
	var tile := board.at(Vector2i.ZERO)
	tile.value = Board.MAX_TILE_DAMAGE - 2
	Board.add_damage(tile, 10)
	_check(tile.value == Board.MAX_TILE_DAMAGE, "Buff on a large tile saturates without signed wraparound")
	Board.add_damage(tile, -15)
	_check(tile.value == Board.MAX_TILE_DAMAGE - 15, "A later reduction retains exact signed arithmetic")
	Board.add_damage(tile, -Board.MAX_TILE_DAMAGE)
	_check(tile.value == 0, "Reduction cannot make the tile negative")
	var config := Data.defaults(Data.DEFAULT_CONFIG, "campaign")
	config.element_values = [Board.MAX_TILE_DAMAGE - 1]
	board.configure([], -1, config, [{"element": 0, "damage_delta": 50}])
	_check(board.distribution(0).base_damage == Board.MAX_TILE_DAMAGE, "Permanent pool growth also prevents signed wraparound")


func _pattern(seed_value: int, size: int = 10) -> Board:
	var board := Board.new(size, seed_value)
	for y in size:
		for x in size:
			board.tiles.append(board.make_tile((x + 2 * y) % Board.ELEMENT_COUNT))
	return board


func _players(a: Array = [], b: Array = []) -> Array:
	return [{"monster": 0, "relics": a}, {"monster": 3, "relics": b}]


func _imprints(id: String, count: int, config: Dictionary) -> Array:
	var result := []
	for index in count:
		result.append(Data.pool_upgrade(id, config))
	return result


func _cross_effects(transaction: Dictionary) -> int:
	var count := 0
	for wave: Dictionary in transaction.waves:
		for effect: Dictionary in wave.effects:
			count += int(effect.source >= 0 and effect.source != effect.target)
	return count


func _consistent_damage(transaction: Dictionary) -> bool:
	for wave: Dictionary in transaction.waves:
		for side in 2:
			var subtotal: int = wave.untyped[side]
			for amount: int in wave.damage_by_element[side]:
				if amount < 0:
					return false
				subtotal += amount
			if wave.damage[side] != subtotal or wave.untyped[side] < 0:
				return false
	return true


func _stable(boards: Array) -> bool:
	return Board.has_shared_move(boards) and boards.all(func(board: Board) -> bool: return board.matches().cells.is_empty())


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)
