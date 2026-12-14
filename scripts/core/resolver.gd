extends RefCounted

const Board = preload("res://scripts/core/board_model.gd")
const Data = preload("res://scripts/core/game_data.gd")
const RelicEffects = preload("res://scripts/core/relic_effects.gd")
const NO_COORD := Vector2i(-1, -1)
# Keep integer damage and its proportional attribution exact near the limit of double precision.
const MAX_EXACT_DAMAGE := (1 << 52) - 1


func resolve(boards: Array, a: Vector2i, b: Vector2i, players: Array, options: Dictionary = {}) -> Dictionary:
	if not _valid_boards(boards, players):
		return {"valid": false}
	if not Board.shared_swap_allowed(boards, a, b):
		return {"valid": false, "reason": "locked" if boards[0].valid_pair(a, b) else "invalid_pair"}
	for board in boards:
		board.swap(a, b)
	var natural := _natural(boards)
	if natural[0].cells.is_empty() and natural[1].cells.is_empty():
		for board in boards:
			board.swap(a, b)
		return {"valid": false}
	return _resolve(boards, players, options, natural, [{}, {}], true)


func resolve_board_changes(boards: Array, players: Array, options: Dictionary = {}, pending: Array = []) -> Dictionary:
	if not _valid_boards(boards, players):
		return {"valid": false}
	var force := [{}, {}]
	for side in range(mini(2, pending.size())):
		if pending[side] is Dictionary:
			for coord in pending[side]:
				if coord is Vector2i and boards[side].contains(coord):
					force[side][coord] = pending[side][coord]
		elif pending[side] is Array:
			for coord in pending[side]:
				if coord is Vector2i and boards[side].contains(coord):
					force[side][coord] = []
	return _resolve(boards, players, options, _natural(boards), force, false)


func _valid_boards(boards: Array, players: Array) -> bool:
	return boards.size() == 2 and players.size() == 2 and boards[0].size == boards[1].size


func _resolve(boards: Array, players: Array, options: Dictionary, natural: Array, pending: Array, swapped: bool) -> Dictionary:
	var config := Data.DEFAULTS.duplicate()
	config.merge(options, true)
	var bosses: Array = config.get("bosses", [{}, {}])
	var previous: Array = config.get("previous_elements", [-1, -1])
	var generic := RelicEffects.active(players, config)
	var settled := false
	var result := {
		"valid": true, "swap_boards": _snapshots(boards), "waves": [],
		"points": [0, 0], "gold": [0, 0], "capped": false, "reshuffled": false,
		"safety_limited": false, "numeric_saturated": false,
		"damage": [0, 0], "damage_by_element": [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]],
		"untyped": [0, 0], "dominant_elements": [-1, -1], "extra_steps": [0, 0],
	}
	var stats := [_stats(), _stats()]
	var prior_uses: Array = config.get("prior_rule_uses", [])
	for side in range(mini(2, prior_uses.size())):
		if prior_uses[side] is Dictionary:
			stats[side].rule_uses = prior_uses[side].duplicate()
	var cap := clampi(int(config.wave_cap), 1, 128)
	var effect_limit := clampi(int(config.max_effects_per_wave), 1, 2000)
	config.max_effects_per_wave = effect_limit
	for wave_number in range(1, cap + 1):
		var removed := _merged_cells(natural, pending)
		var external: Array = config.get("external_events", []) if generic and wave_number == 1 else []
		var external_actions: Array = config.get("external_actions", []) if generic and wave_number == 1 else []
		if removed[0].is_empty() and removed[1].is_empty() and external.is_empty() and external_actions.is_empty():
			break
		var matches: Array = []
		for side in range(2):
			for group in natural[side].groups:
				group.source = "natural"
				group.wave = wave_number
			matches.append(natural[side].groups)
		var effects: Array = []
		var obstacle_hits := [{}, {}]
		var before := _snapshots(boards)
		for side in range(2):
			if boards[side].has_obstacles():
				_resolve_obstacles(boards[side], side, removed[side], pending[side], effects, obstacle_hits[side])
		var forced := _forced_events(boards, pending, removed, wave_number)
		if generic:
			_dispatch_effect_rules(effects.duplicate() + external, boards, players, stats, effects, config, wave_number, removed)
			_dispatch_cross_rules(external, boards, players, stats, effects, config, wave_number, removed)
			RelicEffects.apply_damage_actions(external_actions, boards, players, stats, effects, config)
		if removed[0].is_empty() and removed[1].is_empty() and effects.is_empty():
			break
		for side in range(2):
			var boss: Dictionary = bosses[side] if side < bosses.size() else {}
			var last_element := int(previous[side]) if swapped and side < previous.size() else -1
			var wave_factor := _boss_wave_factor(boss, wave_number)
			_score_tiles(side, boards, players, removed[side], stats, effects, config, effect_limit, boss, last_element, wave_factor,
				{"wave": wave_number, "active": generic, "natural": natural[side].cells, "pending": pending[side], "removed": removed})
		for side in range(2):
			if not removed[side].is_empty() or not removed[1 - side].is_empty():
				_apply_relics(side, boards, players, matches, removed, stats[side], effects, wave_number, config,
					_boss_wave_factor(bosses[side] if side < bosses.size() else {}, wave_number))
			if generic and not removed[side].is_empty():
				var context := _battle_context(side, players, stats, config, wave_number, removed)
				context.merge(_wave_context(matches[side], removed[side]))
				var actions := RelicEffects.actions("wave", side, players, context, stats[side].rule_uses, config)
				RelicEffects.apply_damage_actions(actions, boards, players, stats, effects, config)
		var drops: Array = []
		for side in range(2):
			drops.append(boards[side].drop(removed[side]))
		var after_drop := _snapshots(boards)
		if effects.size() > effect_limit:
			effects.resize(effect_limit)
			result.safety_limited = true
		var applied := _apply_board_effects(boards, effects, stats, obstacle_hits)
		pending = applied.pending
		effects = applied.effects
		if generic:
			var followup: Array = []
			_dispatch_cross_rules(effects, boards, players, stats, followup, config, wave_number, removed)
			_merge_rule_effects(boards, followup, stats, obstacle_hits, pending, effects, effect_limit, result)
		natural = _natural(boards)
		if generic and not settled and (_no_cells(natural, pending) or wave_number == cap):
			settled = true
			var endings: Array = []
			for side in range(2):
				var context := _battle_context(side, players, stats, config, wave_number, removed)
				context.own = stats[side].tiles
				context.ally = stats[1 - side].tiles
				context.both = stats[side].base > 0.0 and stats[1 - side].base > 0.0
				var actions := RelicEffects.actions("settle", side, players, context, stats[side].rule_uses, config)
				RelicEffects.apply_damage_actions(actions, boards, players, stats, endings, config)
			_merge_rule_effects(boards, endings, stats, obstacle_hits, pending, effects, effect_limit, result)
			if not endings.is_empty():
				natural = _natural(boards)
		for effect in effects:
			effect.wave = wave_number

		var wave_saturated := false
		for side in range(2):
			var boss: Dictionary = bosses[side] if side < bosses.size() else {}
			var whole_factor := _boss_transaction_factor(boss, stats[side], stats[1 - side])
			var breakdown := _damage_breakdown(stats[side], whole_factor)
			wave_saturated = wave_saturated or breakdown.saturated
			result.points[side] = breakdown.total
			result.damage[side] = breakdown.total
			result.damage_by_element[side] = breakdown.by_element
			result.untyped[side] = breakdown.untyped
			result.dominant_elements[side] = _dominant(breakdown.by_element)
			result.gold[side] = stats[side].gold
			result.extra_steps[side] = stats[side].extra_steps
		result.numeric_saturated = result.numeric_saturated or wave_saturated
		result.waves.append({
			"number": wave_number, "matches": matches, "removed": _keys(removed),
			"forced": forced, "before": before, "after_drop": after_drop,
			"boards": _snapshots(boards), "effects": effects, "drops": drops,
			"scores": result.points.duplicate(), "base": [_finite_display(stats[0].base), _finite_display(stats[1].base)],
			"damage": result.damage.duplicate(), "damage_by_element": result.damage_by_element.duplicate(),
			"untyped": result.untyped.duplicate(),
			"multiplier": [_finite_display(_multiplier(stats[0])), _finite_display(_multiplier(stats[1]))],
			"numeric_saturated": wave_saturated,
			"gold": result.gold.duplicate(),
		})

	var unresolved := _merged_cells(natural, pending)
	if not unresolved[0].is_empty() or not unresolved[1].is_empty():
		for board in boards:
			board.reshuffle()
		result.capped = true
		result.reshuffled = true
	if not Board.has_shared_move(boards):
		boards[0].reshuffle(true)
		boards[1].reshuffle()
		if not Board.has_shared_move(boards):
			# The two boards can each have a move while all its endpoints are blocked by the other.
			for board in boards:
				for coord in Board.shared_locked([board]):
					for id in Board.OBSTACLES:
						board.remove_overlay(coord, id)
				board.reshuffle(true)
		result.reshuffled = true
	result.boards = _snapshots(boards)
	result.rule_uses = [stats[0].rule_uses, stats[1].rule_uses]
	return result


func _battle_context(side: int, players: Array, stats: Array, config: Dictionary, wave: int, removed: Array) -> Dictionary:
	var bosses: Array = config.get("bosses", [])
	var boss: Dictionary = bosses[side] if side < bosses.size() else {}
	var skills: Array = []
	for skill: Variant in players[side].get("enemy_skills", []):
		skills.append(skill.get("id", "") if skill is Dictionary else str(skill))
	return {
		"wave": wave, "own_wave": int(stats[side].waves), "own": removed[side].size(),
		"ally": removed[1 - side].size(), "both": not removed[0].is_empty() and not removed[1].is_empty(),
		"overlap": _overlaps(removed[0], removed[1]),
		"gold": int(players[side].get("gold", 0)) + int(stats[side].gold),
		"steps": int(config.get("steps_remaining", config.get("steps", 0))),
		"stage": int(config.get("stage", 1)), "boss": str(boss.get("id", "")), "skills": skills,
		"damage": roundi(_bounded_damage(_positive_product(float(stats[side].base), _multiplier(stats[side])))),
	}


func _wave_context(groups: Array, removed: Dictionary) -> Dictionary:
	var matched: Dictionary = groups.front() if not groups.is_empty() else {}
	return {
		"groups": groups, "element": int(matched.get("element", -1)),
		"coord": matched.get("origin", removed.keys().front()), "runs": matched.get("runs", []),
		"natural": not groups.is_empty(), "forced": groups.is_empty(),
	}


func _tile_rule_mods(side: int, boards: Array, players: Array, stats: Array, context: Dictionary,
		params: Dictionary, effects: Array, config: Dictionary, wave_factor: float) -> Dictionary:
	var actions := RelicEffects.actions("tile", side, players, context, stats[side].rule_uses, config)
	if context.enhanced:
		actions.append_array(RelicEffects.actions("enhancement", side, players, context, stats[side].rule_uses, config))
	var mods := {"add": 0.0, "multiply": 1.0}
	var ordinary: Array = []
	for action in actions:
		match action.op:
			"tile_add":
				mods.add += float(action.get("amount", 0.0))
			"tile_multiply":
				mods.multiply = _positive_product(float(mods.multiply), float(action.get("amount", 1.0)))
			"enhancement_params":
				var adds: Dictionary = action.get("params_add", {})
				for key in adds:
					params[key] = float(params.get(key, 0.0)) + float(adds[key])
				params.merge(action.get("params", {}), true)
			_:
				ordinary.append(action)
				continue
		if effects.size() <= int(config.max_effects_per_wave):
			effects.append(RelicEffects.marker(action))
	RelicEffects.apply_damage_actions(ordinary, boards, players, stats, effects, config, wave_factor)
	return mods


func _dispatch_effect_rules(events: Array, boards: Array, players: Array, stats: Array, effects: Array,
		config: Dictionary, wave: int, removed: Array) -> void:
	for event: Dictionary in events:
		var side := int(event.get("target", -1))
		if side < 0 or side >= players.size() or event.get("generated_by_relic_rule", false):
			continue
		var trigger: String = event.get("trigger", event.get("kind", ""))
		if trigger not in ["obstacle", "item_used", "enemy_skill"]:
			continue
		var context := _battle_context(side, players, stats, config, wave, removed)
		context.merge(event, true)
		context.broken = int(event.get("remaining", 0)) == 0
		var actions := RelicEffects.actions(trigger, side, players, context, stats[side].rule_uses, config)
		RelicEffects.apply_damage_actions(actions, boards, players, stats, effects, config)


func _dispatch_cross_rules(events: Array, boards: Array, players: Array, stats: Array, effects: Array,
		config: Dictionary, wave: int, removed: Array) -> void:
	var seen := {}
	for event: Dictionary in events:
		if event.source < 0 or event.source == event.target or event.get("generated_by_relic_rule", false):
			continue
		var key := [event.source, event.kind, event.origin, event.relic, event.special]
		if seen.has(key):
			continue
		seen[key] = true
		for side: int in [event.source, event.target]:
			var context := _battle_context(side, players, stats, config, wave, removed)
			context.merge(event, true)
			context.property = event.special
			context.cross_kind = event.kind
			context.direction = "out" if side == event.source else "in"
			var actions := RelicEffects.actions("cross", side, players, context, stats[side].rule_uses, config)
			RelicEffects.apply_damage_actions(actions, boards, players, stats, effects, config)
		if effects.size() > int(config.max_effects_per_wave):
			break


func _no_cells(natural: Array, pending: Array) -> bool:
	return natural[0].cells.is_empty() and natural[1].cells.is_empty() and pending[0].is_empty() and pending[1].is_empty()


func _merge_rule_effects(boards: Array, extra: Array, stats: Array, hits: Array, pending: Array,
		effects: Array, limit: int, result: Dictionary) -> void:
	if extra.is_empty():
		return
	var free := maxi(0, limit - effects.size())
	if extra.size() > free:
		extra.resize(free)
		result.safety_limited = true
	var applied := _apply_board_effects(boards, extra, stats, hits)
	effects.append_array(applied.effects)
	for side in range(2):
		for coord in applied.pending[side]:
			if not pending[side].has(coord):
				pending[side][coord] = []
			pending[side][coord].append_array(applied.pending[side][coord])


func _stats() -> Dictionary:
	return {
		"base": 0.0, "add": 0.0, "multiply": 1.0, "waves": 0, "gold": 0, "uses": {},
		"by_element": [0.0, 0.0, 0.0, 0.0, 0.0], "untyped": 0.0, "infection_count": 0,
		"rule_uses": {}, "extra_steps": 0, "tiles": 0,
	}


func _multiplier(stats: Dictionary) -> float:
	return _positive_product(1.0 + float(stats.add), float(stats.multiply))


func _damage_breakdown(stats: Dictionary, encounter_multiplier: float = 1.0) -> Dictionary:
	var multiplier := _positive_product(_multiplier(stats), encounter_multiplier)
	var raw_total := _positive_product(float(stats.base), multiplier)
	var saturated := not is_finite(raw_total) or raw_total > float(MAX_EXACT_DAMAGE)
	var total := roundi(_bounded_damage(raw_total))
	var blocks: Array = stats.by_element.duplicate()
	blocks.append(stats.untyped)
	if saturated:
		multiplier = _damage_share_multiplier(blocks)
	var parts: Array[int] = []
	var remainders: Array[Dictionary] = []
	var assigned := 0
	for index in range(blocks.size()):
		var raw := _bounded_damage(_positive_product(float(blocks[index]), multiplier))
		var whole := floori(raw)
		assigned += whole
		parts.append(whole)
		remainders.append({"index": index, "fraction": raw - whole})
	# Largest remainder gives the same rounded total as damage without dropping a point to rounding.
	remainders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.index < b.index if a.fraction == b.fraction else a.fraction > b.fraction
	)
	var remaining := total - assigned
	if remaining > 0:
		var rounded_up := mini(remaining, parts.size())
		for spot in range(rounded_up):
			parts[remainders[spot].index] += 1
		parts[remainders.front().index] += remaining - rounded_up
	elif remaining < 0:
		for spot in range(parts.size() - 1, -1, -1):
			var index: int = remainders[spot].index
			var restored := mini(parts[index], -remaining)
			parts[index] -= restored
			remaining += restored
			if remaining == 0:
				break
	var untyped: int = parts.pop_back()
	return {"total": total, "by_element": parts, "untyped": untyped, "saturated": saturated}


func _damage_share_multiplier(blocks: Array) -> float:
	var largest := 0.0
	for block: float in blocks:
		if not is_nan(block):
			largest = maxf(largest, block)
	if largest == 0.0:
		blocks.fill(0.0)
		blocks[-1] = 1.0
		return float(MAX_EXACT_DAMAGE)
	var total := 0.0
	for index in blocks.size():
		var block := float(blocks[index])
		if is_nan(block) or block <= 0.0:
			blocks[index] = 0.0
		elif is_inf(largest):
			blocks[index] = 1.0 if is_inf(block) else 0.0
		else:
			blocks[index] = block / largest
		total += float(blocks[index])
	return float(MAX_EXACT_DAMAGE) / total


static func _positive_product(value: float, multiplier: float) -> float:
	return 0.0 if value <= 0.0 or multiplier <= 0.0 else value * multiplier


static func _bounded_damage(value: float) -> float:
	return minf(value, float(MAX_EXACT_DAMAGE)) if is_finite(value) else float(MAX_EXACT_DAMAGE)


static func _finite_display(value: float) -> float:
	return value if is_finite(value) else float(MAX_EXACT_DAMAGE)


func _dominant(elements: Array) -> int:
	var element := -1
	var largest := 0
	for index in range(elements.size()):
		if int(elements[index]) > largest:
			element = index
			largest = elements[index]
	return element


func _boss_wave_factor(boss: Dictionary, wave_number: int) -> float:
	if boss.get("id") == "delay":
		return maxf(0.0, float(boss.get("first_factor" if wave_number == 1 else "later_factor", 1.0)))
	return 1.0


func _boss_transaction_factor(boss: Dictionary, own: Dictionary, ally: Dictionary) -> float:
	match boss.get("id"):
		"resonance":
			if own.base > 0.0 and ally.base <= 0.0:
				return maxf(0.0, float(boss.get("factor", 1.0)))
		"chaos":
			var elements := 0
			for amount in own.by_element:
				elements += int(amount > 0.0)
			if elements == 1:
				return maxf(0.0, float(boss.get("factor", 1.0)))
	return 1.0


func _snapshots(boards: Array) -> Array:
	return [boards[0].snapshot(), boards[1].snapshot()]


func _natural(boards: Array) -> Array:
	return [boards[0].matches(), boards[1].matches()]


func _merged_cells(natural: Array, pending: Array) -> Array:
	var removed := [natural[0].cells.duplicate(), natural[1].cells.duplicate()]
	for side in range(2):
		removed[side].merge(pending[side])
	return removed


func _keys(by_side: Array) -> Array:
	return [by_side[0].keys(), by_side[1].keys()]


func _forced_events(boards: Array, pending: Array, removed: Array, wave_number: int) -> Array:
	var events := [[], []]
	for side in range(2):
		for coord in pending[side]:
			if not removed[side].has(coord):
				continue
			events[side].append({
				"coord": coord, "element": boards[side].element_at(coord), "shape": "forced",
				"tile_id": int(boards[side].at(coord).get("id", 0)),
				"source": pending[side][coord], "wave": wave_number,
			})
	return events


func _resolve_obstacles(board: Board, side: int, removed: Dictionary, pending: Dictionary, effects: Array, hit: Dictionary) -> void:
	for coord: Vector2i in removed.keys():
		if not board.is_locked(coord):
			continue
		var was_blocked := board.is_blocked(coord)
		var damage := board.hit_obstacle(coord)
		_obstacle_effect(side, coord, damage, pending.get(coord, []), effects)
		hit[coord] = true
		if was_blocked or board.is_locked(coord):
			removed.erase(coord)
	for cleared: Vector2i in removed:
		for offset: Vector2i in Board.NEIGHBORS:
			var coord := cleared + offset
			if board.is_locked(coord) and not hit.has(coord):
				_obstacle_effect(side, cleared, board.hit_obstacle(coord), [], effects)
				hit[coord] = true


func _obstacle_effect(side: int, origin: Vector2i, damage: Dictionary, provenance: Array, effects: Array) -> void:
	if damage.is_empty():
		return
	var source := int(provenance[0].get("source", side)) if not provenance.is_empty() else side
	var effect := _effect(source, side, damage.coord, "obstacle", "")
	effect.merge(damage, true)
	effect.origin = origin
	effects.append(effect)


func _score_tiles(side: int, boards: Array, players: Array, removed: Dictionary, all_stats: Array,
		effects: Array, config: Dictionary, effect_limit: int, boss: Dictionary, last_element: int, wave_factor: float,
		rule_context: Dictionary) -> void:
	if removed.is_empty():
		return
	var player: Dictionary = players[side]
	var stats: Dictionary = all_stats[side]
	var board = boards[side]
	var relics: Array = player.get("relics", [])
	var statuses: bool = board.has_tile_overlays()
	var boss_kind: String = boss.get("id", "")
	stats.waves += 1
	stats.tiles += removed.size()
	if stats.waves >= 2:
		stats.add += float(config.cascade_bonus)
	for coord: Vector2i in removed:
		var tile: Dictionary = board.at(coord)
		var element: int = tile.element
		var property: String = tile.special
		var intrinsically_enhanced := not property.is_empty()
		var base_damage := float(tile.value)
		if statuses:
			var overlays: Dictionary = board.overlay_at(coord)
			if overlays.has("curse"):
				base_damage = maxf(0.0, base_damage - float(overlays.curse.get("amount", 0.0)))
			if overlays.has("seal"):
				property = ""
		if (boss_kind == "enhanced_ban" and intrinsically_enhanced) or (boss_kind == "basic_ban" and not intrinsically_enhanced):
			base_damage *= maxf(0.0, float(boss.get("factor", 1.0)))
		var value := base_damage
		var original_params := _property_params(tile, property, config)
		var enhancement := _augment_enhancement(original_params, property, element, relics, config)
		var params: Dictionary = enhancement.params
		for relic_id: String in relics:
			var relic: Dictionary = Data.relic(relic_id, config)
			if relic.get("trigger") != "tile" or not _tile_matches(relic.condition, element, property) or not _use(relic_id, relic, stats):
				continue
			match relic.effect:
				"tile_bonus":
					value += float(relic.amount)
				"add":
					stats.add += float(relic.amount)
				"multiply":
					stats.multiply = _positive_product(float(stats.multiply), float(relic.amount))
		var rule_multiplier := 1.0
		if rule_context.active:
			var context := _battle_context(side, players, all_stats, config, int(rule_context.wave), rule_context.removed)
			context.merge({
				"coord": coord, "element": element, "property": property, "enhanced": not property.is_empty(),
				"weakness": element == Data.counter_for(int(player.get("monster", -1)), config),
				"forced": rule_context.pending.has(coord), "natural": rule_context.natural.has(coord),
				"tile_damage": base_damage,
			}, true)
			var mods := _tile_rule_mods(side, boards, players, all_stats, context, params, effects, config, wave_factor)
			value += float(mods.add)
			rule_multiplier = float(mods.multiply)
		match property:
			"sharp":
				value += float(params.get("damage_bonus", 0))
			"echo":
				value += base_damage * clampi(int(params.get("repeats", 0)), 0, 16)
		value = _positive_product(value + float(enhancement.damage_bonus), float(enhancement.damage_multiplier))
		value = _positive_product(value, rule_multiplier)
		value = _positive_product(value, _element_multiplier(element, int(player.get("monster", -1)), config))
		if (boss_kind == "element_wall" and element == int(boss.get("element", -1))) or (boss_kind == "adaptive" and element == last_element):
			value = _positive_product(value, float(boss.get("factor", 1.0)))
		value = _positive_product(value, wave_factor)
		stats.base += value
		stats.by_element[element] += value
		if property == "gold":
			stats.gold += maxi(0, int(params.get("gold", 0)))
		if not property.is_empty() and effects.size() <= effect_limit:
			_collect_enhancement(side, boards, coord, tile, params, original_params, effects, effect_limit, base_damage)


static func _tile_matches(condition: Dictionary, element: int, property: String) -> bool:
	if condition.has("element") and int(condition.element) != element:
		return false
	if condition.has("property") and str(condition.property) != property:
		return false
	return not condition.get("enhanced", false) or not property.is_empty()


static func _property_params(tile: Dictionary, property: String, config: Dictionary) -> Dictionary:
	var definition: Dictionary = Data.specials(config).get(property, {})
	var params: Dictionary = definition.get("params", {}).duplicate()
	if property == "mirror":
		params.element = int(config.mirror_element)
	if property == "gold" and int(config.get("gold_tile_reward", -1)) >= 0:
		params.gold = int(config.gold_tile_reward)
	var configured: Dictionary = config.get("enhancement_params", {})
	params.merge(configured.get(property, {}), true)
	params.merge(tile.get("params", {}), true)
	return params


static func _augment_enhancement(original: Dictionary, property: String, element: int, relics: Array, config: Dictionary) -> Dictionary:
	var result := {"params": original.duplicate(), "damage_bonus": 0.0, "damage_multiplier": 1.0}
	for relic_id in relics:
		for rule in Data.enhancement_relic_effects(str(relic_id), config):
			if not _tile_matches(rule, element, property):
				continue
			var adds: Dictionary = rule.get("params_add", {})
			for key in adds:
				result.params[key] = float(result.params.get(key, 0.0)) + float(adds[key])
			result.params.merge(rule.get("params_override", {}), true)
			result.damage_bonus += float(rule.get("damage_bonus", 0.0))
			result.damage_multiplier = _positive_product(float(result.damage_multiplier), float(rule.get("damage_multiplier", 1.0)))
	return result


static func _element_multiplier(element: int, monster: int, config: Dictionary) -> float:
	if element == Data.counter_for(monster, config):
		return maxf(0.0, float(config.counter_multiplier))
	var resistance: Dictionary = config.get("element_resistances", {})
	var resisted: Array = resistance.get(monster, resistance.get(str(monster), []))
	return maxf(0.0, float(config.resistance_multiplier)) if element in resisted else 1.0


func _collect_enhancement(side: int, boards: Array, origin: Vector2i, tile: Dictionary, params: Dictionary,
		original_params: Dictionary, effects: Array, effect_limit: int, base_damage: float) -> void:
	var property: String = tile.special
	if property.is_empty():
		return
	var target := 1 - side if params.get("target", "self") == "ally" else side
	var effect := _effect(side, target, origin, property, "", int(tile.element), property)
	effect.tile_id = int(tile.get("id", 0))
	match property:
		"gold":
			effect.amount = maxi(0, int(params.get("gold", 0)))
		"sharp":
			effect.amount = int(params.get("damage_bonus", 0))
		"echo":
			effect.amount = roundi(_bounded_damage(base_damage * clampi(int(params.get("repeats", 0)), 0, 16)))
		"twin":
			effect.kind = "force"
		"mirror":
			effect.kind = "dye"
			effect.element = int(params.get("element", Data.Element.WATER))
		"bomb", "growth", "infection":
			_collect_area_effects(boards[target], effect, params, original_params, effects, effect_limit)
			return
		_:
			return
	effects.append(effect)


func _collect_area_effects(board: RefCounted, effect: Dictionary, params: Dictionary, original_params: Dictionary,
		effects: Array, effect_limit: int) -> void:
	var radius := clampi(int(params.get("radius", 0)), 0, board.size - 1)
	var diagonal := bool(params.get("include_diagonal", false))
	var origin: Vector2i = effect.origin
	var property: String = effect.special
	for coord in _neighbors(board, origin, radius, diagonal):
		if effects.size() > effect_limit:
			break
		var entry := effect.duplicate()
		entry.coord = coord
		match property:
			"bomb":
				entry.kind = "force"
			"growth":
				entry.amount = maxi(0, int(params.get("damage_bonus", 0)))
			"infection":
				entry.target_limit = maxi(0, int(params.get("target_limit", 0)))
				entry.turn_limit = maxi(0, int(params.get("turn_limit", 0)))
				entry.target_element = int(params.get("target_element", -1))
				entry.copy_params = original_params
		effects.append(entry)


func _neighbors(board: RefCounted, origin: Vector2i, radius: int, diagonal: bool) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var coord := origin + Vector2i(dx, dy)
			if coord != origin and board.contains(coord) and (diagonal or absi(dx) + absi(dy) <= radius):
				cells.append(coord)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var first := (a - origin).abs()
		var second := (b - origin).abs()
		var first_distance := first.x + first.y
		var second_distance := second.x + second.y
		return Board._row_order(a, b) if first_distance == second_distance else first_distance < second_distance
	)
	return cells


func _apply_relics(side: int, boards: Array, players: Array, matches: Array, removed: Array, stats: Dictionary,
		effects: Array, wave_number: int, config: Dictionary, wave_factor: float) -> void:
	var player: Dictionary = players[side]
	for relic_id: String in player.get("relics", []):
		var relic: Dictionary = Data.relic(relic_id, config)
		if relic.get("trigger") != "wave":
			continue
		var condition: Dictionary = relic.condition
		var group := _select_group(matches[side], condition)
		if (condition.has("run_exact") or condition.has("run_min")) and group.is_empty():
			continue
		if condition.has("own_wave_min") and (removed[side].is_empty() or stats.waves < condition.own_wave_min):
			continue
		if condition.has("first_both_natural") and (wave_number != 1 or matches[0].is_empty() or matches[1].is_empty()):
			continue
		if condition.has("overlap") and not _overlaps(removed[0], removed[1]):
			continue
		if not _use(relic_id, relic, stats):
			continue

		var amount: Variant = config.get(relic.get("config_key", ""), relic.amount)
		var target := 1 - side if relic.target == "ally" else side
		var origin: Vector2i = group.get("origin", NO_COORD)
		match relic.effect:
			"add":
				stats.add += float(amount)
			"multiply":
				stats.multiply = _positive_product(float(stats.multiply), float(amount))
			"base":
				stats.base += float(amount) * wave_factor
				stats.untyped += float(amount) * wave_factor
			"charge":
				if condition.get("charge_on_ally_only", false) and wave_number == 1 and removed[side].is_empty() and not removed[1 - side].is_empty():
					player.charge = true
					effects.append(_effect(side, side, NO_COORD, "charge", relic_id))
				if player.get("charge", false) and not removed[side].is_empty():
					stats.base += float(amount) * wave_factor
					stats.untyped += float(amount) * wave_factor
					player.charge = false
					effects.append(_effect(side, side, NO_COORD, "release", relic_id))
			"dye":
				effects.append(_relic_board_effect(boards, side, target, origin, "dye", relic_id, int(amount)))
			"dye_counter":
				var counter := Data.counter_for(int(players[target].get("monster", -1)), config)
				if counter >= 0:
					effects.append(_relic_board_effect(boards, side, target, origin, "dye", relic_id, counter))
			"stamp":
				var effect := _relic_board_effect(boards, side, target, origin, "stamp", relic_id, -1, str(amount))
				effect.params = relic.get("params", {})
				effects.append(effect)
			"growth":
				var effect := _relic_board_effect(boards, side, target, origin, "growth", relic_id)
				effect.amount = maxi(0, int(amount))
				effects.append(effect)


func _select_group(groups: Array, condition: Dictionary) -> Dictionary:
	for group in groups:
		if condition.has("element") and group.element != condition.element:
			continue
		if condition.has("run_exact") and condition.run_exact not in group.runs:
			continue
		if condition.has("run_min") and group.runs.max() < condition.run_min:
			continue
		return group
	return {}


func _use(relic_id: String, relic: Dictionary, stats: Dictionary) -> bool:
	var used := int(stats.uses.get(relic_id, 0))
	if relic.limit > 0 and used >= relic.limit:
		return false
	stats.uses[relic_id] = used + 1
	return true


func _overlaps(first: Dictionary, second: Dictionary) -> bool:
	for coord in first:
		if second.has(coord):
			return true
	return false


func _effect(source: int, target: int, coord: Vector2i, kind: String, relic: String,
		element: int = -1, special: String = "") -> Dictionary:
	return {
		"source": source, "target": target, "coord": coord, "origin": coord, "kind": kind,
		"relic": relic, "element": element, "special": special,
	}


func _relic_board_effect(boards: Array, side: int, target: int, origin: Vector2i, kind: String,
		relic_id: String, element: int = -1, special: String = "") -> Dictionary:
	var effect := _effect(side, target, origin, kind, relic_id, element, special)
	if boards[side].contains(origin):
		effect.tile_id = int(boards[side].at(origin).get("id", 0))
	return effect


func _apply_board_effects(boards: Array, effects: Array, stats: Array, obstacle_hits: Array) -> Dictionary:
	var pending := [{}, {}]
	var applied: Array = []
	var infected_by_source := {}
	for effect in effects:
		if effect.kind in ["gold", "sharp", "echo", "charge", "release", "obstacle", "relic_proc"]:
			applied.append(effect)
			continue
		var board = boards[effect.target]
		var coord: Vector2i = effect.coord
		if not board.contains(coord):
			continue
		if effect.kind not in ["force", "obstacle_hit", "cleanse"] and board.is_blocked(coord):
			continue
		var tile: Dictionary = board.at(coord)
		effect.target_tile_id = int(tile.get("id", 0))
		match effect.kind:
			"force":
				if not pending[effect.target].has(coord):
					pending[effect.target][coord] = []
				pending[effect.target][coord].append(effect)
			"dye":
				# Value and special property remain attached to the dyed tile.
				if effect.get("generated_by_relic_rule", false) and tile.element == effect.element:
					continue
				tile.element = clampi(int(effect.element), 0, Data.ELEMENTS.size() - 1)
			"stamp":
				if effect.get("generated_by_relic_rule", false) and not effect.get("overwrite", false) and not str(tile.special).is_empty():
					continue
				board.set_enhancement(tile, effect.special, effect.get("params", {}))
			"growth":
				Board.add_damage(tile, effect.amount)
			"obstacle_hit":
				if obstacle_hits[effect.target].has(coord):
					continue
				var damage: Dictionary = board.hit_obstacle(coord, maxi(0, int(effect.amount)))
				if damage.is_empty():
					continue
				obstacle_hits[effect.target][coord] = true
				effect.merge(damage, true)
				effect.kind = "obstacle"
			"cleanse":
				var cleared := false
				for id: String in board.overlay_at(coord):
					if effect.special.is_empty() or effect.special == id:
						cleared = board.remove_overlay(coord, id) or cleared
				if not cleared:
					continue
			"infection":
				var source := Vector2i(effect.source, int(effect.origin.y) * board.size + int(effect.origin.x))
				var used := int(infected_by_source.get(source, 0))
				if used >= int(effect.target_limit) or stats[effect.source].infection_count >= int(effect.turn_limit):
					continue
				if not str(tile.special).is_empty() or (effect.target_element >= 0 and tile.element != effect.target_element):
					continue
				board.set_enhancement(tile, effect.special, effect.copy_params)
				infected_by_source[source] = used + 1
				stats[effect.source].infection_count += 1
		applied.append(effect)
	return {"pending": pending, "effects": applied}


static func cross_fixture() -> Dictionary:
	var boards := [Board.new(10, 520, 1), Board.new(10, 1314, 2)]
	var players := [
		{"relics": ["fire_water"], "monster": Data.Element.METAL, "charge": false},
		{"relics": ["water_echo"], "monster": Data.Element.FIRE, "charge": false},
	]
	for side in range(2):
		var board = boards[side]
		board.configure([], 10, {"special_chances": {}})
		for y in range(board.size):
			for x in range(board.size):
				board.tiles.append(board.make_tile((x + 2 * y + side) % 5))
	var a := Vector2i(4, 5)
	var b := Vector2i(4, 6)
	var a_fire := [Vector2i(3, 5), Vector2i(5, 5), Vector2i(6, 5),
		Vector2i(4, 4), Vector2i(5, 4), b]
	for coord in a_fire:
		boards[0].at(coord).element = Data.Element.FIRE
	boards[0].at(a).element = Data.Element.METAL
	boards[0].at(Vector2i(3, 4)).element = Data.Element.WOOD
	boards[1].at(Vector2i(3, 5)).element = Data.Element.EARTH
	boards[1].at(Vector2i(5, 5)).element = Data.Element.WATER
	boards[1].at(Vector2i(6, 5)).element = Data.Element.WOOD
	boards[1].at(b).element = Data.Element.WATER
	var config := {
		"cascade_bonus": 0.5, "counter_multiplier": 1.5, "water_echo_element": Data.Element.FIRE,
		"wave_cap": 48, "max_effects_per_wave": 200,
	}
	return {"boards": boards, "players": players, "a": a, "b": b, "config": config}


static func enhancement_fixture() -> Dictionary:
	var fixture := cross_fixture()
	fixture.players[0].relics.clear()
	fixture.players[1].relics.clear()
	var relay := Vector2i(3, 5)
	fixture.boards[0].set_enhancement(fixture.boards[0].at(relay), "mirror")
	fixture.boards[1].set_enhancement(fixture.boards[1].at(relay), "mirror", {"element": Data.Element.FIRE})
	fixture.boards[0].set_enhancement(fixture.boards[0].at(Vector2i(3, 4)), "sharp")
	return fixture
