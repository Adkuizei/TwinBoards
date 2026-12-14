extends SceneTree

const Board = preload("res://scripts/core/board_model.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const Data = preload("res://scripts/core/game_data.gd")
const NO_COUNTER := {"counter_multiplier": 1.0, "special_chances": {}}

var checks := 0
var failures := 0


func _init() -> void:
	_generation()
	_line_shapes()
	_swap_rules()
	_cross_chain()
	_properties_and_cap()
	_relic_scoring()
	print("RULES: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _fresh(seed_value: int, relics: Array = []) -> RefCounted:
	var board := Board.new(10, seed_value)
	board.configure(relics, 10, NO_COUNTER)
	board.generate()
	return board


func _players(first: Array = [], second: Array = []) -> Array:
	return [{"relics": first, "monster": 0, "charge": false},
		{"relics": second, "monster": 1, "charge": false}]


func _pattern(side: int, seed_value: int = 2) -> RefCounted:
	var board := Board.new(10, seed_value)
	board.configure([], 10, NO_COUNTER)
	for y in range(board.size):
		for x in range(board.size):
			board.tiles.append({"element": (x + 2 * y + side) % 5, "value": 10, "special": ""})
	return board


func _set_line(board: RefCounted, element: int, count: int, a: Vector2i, b: Vector2i) -> void:
	for x in range(a.x - 1, a.x - 1 + count):
		if x != a.x:
			board.at(Vector2i(x, a.y)).element = element
	board.at(a).element = (element + 1) % 5
	board.at(b).element = element


func _generation() -> void:
	var a := _fresh(104)
	var b := _fresh(105)
	_expect(a.tiles.size() == 100 and b.tiles.size() == 100, "Two 10x10 boards")
	_expect(a.snapshot() != b.snapshot(), "Distinct streams produce distinct boards")
	_expect(a.snapshot() == _fresh(104).snapshot(), "Seed reproduces board")
	_expect(a.matches().cells.is_empty() and b.matches().cells.is_empty(), "Initial boards are stable")
	var loaded := _fresh(104, ["wood_root"])
	_expect(loaded.weights == [1.0, 2.5, 1.0, 1.0, 1.0], "Wood relic modifies pool")
	var wood_count := 0
	var gold_count := 0
	var baseline_wood := 0
	for seed_value in range(20):
		for tile in _fresh(seed_value, ["wood_root", "gold_seed"]).tiles:
			wood_count += int(tile.element == Data.Element.WOOD)
			gold_count += int(tile.special == "gold")
		for tile in _fresh(seed_value).tiles:
			baseline_wood += int(tile.element == Data.Element.WOOD)
	_expect(wood_count > baseline_wood * 1.4, "Wood relic measurably changes generated tile mix")
	_expect(gold_count > 300 and gold_count < 500, "Golden relic generates a changed property mix")
	var skew := Board.new(6, 123)
	skew.configure([], 10, {"element_weights": [100000.0, 0.0, 0.0, 0.0, 0.0]})
	skew.generate(true)
	_expect(skew.tiles.size() == 36 and skew.matches().cells.is_empty() and Board.has_shared_move([skew]),
		"Skewed configured size can still generate a playable stable layout")
	var dead := _pattern(0)
	_expect(not Board.has_shared_move([dead]), "Stable Latin pattern has no swaps")
	dead.reshuffle(true)
	_expect(dead.matches().cells.is_empty() and Board.has_shared_move([dead]), "Dead board recovers stable legal moves")


func _line_shapes() -> void:
	var board := _pattern(0)
	for coord in [Vector2i(3, 5), Vector2i(4, 5), Vector2i(5, 5), Vector2i(4, 4), Vector2i(4, 6)]:
		board.at(coord).element = Data.Element.FIRE
	board.at(Vector2i(4, 7)).element = Data.Element.EARTH
	var found: Dictionary = board.matches()
	_expect(found.groups.size() == 1 and found.cells.size() == 5, "Cross has 5 unique coordinates")
	if not found.groups.is_empty():
		_expect(found.groups[0].shape == "cross" and found.groups[0].runs == [3, 3], "Cross preserves both constituent lines")
	var five := _pattern(0)
	for x in range(2, 7):
		five.at(Vector2i(x, 5)).element = Data.Element.FIRE
	_expect(five.matches().groups.any(func(group: Dictionary) -> bool: return 5 in group.runs), "Five-in-a-row detected")
	var t_shape := _pattern(0)
	for coord in [Vector2i(3, 5), Vector2i(5, 5), Vector2i(4, 3), Vector2i(4, 4), Vector2i(4, 6)]:
		t_shape.at(coord).element = Data.Element.FIRE
	t_shape.at(Vector2i(4, 2)).element = Data.Element.EARTH
	t_shape.at(Vector2i(4, 5)).element = Data.Element.METAL
	var result := Resolver.new().resolve([t_shape, _pattern(1)], Vector2i(4, 5), Vector2i(4, 6), _players(), NO_COUNTER)
	_expect(result.valid and result.waves[0].removed[0].size() == 5 and result.waves[0].base[0] == 50.0,
		"T-shaped shared coordinates score only once")


func _swap_rules() -> void:
	var a := _pattern(0)
	var b := _pattern(1)
	var from := Vector2i(4, 5)
	var to := Vector2i(4, 6)
	var init := [a.snapshot(), b.snapshot(), a.rng.state, b.rng.state]
	var invalid := Resolver.new().resolve([a, b], from, to, _players(), NO_COUNTER)
	_expect(not invalid.valid, "Neither side creates a match")
	_expect([a.snapshot(), b.snapshot(), a.rng.state, b.rng.state] == init, "Both swaps undo with no RNG consumption")
	_set_line(a, Data.Element.FIRE, 4, from, to)
	var b_from: int = b.element_at(from)
	var b_to: int = b.element_at(to)
	var one := Resolver.new().resolve([a, b], from, to, _players(), NO_COUNTER)
	_expect(one.valid and one.points[0] >= 40 and one.points[1] == 0, "One side can score")
	_expect(b.element_at(from) == b_to and b.element_at(to) == b_from, "Other side keeps mirrored swap")
	var fixture := Resolver.cross_fixture()
	var run := Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, _players(), NO_COUNTER)
	_expect(run.valid and run.waves[0].matches[0][0].runs.max() >= 4, "Four-in-a-row detected")


func _cross_chain() -> void:
	var fixture := Resolver.cross_fixture()
	_expect(fixture.boards.all(func(board: RefCounted) -> bool: return board.matches().cells.is_empty()), "Demo starts with two stable boards")
	var run := Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, fixture.players, fixture.config)
	_expect(run.valid and run.waves.size() >= 3, "Fixture produces at least three waves")
	if run.valid:
		var relays: Array = []
		for wave in run.waves:
			for effect in wave.effects:
				if effect.source != effect.target:
					relays.append([wave.number, effect.source, effect.target, effect.relic, effect.coord])
		print("RELAY: ", relays, " points=", run.points, " waves=", run.waves.size())
		_expect(relays == [[1, 0, 1, "fire_water", Vector2i(3, 5)], [2, 1, 0, "water_echo", Vector2i(3, 5)]],
			"Fire to water to fire relays in exact order with single use relics")
		if run.waves.size() >= 3:
			_expect(run.waves[0].matches[1].is_empty() and run.waves[1].matches[1][0].element == Data.Element.WATER
				and run.waves[2].matches[0][0].element == Data.Element.FIRE, "Relayed dyes create natural matches")
		_expect(run.points[0] > 60 and run.points[1] > 0, "Both sides score independently across relay")
		_expect(fixture.boards.all(func(board: RefCounted) -> bool: return board.matches().cells.is_empty()), "Cascade ends stable")


func _properties_and_cap() -> void:
	var fixture := Resolver.cross_fixture()
	var a: RefCounted = fixture.boards[0]
	a.at(Vector2i(3, 5)).special = "twin"
	a.at(Vector2i(5, 5)).special = "bomb"
	a.at(Vector2i(6, 5)).special = "gold"
	var run := Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, _players(), NO_COUNTER)
	_expect(run.valid and run.waves.size() >= 2 and run.gold[0] >= 3, "Gold and special properties score")
	if run.valid and run.waves.size() >= 2:
		_expect(run.waves[1].forced[1].size() == 1 and run.waves[1].matches[1].is_empty(), "Twin forces removal without fake natural match")
		_expect(run.waves[1].forced[0].size() == 8 and run.waves[1].removed[0].size() >= 8, "Bomb queues eight neighbors")
	fixture = Resolver.cross_fixture()
	fixture.boards[0].at(Vector2i(3, 5)).special = "twin"
	fixture.boards[1].at(Vector2i(3, 5)).special = "twin"
	fixture.boards[0].at(Vector2i(3, 4)).special = "gold"
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, _players(), NO_COUNTER)
	_expect(run.valid and run.waves.size() >= 3 and run.gold[0] == 3, "Forced twins and forced gold retain their own properties")
	if run.valid and run.waves.size() >= 3:
		_expect(run.waves[1].forced[1].size() == 1 and run.waves[2].forced[0].size() == 1,
			"Forced special chain crosses both directions")
	fixture = Resolver.cross_fixture()
	fixture.boards[0].at(Vector2i(3, 5)).special = "mirror"
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, _players([], ["water_echo"]), NO_COUNTER)
	_expect(run.valid and run.waves.size() >= 3 and run.waves[0].effects[0].special == "mirror", "Mirror property can start the same cross chain")
	fixture = Resolver.cross_fixture()
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, fixture.players, {"wave_cap": 1})
	_expect(run.valid and run.capped and run.reshuffled and run.waves.size() == 1
		and run.points[1] == 0 and Board.has_shared_move(fixture.boards), "Capped waves recover stable play without unprocessed score")
	_expect(fixture.boards.all(func(board: RefCounted) -> bool: return board.matches().cells.is_empty()),
		"Cap recovery stabilizes both boards")
	fixture = Resolver.cross_fixture()
	fixture.boards[0].at(Vector2i(5, 5)).special = "bomb"
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, fixture.players, {"max_effects_per_wave": 1})
	_expect(run.valid and run.safety_limited and run.waves[0].effects.size() == 1, "Effect budget is enforced")


func _relic_scoring() -> void:
	var a := _pattern(0)
	var b := _pattern(1)
	var from := Vector2i(4, 5)
	var to := Vector2i(4, 6)
	_set_line(a, Data.Element.METAL, 3, from, to)
	_set_line(b, Data.Element.WOOD, 3, from, to)
	var ids := ["metal_stamp", "triad", "twin_sun", "twin_star"]
	var run := Resolver.new().resolve([a, b], from, to, _players(ids), NO_COUNTER)
	_expect(run.valid and run.waves[0].base[0] == 65.0, "Metal value and twin-star overlap adjust base")
	if run.valid:
		_expect(is_equal_approx(run.waves[0].multiplier[0], 1.625) and run.waves[0].scores[0] == 106,
			"Triad add and sun multiply apply with integer rounding")

	var fixture := Resolver.cross_fixture()
	var players: Array = fixture.players
	players[0].relics.assign(["fire_water", "four_signs", "chain_echo", "twin_stamp", "blast_stamp"])
	players[1].relics.append("adversity_moon")
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, players, NO_COUNTER)
	_expect(run.valid and is_equal_approx(run.waves[0].multiplier[0], 1.7), "Four signs adds multiplier")
	if run.valid and run.waves.size() >= 3:
		_expect(run.waves[0].boards[0][53].special == "bomb", "Ordered stamps annotate same post-drop tile")
		_expect(is_equal_approx(run.waves[2].multiplier[0], 2.45), "Second own clear adds base cascade and echo")
		_expect(run.waves[0].effects.any(func(effect: Dictionary) -> bool: return effect.kind == "charge")
			and run.waves[1].effects.any(func(effect: Dictionary) -> bool: return effect.kind == "release")
			and run.waves[1].base[1] >= 55.0 and not players[1].charge, "Moon charges then spends on the next scoring wave")

	fixture = Resolver.cross_fixture()
	players = _players([], ["adversity_moon"])
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, players, NO_COUNTER)
	_expect(run.valid and players[1].charge, "Unused moon charge persists between slides")
	fixture = Resolver.cross_fixture()
	run = Resolver.new().resolve([fixture.boards[1], fixture.boards[0]], fixture.a, fixture.b, players, NO_COUNTER)
	_expect(run.valid and run.waves[0].base[1] == 65.0 and not players[1].charge, "Later slide spends saved moon charge")

	fixture = Resolver.cross_fixture()
	run = Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, _players(["twin_stamp", "element_aid"]), {"wave_cap": 1})
	_expect(run.valid and run.waves[0].boards[0][53].special == "twin", "Twin stamp assigns property post-drop")
	if run.valid:
		_expect(run.waves[0].boards[1][53].element == Data.Element.METAL, "Element aid uses ally target counter")
