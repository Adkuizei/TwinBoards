extends SceneTree

const Board = preload("res://scripts/core/board_model.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Effects = preload("res://scripts/core/relic_effects.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const EXPANSION = preload("res://data/relics/expanded.tres")
const RELAY := Vector2i(3, 5)
const SESSION_EVENTS := ["stage_start", "stage_clear", "item_used", "shop_open", "shop_buy", "shop_sell", "shop_refresh"]

var _config := Data.defaults(null, "campaign")
var _errors := 0
var _coverage := {"board": 0, "pool": 0, "authority": 0}


func _init() -> void:
	var covered: Array[String] = []
	var cases := 0
	for entry in EXPANSION.entries:
		var id: String = entry.id
		var relic := Data.relic(id, _config)
		var successful := true
		for rule: Dictionary in relic.get("rules", []):
			var mode := "board"
			var verified := false
			if rule.on == "pool":
				mode = "pool"
				verified = _pool(id, rule)
			elif rule.on in SESSION_EVENTS:
				mode = "authority"
				verified = _authority(id, rule)
			else:
				verified = _battle(id, rule)
			cases += 1
			if verified:
				_coverage[mode] += 1
			else:
				_errors += 1
				successful = false
				push_error("Rule did not activate: %s (%s/%s, %s)" % [id, rule.on, rule.op, rule.get("when", {})])
		if successful and not relic.get("rules", []).is_empty():
			covered.append(id)
	print("RELIC MATRIX: %d/%d relics and %d/%d rules, %s" % [
		covered.size(), EXPANSION.entries.size(), cases - _errors, cases, _coverage,
	])
	quit(int(_errors > 0 or covered.size() != 50))


func _setup(id: String, side: int) -> Dictionary:
	var fixture := Resolver.cross_fixture()
	var config := _config.duplicate()
	config.merge(fixture.config, true)
	config.counter_multiplier = 1.0
	fixture.config = config
	fixture.players[0].relics = []
	fixture.players[1].relics = []
	fixture.players[side].relics.append(id)
	return fixture


func _pool(id: String, rule: Dictionary) -> bool:
	var baseline := Board.new()
	var equipped := Board.new()
	baseline.configure([], -1, _config)
	equipped.configure([id], -1, _config)
	var element := int(rule.get("element", 0))
	var before := baseline.distribution(element)
	var after := equipped.distribution(element)
	match rule.op:
		"element_weight":
			return is_equal_approx(float(after.weight), float(before.weight) * float(rule.amount))
		"element_damage":
			return int(after.base_damage) == int(before.base_damage) + int(rule.amount)
		"enhancement_weight":
			return is_equal_approx(float(after.weights[rule.property]), float(before.weights[rule.property]) + float(rule.amount))
	return false


func _authority(id: String, rule: Dictionary) -> bool:
	var when: Dictionary = rule.get("when", {})
	var context := {
		"kind": when.get("kind", "item"), "item": when.get("item", ""),
		"gold": int(when.get("gold_min", 50)), "steps": int(when.get("steps_max", 5)),
		"boss": "delay" if when.get("boss", false) else "", "stage": 4,
	}
	var actions := Effects.actions(rule.on, 0, [{"relics": [id]}], context, {}, _config)
	for action in actions:
		if action.op == rule.op and is_equal_approx(float(action.get("amount", 0)), float(rule.get("amount", 0))):
			if rule.op != "award_item" or action.item == rule.item:
				return true
	return false


func _battle(id: String, rule: Dictionary) -> bool:
	var when: Dictionary = rule.get("when", {})
	var side := 1 if when.get("direction") == "in" or (rule.on == "tile" and int(when.get("wave_min", 1)) == 2) else 0
	var fixture := _setup(id, side)
	var forces := [[], []]
	var swap := false
	match rule.on:
		"tile", "enhancement":
			if int(when.get("wave_min", 1)) > 1:
				_set_relay(fixture)
				swap = true
				if when.has("property"):
					var board: Board = fixture.boards[side]
					board.set_enhancement(board.at(RELAY + Vector2i.UP), when.property)
			else:
				var board: Board = fixture.boards[side]
				var tile := board.at(RELAY)
				var element := int(when.get("element", Data.Element.FIRE))
				tile.element = element
				var property: String = when.get("property", "sharp" if when.get("enhanced", false) else "")
				board.set_enhancement(tile, property)
				if when.get("weakness", false):
					for monster in range(5):
						if Data.counter_for(monster, fixture.config) == element:
							fixture.players[side].monster = monster
				if rule.op == "cleanse":
					fixture.boards[1].set_overlay(Vector2i.ZERO, rule.property, 1, 2)
				if when.get("natural", false):
					_line(board, element, 3)
				else:
					forces[side].append(RELAY)
		"wave":
			_wave_setup(fixture, rule)
		"cross":
			var board: Board = fixture.boards[0]
			var property := "twin" if when.get("cross_kind") == "force" else "mirror"
			board.set_enhancement(board.at(RELAY), property)
			forces[0].append(RELAY)
		"settle":
			if int(when.get("wave_min", 1)) > 1:
				_set_relay(fixture)
				swap = true
			else:
				forces[0].append(Vector2i.ZERO)
				if when.get("both", false):
					forces[1].append(Vector2i.ZERO)
		"obstacle":
			var board: Board = fixture.boards[side]
			var obstacle: String = when.get("obstacle", "rock")
			board.set_overlay(Vector2i.ZERO, obstacle, 1 if when.get("broken", true) else 2)
			forces[side].append(Vector2i.ZERO)
			# A neighbor remains available for effects that reach the ally field.
		_:
			return false
	var resolver := Resolver.new()
	var result := (
		resolver.resolve(fixture.boards, fixture.a, fixture.b, fixture.players, fixture.config) if swap
		else resolver.resolve_board_changes(fixture.boards, fixture.players, fixture.config, forces)
	)
	for wave: Dictionary in result.get("waves", []):
		for event: Dictionary in wave.effects:
			if event.relic == id and event.get("event") == rule.on and event.get("op") == rule.op:
				if rule.op != "multiply" and rule.op != "tile_multiply" or is_equal_approx(float(event.amount), float(rule.amount)):
					return true
	return false


func _set_relay(fixture: Dictionary) -> void:
	fixture.players[0].relics.append("fire_water")
	fixture.players[1].relics.append("water_echo")


func _wave_setup(fixture: Dictionary, rule: Dictionary) -> void:
	var when: Dictionary = rule.get("when", {})
	var board: Board = fixture.boards[0]
	var ally: Board = fixture.boards[1]
	var element := int(when.get("element", Data.Element.FIRE))
	var length := maxi(3, maxi(int(when.get("run_exact", 0)), maxi(int(when.get("run_min", 0)), int(when.get("own_min", 0)))))
	_line(board, element, length)
	if when.get("both", false) or when.get("overlap", false) or int(when.get("ally_min", 0)) > 0:
		_line(ally, Data.Element.WATER, maxi(3, int(when.get("ally_min", 0))))
	if when.has("skill"):
		fixture.players[0].enemy_skills = [when.skill]
	if when.get("boss", false):
		fixture.config.bosses = [{"id": "adaptive", "factor": 0.75}, {}]
	var recipient := ally if rule.get("target") == "ally" else board
	if rule.op == "cleanse":
		recipient.set_overlay(Vector2i.ZERO, rule.property, 1, 2)
	if rule.op == "obstacle_hit":
		var coord := Vector2i.ZERO
		if rule.get("select") == "neighbors":
			for group: Dictionary in board.matches().groups:
				if group.element == element and int(group.runs.max()) >= int(when.get("run_min", 3)):
					coord = group.origin + Vector2i.UP
					break
		recipient.set_overlay(coord, rule.get("property", "rock"), 2, 2)


func _line(board: Board, element: int, length: int) -> void:
	for x in range(1, length + 1):
		board.at(Vector2i(x, 5)).element = element
	board.at(Vector2i(0, 5)).element = (element + 1) % 5
	if length + 1 < board.size:
		board.at(Vector2i(length + 1, 5)).element = (element + 1) % 5
