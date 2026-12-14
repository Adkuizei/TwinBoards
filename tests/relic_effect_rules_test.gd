extends SceneTree

const Board = preload("res://scripts/core/board_model.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Effects = preload("res://scripts/core/relic_effects.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const RELAY := Vector2i(3, 5)

var checks := 0
var failures := 0


func _init() -> void:
	_tile_and_pool_rules()
	_tradeoff_and_stamp()
	_coop()
	_obstacles()
	_permanent_growth()
	_authority_preview()
	_resource_overrides()
	_followup_turn_limits()
	_external_cross_feedback()
	print("RELIC EFFECT RULES: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _setup(first: Array = [], second: Array = []) -> Dictionary:
	var fixture := Resolver.cross_fixture()
	var config := Data.defaults(null, "campaign")
	config.merge(fixture.config, true)
	config.counter_multiplier = 1.0
	fixture.config = config
	fixture.players[0].relics = first
	fixture.players[1].relics = second
	return fixture


func _swap(fixture: Dictionary) -> Dictionary:
	return Resolver.new().resolve(fixture.boards, fixture.a, fixture.b, fixture.players, fixture.config)


func _force(fixture: Dictionary, first: Array = [], second: Array = []) -> Dictionary:
	return Resolver.new().resolve_board_changes(fixture.boards, fixture.players, fixture.config, [first, second])


func _events(result: Dictionary, id: String) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for wave in result.get("waves", []):
		for effect: Dictionary in wave.effects:
			if effect.relic == id:
				events.append(effect)
	return events


func _tile_and_pool_rules() -> void:
	var fixture := _setup(["unpolished_charm"])
	var result := _swap(fixture)
	_check(result.valid and result.damage == [48, 0] and _events(result, "unpolished_charm").size() == 4,
		"Unpolished charm only augments the removed ordinary first-wave tiles")
	var board := Board.new(10, 91)
	board.configure(["salt_furnace_scales", "earth_tide_rubbing", "brass_tuning_fork"], 10, fixture.config)
	_check(board.distribution(Data.Element.WATER).base_damage == 13 and board.distribution(Data.Element.FIRE).base_damage == 8,
		"Salt furnace makes its signed elemental damage tradeoff")
	_check(is_equal_approx(board.distribution(Data.Element.EARTH).weight, 1.4)
		and board.distribution(Data.Element.METAL).weights.echo == 14.0,
		"Data-driven pool weighting stays conditional on the affected element")


func _tradeoff_and_stamp() -> void:
	var fixture := _setup(["gilded_resonator"])
	var first: Board = fixture.boards[0]
	first.set_enhancement(first.at(RELAY), "gold")
	var result := _force(fixture, [RELAY])
	_check(result.valid and result.waves[0].damage == [8, 0] and result.gold[0] == 5
		and _events(result, "gilded_resonator").size() == 2,
		"Gilded resonator yields five coins and reduces the golden tile damage")
	fixture = _setup([], ["riverbed_marker"])
	var second: Board = fixture.boards[1]
	var trigger := RELAY + Vector2i(2, 0)
	second.set_enhancement(second.at(trigger), "gold")
	result = _force(fixture, [], [trigger])
	var position := second.index_of(trigger)
	_check(result.waves[0].damage[1] == 19 and result.waves[0].after_drop[1][position].special == ""
		and result.waves[0].boards[1][position].special == "sharp",
		"Riverbed marker checks the cleared enhanced water and stamps its post-drop replacement")


func _coop() -> void:
	var fixture := _setup([], ["pegboard_of_two"])
	var first: Board = fixture.boards[0]
	first.set_enhancement(first.at(RELAY), "twin")
	var result := _swap(fixture)
	var events := _events(result, "pegboard_of_two")
	var compatible := func(event: Dictionary) -> bool: return event.source == 1 and event.target == 1 and event.kind == "growth" and event.amount == 4
	_check(events.size() == 2 and events.all(compatible),
		"Incoming cross-board event grows two distinct tiles on the receiving board")
	fixture = _setup(["harmony_weights"])
	result = _force(fixture, [Vector2i.ZERO], [Vector2i.ZERO])
	_check(result.waves[0].damage == [10, 11] and _events(result, "harmony_weights").size() == 1,
		"Both players clearing lets harmony multiply only the ally damage")
	fixture = _setup(["mountain_rain_rope"])
	result = _force(fixture, [Vector2i.ZERO], [])
	_check(result.waves[0].damage == [8, 0], "Mountain rope exposes its solo damage penalty")


func _obstacles() -> void:
	var fixture := _setup(["lead_apron", "chip_pouch", "frost_suture"])
	var first: Board = fixture.boards[0]
	var rock := RELAY + Vector2i.UP
	var frozen := Vector2i.ZERO
	first.set_overlay(rock, "rock", 2)
	first.set_overlay(frozen, "freeze", 1, 3)
	fixture.players[0].enemy_skills = ["freeze"]
	var result := _swap(fixture)
	_check(result.waves[0].damage[0] == 52 and _events(result, "lead_apron").size() == 1
		and _events(result, "frost_suture").size() == 1 and not first.has_overlay(frozen, "freeze"),
		"Rock chip adds damage and a configured enemy freeze lets frost suture chip another tile")
	var after := Resolver.new().resolve_board_changes(fixture.boards, fixture.players, fixture.config, [[rock], []])
	_check(after.gold[0] == 1 and _events(after, "chip_pouch").size() == 1,
		"Destroying the remaining rock layer awards chip-pouch gold without fake tile scoring")


func _permanent_growth() -> void:
	var fixture := _setup(["distillation_wheel"])
	var result := _swap(fixture)
	var records: Array = fixture.players[0].relic_pool_mods
	_check(_events(result, "distillation_wheel").size() == 4 and records.size() == 1 and records[0].damage_delta == 4,
		"Clearing weakness tiles grows a run-persistent pool entry")
	var first := Board.new(10, 65)
	first.configure([], 10, fixture.config, records)
	_check(first.distribution(Data.Element.FIRE).base_damage == 14,
		"Permanent pool growth survives board recreation and relic removal")
	var repeated := _setup(["distillation_wheel"])
	repeated.players[0] = fixture.players[0]
	result = _swap(repeated)
	_check(_events(result, "distillation_wheel").size() == 1 and records[0].damage_delta == 5,
		"Run-scope limit lets the final proc through and stops further growth")


func _authority_preview() -> void:
	var fixture := _setup(["market_corridor_pass"])
	var context := {"gold": 10, "stage": 2}
	var player: Dictionary = fixture.players[0]
	var preview := Effects.actions("shop_refresh", 0, fixture.players, context, {}, fixture.config, false)
	_check(preview.size() == 1 and not player.has("relic_stage_uses"),
		"Price preview is side-effect free and identifies the equipped relic")
	var first := Effects.actions("shop_refresh", 0, fixture.players, context, {}, fixture.config)
	var second := Effects.actions("shop_refresh", 0, fixture.players, context, {}, fixture.config)
	var third := Effects.actions("shop_refresh", 0, fixture.players, context, {}, fixture.config)
	_check(first.size() == 1 and second.size() == 1 and third.is_empty(),
		"Shop refresh discount spends two stage-limited uses")


func _resource_overrides() -> void:
	var fixture := _setup()
	var config: Dictionary = fixture.config
	config.special_catalog = config.special_catalog.duplicate(true)
	config.special_catalog.gold.params.gold = 9
	config.gold_tile_reward = -1
	config.base_value = 17
	config.element_values = []
	var board := Board.new()
	board.configure([], -1, config)
	var tile := board.make_tile(Data.Element.FIRE, "gold")
	_check(tile.value == 17 and tile.params.gold == 9,
		"Unspecified board base and gold mode override inherit Resource values")
	config.gold_tile_reward = 2
	board.configure([], -1, config)
	_check(board.make_tile(Data.Element.FIRE, "gold").params.gold == 2 and tile.params.gold == 9,
		"A mode can override golden rewards only for its own newly configured tiles")
	fixture.boards[0].tiles[fixture.boards[0].index_of(RELAY)] = tile
	var turn := _force(fixture, [RELAY])
	_check(turn.gold[0] == 9, "An existing golden tile keeps its explicit minted reward at resolution")


func _followup_turn_limits() -> void:
	var first := _setup(["unpolished_charm"])
	var opened := _swap(first)
	var followup := _setup(["unpolished_charm"])
	followup.config.prior_rule_uses = opened.rule_uses
	var continued := _force(followup, [Vector2i.ZERO, Vector2i.RIGHT])
	_check(continued.waves[0].damage[0] == 22 and _events(continued, "unpolished_charm").size() == 1,
		"An enemy followup can consume only the one remaining first-wave relic use")
	var next_exchange := _setup(["unpolished_charm"])
	var new_turn := _force(next_exchange, [Vector2i.ZERO, Vector2i.RIGHT])
	_check(new_turn.waves[0].damage[0] == 24 and _events(new_turn, "unpolished_charm").size() == 2,
		"An independent transaction starts with fresh turn-scoped relic counters")


func _external_cross_feedback() -> void:
	var fixture := _setup(["transplanted_palm"])
	var ally: Board = fixture.boards[1]
	ally.at(Vector2i.ZERO).element = Data.Element.WATER
	fixture.config.external_events = [{
		"source": 0, "target": 1, "kind": "dye", "item": "prism", "relic": "", "special": "",
		"element": Data.Element.WATER, "coord": Vector2i.ZERO, "origin": Vector2i.ZERO,
	}]
	var result := _force(fixture)
	var procs := _events(result, "transplanted_palm")
	_check(result.damage == [0, 0] and procs.size() == 2 and procs[0].target == 1,
		"An already-applied cross consumable can trigger ally stamps without a natural match")
