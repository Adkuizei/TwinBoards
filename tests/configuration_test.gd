extends SceneTree

const Game = preload("res://scripts/core/game_session.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Configuration = preload("res://scripts/data/game_configuration.gd")
const Campaign = preload("res://scripts/core/campaign_data.gd")
const Scratch := "res://.godot/phase5-authoring-test.tres"

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var source := Data.DEFAULT_CONFIG
	var quick := Data.defaults(source, "quick")
	var expedition := Data.defaults(source, "campaign")
	_check(source.validation_errors().is_empty(), "all authored resource IDs and parameters validate")
	_check(quick.relic_catalog.size() == 14 and expedition.relic_catalog.size() == 64, "legacy and expedition catalog sizes")
	_check(expedition.encounters.size() == 24 and expedition.relic_slots == 5, "24 encounters and 5 equipped slots")
	var authoring: Configuration = source.duplicate()
	authoring.expanded_relics = source.expanded_relics.duplicate()
	authoring.expanded_relics.entries = source.expanded_relics.entries.duplicate()
	authoring.expanded_relics.entries.append(source.expanded_relics.entries[0])
	_check(not authoring.validation_errors().is_empty(), "duplicate relic ID is reported")
	authoring.expanded_relics.entries.pop_back()
	authoring.expedition_settings = source.expedition_settings.duplicate()
	authoring.expedition_settings.base_value = 21
	authoring.expedition_settings.starting_gold = 23
	authoring.expedition_settings.refresh_cost = 6
	authoring.expedition_settings.counter_multiplier = 1.8
	authoring.expedition_settings.relic_price_by_rarity = {"common": 8, "rare": 9, "epic": 10, "legendary": 11}
	authoring.expedition_settings.opening_relic_selection = false
	authoring.encounters = source.encounters.duplicate()
	authoring.encounters[0] = source.encounters[0].duplicate()
	authoring.encounters[0].hp = 311
	authoring.encounters[0].steps = 12
	authoring.elements = source.elements.duplicate()
	authoring.elements.entries = source.elements.entries.duplicate()
	var metal = source.elements.entries[0].duplicate()
	metal.parameters = metal.parameters.duplicate(true)
	metal.parameters.weight = 3.0
	metal.parameters.counter = 4
	authoring.elements.entries[0] = metal
	var freeze = source.enemy_skills.entries[0].duplicate()
	freeze.parameters = freeze.parameters.duplicate(true)
	freeze.parameters.every = 5
	authoring.enemy_skills = source.enemy_skills.duplicate()
	authoring.enemy_skills.entries = source.enemy_skills.entries.duplicate()
	authoring.enemy_skills.entries[0] = freeze
	var shield = source.bosses.entries[0].duplicate()
	shield.parameters = shield.parameters.duplicate(true)
	shield.parameters.factor = 0.42
	authoring.bosses = source.bosses.duplicate()
	authoring.bosses.entries = source.bosses.entries.duplicate()
	authoring.bosses.entries[0] = shield
	authoring.boss_order.assign(["element_wall"])
	_check(ResourceSaver.save(authoring, Scratch) == OK, "edited native Resource saves")
	var edited: Configuration = ResourceLoader.load(Scratch, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	_check(edited != null and edited.validation_errors().is_empty(), "edited .tres reloads and validates")
	if edited == null:
		_finish()
		return
	var changed := Data.defaults(edited, "campaign")
	_check(Campaign.skill("freeze", changed).every == 5, "enemy skills use edited values")
	_check(Campaign.boss_for(4, 256, changed).description.contains("0.42"), "Boss tooltip and multiplier use the edited value")
	var game := Game.new()
	game.game_configuration = edited
	game.swap_time = 0
	game.wave_time = 0
	root.add_child(game)
	game.start(50529, "campaign")
	_check(game.snapshot().players[0].routes[0].max_hp == 311 and game.snapshot().players[1].routes[0].steps == 12,
		"both native route records use edited encounter resource")
	game.submit(0, "route", {"index": 0})
	game.submit(1, "route", {"index": 0})
	if game.phase != "playing":
		_check(false, "edited settings can start an actual battle")
		game.free()
		_finish()
		return
	var state := game.snapshot()
	_check(state.players[0].gold == 23 and state.base_steps == 12 and state.counter_multiplier == 1.8,
		"session applies edited economy, steps and counter multiplier")
	_check(state.refresh_cost == 6 and state.players[0].pool.elements[0].weight == 3.0
		and state.players[0].board[0].value == 21, "session board uses edited pool and base damage")
	_check(state.catalog_ui.relics.metal_stamp.price == 8 and state.catalog_ui.counter_elements[0] == 4,
		"host presentation derives price and element data from the Resource")
	game.config.relic_catalog.metal_stamp.amount = 100
	game.config.encounters[0].hp = 2
	game.config.element_weights[0] = 99.0
	_check(Data.relic("metal_stamp", Data.defaults(edited, "campaign")).amount != 100 and edited.encounters[0].hp == 311
		and edited.elements.entries[0].parameters.weight == 3.0 and source.encounters[0].hp == 140,
		"runtime mutation cannot alter the edited Resource or shared defaults")
	game.free()
	_finish()


func _finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Scratch))
	print("PHASE FIVE NATIVE CONFIG: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func _check(ok: bool, details: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(details)
