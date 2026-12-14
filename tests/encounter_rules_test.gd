extends SceneTree

const Board = preload("res://scripts/core/board_model.gd")
const Campaign = preload("res://scripts/core/campaign_data.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Encounter = preload("res://scripts/core/encounter_rules.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const RELAY := Vector2i(3, 5)

var checks := 0
var failures := 0


func _init() -> void:
	_shared_locks_and_ice()
	_rock_and_vine_layers()
	_enhancement_and_mutation_chains()
	_gravity_and_shuffling()
	_curse_and_seal()
	_enemy_skills()
	_bosses()
	print("ENCOUNTER RULES: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _fixture(with_relics: bool = false) -> Dictionary:
	var setup := Resolver.cross_fixture()
	setup.config.counter_multiplier = 1.0
	for player in setup.players:
		player.max_hp = 200
		player.damage = 0
		if not with_relics:
			player.relics.clear()
	return setup


func _swap(setup: Dictionary) -> Dictionary:
	return Resolver.new().resolve(setup.boards, setup.a, setup.b, setup.players, setup.config)


func _force(setup: Dictionary, coords: Array) -> Dictionary:
	return Resolver.new().resolve_board_changes(setup.boards, setup.players, setup.config, coords)


func _shared_locks_and_ice() -> void:
	var setup := _fixture()
	var ally: Board = setup.boards[1]
	ally.set_overlay(setup.b, "freeze", 1, 3)
	var before := ally.snapshot()
	var blocked := _swap(setup)
	_check(not blocked.valid and blocked.reason == "locked" and ally.snapshot() == before,
		"An ice lock on only the other board rejects the shared swap without mutation")
	_check(Board.shared_locked(setup.boards) == [setup.b], "Shared mask gives only blocked coordinates")

	setup = _fixture()
	var board: Board = setup.boards[0]
	board.set_overlay(RELAY, "freeze", 1, 3)
	var direct_id: int = board.at(RELAY).id
	var turn := _swap(setup)
	_check(turn.valid and RELAY in turn.waves[0].removed[0] and turn.waves[0].effects[0].obstacle == "freeze",
		"A naturally matched frozen tile breaks its ice and clears directly")
	var present := func(tile: Dictionary) -> bool: return tile.id == direct_id
	_check(not turn.waves[0].boards[0].any(present), "The directly cleared tile did not survive thaw")

	setup = _fixture()
	board = setup.boards[0]
	var above := RELAY + Vector2i.UP
	var tile_id: int = board.at(above).id
	board.set_overlay(above, "freeze", 1, 3)
	turn = _swap(setup)
	var survives := func(tile: Dictionary) -> bool: return tile.id == tile_id and not tile.has("overlays")
	_check(turn.valid and above not in turn.waves[0].removed[0] and turn.waves[0].boards[0].any(survives),
		"Neighboring elimination removes ice and preserves the freed tile")


func _rock_and_vine_layers() -> void:
	var setup := _fixture()
	var board: Board = setup.boards[0]
	var pos := Vector2i(1, 1)
	var original := board.at(pos).duplicate()
	board.set_overlay(pos, "rock", 2)
	_check(board.element_at(pos) == -1 and board.at(pos) == original, "A rock blocks matching and leaves tile data separate")
	var forced := [{pos: [{"source": 1}, {"source": 1}]}, {}]
	var hit := _force(setup, forced)
	_check(hit.valid and hit.damage == [0, 0] and hit.waves.size() == 1
		and board.overlay_at(pos).rock.health == 1 and hit.waves[0].effects.size() == 1,
		"Duplicate forces chip one layer of the same rock only once in a wave")
	_check(hit.waves[0].effects[0].source == 1 and hit.waves[0].effects[0].target == 0,
		"Rock chip keeps the cross-board source")
	var broken := _force(setup, forced)
	_check(broken.damage == [0, 0] and not board.is_blocked(pos) and board.at(pos) == original,
		"A final hit uncovers the rock-backed tile without scoring it")

	setup = _fixture()
	board = setup.boards[0]
	board.set_overlay(RELAY + Vector2i.UP, "vine", 1)
	var cleared := _swap(setup)
	_check(cleared.valid and cleared.waves[0].effects.any(func(effect: Dictionary) -> bool: return effect.get("obstacle") == "vine"),
		"Adjacent elimination clears a vine")


func _gravity_and_shuffling() -> void:
	var board := Board.new(6, 18, 1)
	board.generate()
	var anchor := Vector2i(1, 2)
	var below := Vector2i(1, 5)
	board.set_overlay(anchor, "rock", 2)
	var anchor_id: int = board.at(anchor).id
	var above_id: int = board.at(anchor + Vector2i.UP).id
	var fall_id: int = board.at(below + Vector2i.UP).id
	board.set_overlay(below + Vector2i.UP, "curse", 1, 2, {"amount": 3})
	var drops := board.drop({below: true})
	_check(board.at(anchor).id == anchor_id and board.at(anchor + Vector2i.UP).id == above_id,
		"Rock divides gravity into independent regions")
	_check(board.at(below).id == fall_id and board.has_overlay(below, "curse"),
		"Movable tile and its curse fall together below the obstacle")
	_check(drops.any(func(event: Dictionary) -> bool: return event.get("entry_y") == 3),
		"Isolated refill records its segment boundary")
	var ids := _ids(board)
	_check(board.shuffle_tiles() and _ids(board) == ids and board.at(anchor).id == anchor_id,
		"Player shuffle preserves every tile ID and fixed obstacle")
	for y in range(board.size):
		for x in range(board.size):
			board.set_overlay(Vector2i(x, y), "freeze", 1, 3)
	var stuck := board.snapshot()
	var rng_state := board.rng.state
	_check(not board.shuffle_tiles() and board.snapshot() == stuck and board.rng.state == rng_state,
		"Impossible item shuffle restores tiles and random stream")
	var ally := Board.new(6, 22, 2)
	ally.generate(true)
	var recovery := Resolver.new().resolve_board_changes([board, ally], [{"relics": []}, {"relics": []}])
	_check(recovery.reshuffled and Board.has_shared_move([board, ally]) and board.matches().cells.is_empty(),
		"Automatic safety releases an impossible lock layout and restores a shared legal move")


func _enhancement_and_mutation_chains() -> void:
	var setup := _fixture()
	var board: Board = setup.boards[0]
	var ally: Board = setup.boards[1]
	var bomb := RELAY + Vector2i(2, 0)
	var bomb_rock := bomb + Vector2i(1, -1)
	board.set_enhancement(board.at(RELAY), "twin")
	board.set_enhancement(board.at(bomb), "bomb")
	board.set_overlay(bomb_rock, "rock", 3)
	ally.set_overlay(RELAY, "rock", 2)
	var run := _swap(setup)
	_check(run.valid and run.waves.size() >= 2, "Real twin and bomb effects produce a follow-up wave")
	if run.valid and run.waves.size() >= 2:
		var is_twin := func(event: Dictionary) -> bool:
			return event.kind == "obstacle" and event.source == 0 and event.target == 1 and event.coord == RELAY and event.remaining == 1
		var is_bomb := func(event: Dictionary) -> bool:
			return event.kind == "obstacle" and event.target == 0 and event.coord == bomb_rock and event.remaining == 1
		_check(run.waves[1].effects.any(is_twin), "Twin hits the ally obstruction directly without scoring its underlying tile")
		_check(run.waves[1].effects.any(is_bomb), "Bomb hits the same rock once despite nearby forced clears")

	setup = _fixture()
	ally = setup.boards[1]
	ally.at(setup.a).element = Data.Element.WATER
	ally.at(RELAY).element = Data.Element.WATER
	run = _force(setup, [])
	_check(run.valid and run.waves[0].damage[1] == 30 and run.waves[0].matches[1][0].element == Data.Element.WATER,
		"Dye-created matches share the normal wave resolver without a prior swap")


func _ids(board: Board) -> Array[int]:
	var ids: Array[int] = []
	for tile in board.tiles:
		ids.append(int(tile.id))
	ids.sort()
	return ids


func _curse_and_seal() -> void:
	var setup := _fixture()
	var board: Board = setup.boards[0]
	board.set_enhancement(board.at(RELAY), "gold", {"gold": 9})
	board.set_overlay(RELAY, "curse", 1, 3, {"amount": 4})
	board.set_overlay(RELAY, "seal", 1, 3)
	var turn := _swap(setup)
	_check(turn.valid and turn.damage == [36, 0] and turn.gold == [0, 0],
		"Curse subtracts four damage while a seal suppresses gold gain")
	var old_tile: Dictionary = turn.waves[0].before[0][board.index_of(RELAY)]
	_check(old_tile.value == 10 and old_tile.special == "gold" and old_tile.params.gold == 9,
		"Curse and seal never overwrite the tile base value or enhancement")


func _enemy_skills() -> void:
	for id: String in Campaign.SKILLS:
		var setup := _fixture()
		var board: Board = setup.boards[0]
		var rule := Campaign.skill(id)
		rule.every = 2
		rule.count = 1
		setup.players[1].damage = setup.players[1].max_hp
		var all_ids := _ids(board)
		var before := board.snapshot()
		var first := Encounter.enemy_turn(setup.boards, setup.players, [rule, rule], 1)
		var second := Encounter.enemy_turn(setup.boards, setup.players, [rule, rule], 2)
		_check(first.effects.is_empty() and second.effects.size() == 1 and second.effects[0].target == 0,
			"Enemy skill applies on schedule only for living opponent: " + id)
		if second.effects.size() != 1:
			continue
		var effect: Dictionary = second.effects[0]
		var coord: Vector2i = effect.coord
		if id == "dye":
			_check(effect.element != effect.previous_element and effect.element == board.at(coord).element
				and before[board.index_of(coord)].id == board.at(coord).id, "Enemy dye changes only element")
		elif id == "confusion":
			_check(_ids(board) == all_ids and before != board.snapshot(), "Enemy confusion shuffles real tiles locally")
		else:
			_check(board.has_overlay(coord, id), "Enemy added the intended independent overlay: " + id)
		if id == "fog":
			_check(not board.is_locked(coord) and board.element_at(coord) >= 0, "Fog hides presentation without blocking a move")
			Encounter.enemy_turn(setup.boards, setup.players, [], 3)
			var expiry := Encounter.enemy_turn(setup.boards, setup.players, [], 4)
			_check(not board.has_overlay(coord, id) and expiry.effects[0].action == "expired",
				"Fog expires after its configured successful turns")
		if id == "vine":
			var intermediate := Encounter.enemy_turn(setup.boards, setup.players, [], 3)
			var spread := Encounter.enemy_turn(setup.boards, setup.players, [], 4)
			_check(intermediate.effects.is_empty() and spread.effects.size() == 1
				and spread.effects[0].action == "spread" and spread.effects[0].origin == coord,
				"Vines spread orthogonally only after their configured delay")


func _bosses() -> void:
	var setup := _fixture()
	setup.config.bosses = [{"id": "element_wall", "element": Data.Element.FIRE, "factor": 0.5}, {}]
	_check(_swap(setup).damage == [20, 0], "Element wall applies only to its named element")

	setup = _fixture(true)
	setup.config.bosses = [
		{"id": "delay", "first_factor": 0.5, "later_factor": 2.0},
		{"id": "delay", "first_factor": 0.5, "later_factor": 2.0},
	]
	_check(_swap(setup).damage == [120, 60], "Delay changes the first global wave and later base damage")

	setup = _fixture()
	setup.config.bosses = [{"id": "resonance", "factor": 0.5}, {}]
	_check(_swap(setup).damage == [20, 0], "Resonance penalizes an exchange with just one scoring side")
	setup = _fixture()
	setup.config.bosses = [{"id": "resonance", "factor": 0.5}, {}]
	setup.config.wave_cap = 1
	_check(_force(setup, [[Vector2i.ZERO], [Vector2i.ZERO]]).damage == [10, 10],
		"Resonance does not penalize both sides doing damage")

	setup = _fixture()
	setup.config.bosses = [{"id": "chaos", "factor": 0.5}, {}]
	_check(_swap(setup).damage == [20, 0], "Chaos penalizes mono-element damage")
	setup = _fixture()
	setup.config.bosses = [{"id": "chaos", "factor": 0.5}, {}]
	setup.config.wave_cap = 1
	_check(_force(setup, [[Vector2i.ZERO, Vector2i.RIGHT], []]).damage == [20, 0],
		"Chaos leaves mixed-element transactions alone")

	setup = _fixture()
	setup.config.bosses = [{"id": "enhanced_ban", "factor": 0.5}, {}]
	var board: Board = setup.boards[0]
	board.set_enhancement(board.at(RELAY), "sharp")
	_check(_swap(setup).damage == [43, 0], "Enhanced ban reduces base only for enhanced tiles")
	setup = _fixture()
	setup.config.bosses = [{"id": "basic_ban", "factor": 0.5}, {}]
	board = setup.boards[0]
	board.set_enhancement(board.at(RELAY), "sharp")
	_check(_swap(setup).damage == [33, 0], "Basic ban reduces base only for ordinary tiles")

	setup = _fixture()
	setup.config.bosses = [{"id": "adaptive", "factor": 0.5}, {}]
	setup.config.previous_elements = [Data.Element.FIRE, -1]
	var adaptive := _swap(setup)
	_check(adaptive.damage == [20, 0] and adaptive.dominant_elements == [Data.Element.FIRE, -1],
		"Adaptive penalizes prior dominant damage and reports the new dominant element")
	setup = _fixture()
	setup.config.bosses = [{"id": "adaptive", "factor": 0.5}, {}]
	setup.config.previous_elements = [Data.Element.FIRE, -1]
	setup.config.wave_cap = 1
	_check(_force(setup, [[Vector2i(3, 0)], []]).damage == [10, 0],
		"A free mutation does not count as the next shared exchange for Adaptive")

	_check(Encounter.max_steps(8, [{"id": "compression", "steps": 2}, {"id": "compression", "steps": 2}]) == 6
		and Encounter.max_steps(1, [{"id": "compression", "steps": 8}]) == 1,
		"Compression applies one shared reduction and retains a playable minimum")
