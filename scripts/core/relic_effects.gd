extends RefCounted

const Data = preload("res://scripts/core/game_data.gd")
const NO_COORD := Vector2i(-1, -1)


static func actions(event: String, side: int, players: Array, context: Dictionary,
		turn_uses: Dictionary, config: Dictionary, consume: bool = true) -> Array[Dictionary]:
	var collected: Array[Dictionary] = []
	if side < 0 or side >= players.size():
		return collected
	var player: Dictionary = players[side]
	var counters := turn_uses
	if not consume:
		player = player.duplicate()
		player.relic_stage_uses = player.get("relic_stage_uses", {}).duplicate()
		player.relic_run_uses = player.get("relic_run_uses", {}).duplicate()
		counters = turn_uses.duplicate()
	for relic: String in player.get("relics", []):
		if relic.is_empty():
			continue
		var definition: Dictionary = Data.relic(relic, config)
		var rules: Array = definition.get("rules", [])
		for index in range(rules.size()):
			var rule: Dictionary = rules[index]
			if rule.get("on") != event:
				continue
			var condition: Dictionary = rule.get("when", {})
			var selected := _context_for(condition, context)
			if selected.is_empty() or not _qualifies(condition, selected):
				continue
			var limit := int(rule.get("limit", 0))
			var key := "%s/%s" % [relic, str(rule.get("limit_key", index))]
			if limit > 0 and not _allow_use(player, counters, str(rule.get("limit_scope", "turn")), key, limit):
				continue
			var action := rule.duplicate(true)
			action.relic = relic
			action.source = side
			action.target = 1 - side if rule.get("target") == "ally" else side
			action.event = event
			action.coord = selected.get("coord", NO_COORD)
			action.event_element = int(selected.get("element", -1))
			action.event_property = str(selected.get("property", ""))
			collected.append(action)
	return collected


static func active(players: Array, config: Dictionary) -> bool:
	for player: Dictionary in players:
		for id: String in player.get("relics", []):
			if not id.is_empty() and not Data.relic(id, config).get("rules", []).is_empty():
				return true
	return false


static func _allow_use(player: Dictionary, turn_uses: Dictionary, scope: String, key: String, limit: int) -> bool:
	var counter := turn_uses
	var field := ""
	if scope == "stage":
		field = "relic_stage_uses"
	elif scope == "run":
		field = "relic_run_uses"
	if not field.is_empty():
		counter = player.get(field, {})
	var used := int(counter.get(key, 0))
	if used >= limit:
		return false
	counter[key] = used + 1
	if not field.is_empty():
		player[field] = counter
	return true


static func _context_for(condition: Dictionary, base: Dictionary) -> Dictionary:
	var groups: Array = base.get("groups", [])
	if groups.is_empty():
		return base if not base.is_empty() else {"coord": NO_COORD}
	if not condition.has("run_exact") and not condition.has("run_min") and not condition.has("element"):
		return base
	for group: Dictionary in groups:
		var candidate := base.duplicate()
		candidate.coord = group.origin
		candidate.element = group.element
		candidate.runs = group.runs
		if _qualifies(condition, candidate):
			return candidate
	return {}


static func _qualifies(condition: Dictionary, context: Dictionary) -> bool:
	for key: String in condition:
		var expected: Variant = condition[key]
		match key:
			"element", "property", "kind", "obstacle", "item", "direction", "clear_kind":
				var actual: Variant = context.get(key)
				if expected is Array:
					if actual not in expected:
						return false
				elif actual != expected:
					return false
			"enhanced", "weakness", "forced", "natural", "both", "overlap", "broken", "active":
				if bool(context.get(key, false)) != bool(expected):
					return false
			"boss":
				var boss: String = context.get("boss", "")
				if (expected is bool and expected != (not boss.is_empty())) or (expected is String and expected != boss):
					return false
			"skill":
				if expected not in context.get("skills", []):
					return false
			"cross_kind":
				if context.get("cross_kind") != expected:
					return false
			"run_min", "run_exact":
				var runs: Array = context.get("runs", [])
				if runs.is_empty() or (key == "run_min" and int(runs.max()) < int(expected)) or (key == "run_exact" and expected not in runs):
					return false
			_:
				if key.ends_with("_min"):
					if float(context.get(key.trim_suffix("_min"), 0.0)) < float(expected):
						return false
				elif key.ends_with("_max"):
					if float(context.get(key.trim_suffix("_max"), 0.0)) > float(expected):
						return false
				else:
					return false
	return true


static func apply_damage_actions(actions_to_apply: Array, boards: Array, players: Array, stats: Array,
		effects: Array, config: Dictionary, wave_factor: float = 1.0) -> void:
	var effect_limit := clampi(int(config.get("max_effects_per_wave", Data.DEFAULTS.max_effects_per_wave)), 1, 2000)
	for action: Dictionary in actions_to_apply:
		var target: int = action.target
		var own: Dictionary = stats[target]
		var amount := float(action.get("amount", 0.0))
		var effect := marker(action)
		match str(action.op):
			"base":
				var delta := maxf(-float(own.untyped), amount * wave_factor)
				own.base += delta
				own.untyped += delta
				effect.amount = delta
			"add":
				own.add = maxf(-1.0, float(own.add) + amount)
			"multiply":
				own.multiply = 0.0 if amount <= 0.0 else float(own.multiply) * amount
			"gold":
				var wallet := maxi(0, int(players[target].get("gold", 0)) + int(own.gold))
				effect.amount = maxi(-wallet, int(amount))
				own.gold += int(effect.amount)
			"steps":
				own.extra_steps += maxi(0, int(amount))
			"permanent_pool":
				if not _apply_permanent_pool(action, boards[target], players[target], config):
					continue
			"grow", "stamp", "dye", "force", "obstacle_hit", "cleanse":
				if effects.size() <= effect_limit:
					_collect_board_effects(action, boards[target], players[target], effects, config, effect_limit)
				continue
			_:
				continue
		if effects.size() <= effect_limit:
			effects.append(effect)


static func marker(action: Dictionary, kind: String = "relic_proc") -> Dictionary:
	return {
		"source": action.source, "target": action.target, "coord": action.coord, "origin": action.coord,
		"kind": kind, "relic": action.relic, "event": action.event, "op": action.op,
		"amount": action.get("amount", 0.0), "element": action.event_element, "special": "",
		"generated_by_relic_rule": true,
	}


static func _apply_permanent_pool(action: Dictionary, board: RefCounted, player: Dictionary, config: Dictionary) -> bool:
	var element := _effect_element(action, player, config)
	if element < 0 or element >= 5:
		return false
	var mods: Array = player.get("relic_pool_mods", [])
	var mod := {
		"element": element, "property": action.get("property", ""), "amount": action.get("amount", 0.0),
		"element_weight_delta": action.get("weight_delta", 0.0), "damage_delta": action.get("damage_delta", 0),
	}
	# Sum equal keys rather than keeping one entry for every trigger across a long run.
	var merged := false
	for entry: Dictionary in mods:
		if entry.element == mod.element and entry.property == mod.property:
			for key in ["amount", "element_weight_delta", "damage_delta"]:
				entry[key] = float(entry.get(key, 0.0)) + float(mod[key])
			merged = true
			break
	if not merged:
		mods.append(mod)
	player.relic_pool_mods = mods
	board.add_pool_modifier(mod)
	return true


static func _effect_element(action: Dictionary, player: Dictionary, config: Dictionary) -> int:
	var value: Variant = action.get("element", "source")
	if value is int:
		return value
	if value == "counter":
		return Data.counter_for(int(player.get("monster", -1)), config)
	return int(action.event_element)


static func _collect_board_effects(action: Dictionary, board: RefCounted, player: Dictionary, effects: Array,
		config: Dictionary, effect_limit: int) -> void:
	var element := _effect_element(action, player, config)
	var candidates := _target_candidates(action, board)
	var count := clampi(int(action.get("count", 1)), 1, 64)
	var op: String = action.op
	var property: String = action.get("property", "")
	var selection: String = action.get("select", "origin")
	if selection == "random":
		for index in range(candidates.size() - 1, 0, -1):
			var next: int = board.rng.randi_range(0, index)
			var position := candidates[index]
			candidates[index] = candidates[next]
			candidates[next] = position
	for coord in candidates:
		# Allow one overflow marker so the caller records that this wave exceeded its budget.
		if count <= 0 or effects.size() > effect_limit:
			break
		# An origin can currently contain the removed tile. Validate its replacement after gravity.
		var defer_target: bool = selection == "origin" and op in ["stamp", "dye"] and action.event in ["tile", "wave", "enhancement"]
		if not defer_target and not _eligible_target(board, coord, action, element, property):
			continue
		var effect := marker(action, "growth" if op == "grow" else op)
		effect.coord = coord
		effect.element = element
		effect.special = property
		effect.params = action.get("params", {})
		effect.overwrite = action.get("overwrite", false)
		effects.append(effect)
		count -= 1


static func _eligible_target(board: RefCounted, coord: Vector2i, action: Dictionary, element: int, property: String) -> bool:
	var op: String = action.op
	var tile: Dictionary = board.at(coord)
	if action.has("target_element") and int(tile.element) != int(action.target_element):
		return false
	match op:
		"stamp":
			return not board.is_blocked(coord) and (tile.special == "" or action.get("overwrite", false))
		"dye":
			return not board.is_blocked(coord) and element >= 0 and element < 5 and tile.element != element
		"grow":
			return not board.is_blocked(coord)
		"obstacle_hit":
			return board.is_locked(coord) and (property.is_empty() or board.has_overlay(coord, property))
		"cleanse":
			return not board.overlay_at(coord).is_empty() if property.is_empty() else board.has_overlay(coord, property)
	return true


static func _target_candidates(action: Dictionary, board: RefCounted) -> Array[Vector2i]:
	var coord: Vector2i = action.coord
	var candidates: Array[Vector2i] = []
	var selection: String = action.get("select", "origin")
	if selection == "origin":
		if board.contains(coord):
			candidates.append(coord)
		return candidates
	var radius := clampi(int(action.get("radius", 0)), 0, board.size - 1)
	for y in range(board.size):
		for x in range(board.size):
			var position := Vector2i(x, y)
			if selection == "neighbors":
				var offset := (position - coord).abs()
				if position == coord or (maxi(offset.x, offset.y) if action.get("include_diagonal", false) else offset.x + offset.y) > radius:
					continue
			candidates.append(position)
	return candidates
