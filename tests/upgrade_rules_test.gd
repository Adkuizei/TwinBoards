extends SceneTree

const Board = preload("res://scripts/core/board_model.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const RELAY := Vector2i(3, 5)

var checks := 0
var failures := 0


func _init() -> void:
	_pool_probabilities()
	_relic_pool_access()
	_identity_and_mirror_relay()
	_element_damage()
	_strength_and_echo()
	_growth()
	_infection()
	print("UPGRADE RULES: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func _run(fixture: Dictionary) -> Dictionary:
	return Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, fixture.players, fixture.config)


func _bare_fixture() -> Dictionary:
	var fixture := Resolver.cross_fixture()
	fixture.players[0].relics.clear()
	fixture.players[1].relics.clear()
	fixture.config.counter_multiplier = 1.0
	return fixture


func _pool_probabilities() -> void:
	var fire: int = Data.Element.FIRE
	var left := Board.new(10, 54, 1)
	var right := Board.new(10, 54, 2)
	left.configure([], 10, {}, [Data.POOL_UPGRADES.fire_twin, Data.POOL_UPGRADES.wood_growth])
	_check(left.distribution(fire).weights.twin == 30.0 and right.distribution(fire).weights.twin == 0.0,
		"Permanent pool changes only the purchased player's element")
	_check(is_equal_approx(left.distribution(fire).probabilities.twin, 30.0 / 130.0)
		and left.distribution(Data.Element.METAL).probabilities[""] == 1.0
		and left.distribution(Data.Element.WOOD).weights.growth == 30.0,
		"Enhancements normalize independently within each element")
	_check(is_equal_approx(left.distribution(fire).chance, 0.2), "Enhancement weights leave element selection unchanged")
	left.generate()
	right.generate()
	_check(right.tiles.all(func(tile: Dictionary) -> bool: return tile.special.is_empty()),
		"Default untuned pool contains ordinary tiles only")
	_check(left.matches().cells.is_empty() and right.matches().cells.is_empty(), "Weighted generation prevents initial matches")
	var ids := {}
	for board in [left, right]:
		for tile in board.tiles:
			ids[tile.id] = true
	_check(ids.size() == 200, "Same-seed boards with distinct namespaces have 200 distinct tile IDs")
	_check(left.tiles.any(func(tile: Dictionary) -> bool: return tile.element == fire and tile.special == "twin"),
		"Fire pool improvement changes actual seeded generation")
	var pool_isolated := func(tile: Dictionary) -> bool:
		return (tile.special.is_empty() or (tile.element == fire and tile.special == "twin")
			or (tile.element == Data.Element.WOOD and tile.special == "growth"))
	_check(left.tiles.all(pool_isolated), "A property upgrade cannot leak into an unrelated element's pool")


func _identity_and_mirror_relay() -> void:
	var fixture := Resolver.enhancement_fixture()
	var board: RefCounted = fixture.boards[0]
	var dest: int = board.index_of(RELAY)
	var moving: int = board.at(fixture.b).id
	var sharp: Dictionary = board.at(RELAY + Vector2i.UP).duplicate(true)
	var run := _run(fixture)
	_check(run.valid and run.waves.size() == 3 and run.damage == [176, 45], "Two mirrors produce three damage waves")
	if not run.valid or run.waves.size() < 3:
		return
	_check(run.swap_boards[0][board.index_of(fixture.a)].id == moving, "The exchanged tile keeps its identity")
	var fallen: Dictionary = run.waves[0].after_drop[0][dest]
	var dyed: Dictionary = run.waves[1].boards[0][dest]
	_check(fallen == sharp and dyed.id == sharp.id and dyed.value == sharp.value
		and dyed.special == sharp.special and dyed.params == sharp.params and dyed.element == Data.Element.FIRE,
		"Drop and dye preserve the instance, base damage, and enhancement parameters")
	var first: Dictionary = run.waves[0].effects[0]
	var second: Dictionary = run.waves[1].effects[0]
	_check(first.kind == "dye" and first.source == 0 and first.target == 1 and first.coord == RELAY
		and second.kind == "dye" and second.source == 1 and second.target == 0 and second.coord == RELAY
		and second.target_tile_id == sharp.id and second.wave == 2,
		"Both cross-board dyes preserve source, target, coordinate and wave provenance")
	var same_sharp := func(event: Dictionary) -> bool:
		return event.kind == "sharp" and event.tile_id == sharp.id and event.amount == 8
	_check(run.waves[2].effects.any(same_sharp), "The dyed enhancement activates on its next removal")
	print("ENHANCEMENT RELAY: %d waves, damage %s" % [run.waves.size(), run.damage])
	fixture = Resolver.enhancement_fixture()
	board = fixture.boards[0]
	Board.add_damage(board.at(RELAY + Vector2i.UP), 7)
	run = _run(fixture)
	_check(run.valid and run.waves[1].boards[0][dest].value == 17 and run.damage[0] == 191,
		"Dye retains growth above the new element's pool value and applies it to later damage")


func _relic_pool_access() -> void:
	var relics := ["metal_stamp", "chain_echo", "wood_root", "water_echo"]
	var board := Board.new(10, 66)
	var recipes := {
		"sharp": Data.Element.METAL, "echo": Data.Element.EARTH,
		"infection": Data.Element.WOOD, "mirror": Data.Element.WATER,
	}
	var purchased := [{"element": Data.Element.METAL, "property": "sharp", "amount": 11.0}]
	board.configure(relics, 10, {}, purchased)
	for property in recipes:
		var expected := 31.0 if property == "sharp" else 20.0
		_check(board.distribution(recipes[property]).weights[property] == expected,
			"Equipped relic contributes the configured per-element weight for " + property)
	var generated := {}
	for index in range(8):
		board.generate()
		for tile in board.tiles:
			if recipes.has(tile.special) and tile.element == recipes[tile.special]:
				generated[tile.special] = true
	_check(generated.size() == recipes.size(), "All four relic-only enhancements occur in actual refill generation")
	board.configure([], 10, {}, purchased)
	_check(board.distribution(Data.Element.METAL).weights.sharp == 11.0
		and board.distribution(Data.Element.EARTH).weights.echo == 0.0,
		"Unequipping removes only temporary relic weights")


func _element_damage() -> void:
	var fixture := Resolver.enhancement_fixture()
	fixture.config.resistance_multiplier = 0.5
	fixture.config.element_resistances = {Data.Element.METAL: [Data.Element.FIRE]}
	var run := _run(fixture)
	_check(run.valid and run.damage == [176, 45], "Counter precedence avoids both multipliers for the same element")
	fixture = Resolver.enhancement_fixture()
	fixture.players[0].monster = Data.Element.EARTH
	fixture.config.resistance_multiplier = 0.5
	fixture.config.element_resistances = {Data.Element.EARTH: [Data.Element.FIRE]}
	run = _run(fixture)
	_check(run.valid and run.waves[0].base[0] == 20.0 and run.damage == [59, 45],
		"Explicit resistance applies to fire damage before the build multiplier")
	if run.valid:
		_check(run.damage_by_element[0] == [0, 0, 0, 59, 0] and run.damage_by_element[1] == [0, 0, 45, 0, 0],
			"Per-element results attribute damage after all multipliers and rounding")
	fixture = Resolver.enhancement_fixture()
	fixture.players[0].monster = Data.Element.EARTH
	fixture.config.resistance_multiplier = 0.5
	run = _run(fixture)
	_check(run.valid and run.waves[0].base[0] == 40.0, "Resistance configuration has no implicit mapping")


func _strength_and_echo() -> void:
	var fixture := _bare_fixture()
	var board: RefCounted = fixture.boards[0]
	board.set_enhancement(board.at(RELAY), "sharp")
	board.set_enhancement(board.at(RELAY + Vector2i(2, 0)), "echo")
	fixture.players[0].relics.append("chain_echo")
	var run := _run(fixture)
	_check(run.valid and run.waves[0].base[0] == 68.0, "Sharp adds 8 and augmented echo repeats only 10 base damage twice")
	if run.valid:
		var echo_events: Array = run.waves[0].effects.filter(func(event: Dictionary) -> bool: return event.kind == "echo")
		_check(echo_events.size() == 1 and echo_events[0].amount == 20 and run.waves[0].removed[0].size() == 4,
			"Echo never replays its own enhancement or creates another elimination")


func _growth() -> void:
	var fixture := _bare_fixture()
	var board: RefCounted = fixture.boards[0]
	board.set_enhancement(board.at(RELAY), "growth", {"target": "ally", "include_diagonal": false, "damage_bonus": 7})
	var run := _run(fixture)
	_check(run.valid and run.damage == [40, 0], "Growth improves other tiles without adding damage to this removal")
	if not run.valid:
		return
	var wave: Dictionary = run.waves[0]
	var matching_growth := func(event: Dictionary) -> bool:
		return event.source == 0 and event.target == 1 and event.kind == "growth" and event.amount == 7
	_check(wave.effects.size() == 4 and wave.effects.all(matching_growth), "Configured orthogonal growth affects four ally tiles")
	for event in wave.effects:
		var index: int = fixture.boards[1].index_of(event.coord)
		var before: Dictionary = wave.after_drop[1][index]
		var after: Dictionary = wave.boards[1][index]
		_check(before.id == after.id and after.value == before.value + 7 and after.special == before.special,
			"Growth changes only the intended post-drop tile's damage")


func _infection() -> void:
	var fixture := _bare_fixture()
	var board: RefCounted = fixture.boards[0]
	var ally: RefCounted = fixture.boards[1]
	for coord in [RELAY, RELAY + Vector2i(2, 0), RELAY + Vector2i(3, 0)]:
		board.set_enhancement(board.at(coord), "infection", {"target": "ally"})
	ally.set_enhancement(ally.at(RELAY + Vector2i.UP), "gold")
	var run := _run(fixture)
	_check(run.valid and run.waves[0].effects.size() == 2, "Infection stops after two successful spreads per slide")
	if not run.valid:
		return
	var wave: Dictionary = run.waves[0]
	var gold_index: int = ally.index_of(RELAY + Vector2i.UP)
	_check(wave.boards[1][gold_index].special == "gold", "Infection skips already enhanced targets")
	for event in wave.effects:
		var index: int = ally.index_of(event.coord)
		_check(event.kind == "infection" and event.source == 0 and event.target == 1
			and wave.boards[1][index].special == "infection",
			"Infection transfers itself with explicit ally and tile provenance")
