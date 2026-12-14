extends "res://tests/ui_smoke.gd"

const Resolver = preload("res://scripts/core/resolver.gd")
const OfficialArt = preload("res://assets/art_v1/art_library.tres")

var _authority_waves: Dictionary = {}


func _run() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	root.size = Vector2i(1360, 850)
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.get_node("GameSession")
	main.options.skip = false
	main.options.rate = 1.0
	main.options.reduced = false
	main._presentation_preferences_changed()
	session.state_changed.connect(_remember_wave)
	await _four_run()
	await _five_run()
	print("PHASE8 ENHANCEMENT ART %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(int(failures > 0))


func _four_run() -> void:
	var fixture: Dictionary = _prepare(4)
	if fixture.is_empty():
		return
	var initial_gold: int = session.players[0].gold
	await _swap(0, fixture.a, fixture.b, true)
	var seen: Dictionary = await _watch("phase8-currency-growth", "gold")
	var first: Dictionary = _authority_waves.get(1, {})
	if first.is_empty():
		_check(false, "native four-run enters the production wave pipeline")
		return
	_check(_natural_run(first, 4) and first.removed[0].size() == 4,
		"native drag produces an authoritative natural four-run")
	_check(_has_effects(first, ["sharp", "growth", "gold", "echo"]),
		"sharp, growth, gold, and echo genuinely resolve")
	var gold_event := _event(first, "gold")
	_check(not gold_event.is_empty() and first.gold[0] == gold_event.get("amount", 0)
		and session.players[0].gold - initial_gold == first.gold[0],
		"gold label corresponds to actual credit in the player's purse")
	var growth_event := _event(first, "growth")
	_check(_verified_growth(first, growth_event), "growth raises the actual target tile damage and retains its ID")
	_check(seen.has("gold") and seen.has("growth_amount"), "native gold-to-purse and growth amount presentation both appear")
	_check(seen.has("sharp") and seen.has("echo") and seen.has("growth"), "official sharp, echo, and growth sprites play")
	_check(session.stage_moves == 1 and session.steps == 7 and _matches_authority(), "four-run spends one shared step and the displayed boards settle to authority")


func _five_run() -> void:
	var fixture: Dictionary = _prepare(5)
	if fixture.is_empty():
		return
	await _swap(0, fixture.a, fixture.b, true)
	var seen: Dictionary = await _watch("phase8-enhancement-blast", "blast")
	var first: Dictionary = _authority_waves.get(1, {})
	if first.is_empty():
		_check(false, "native five-run enters the production wave pipeline")
		return
	_check(_natural_run(first, 5) and first.removed[0].size() == 5,
		"native drag produces an authoritative natural five-run")
	_check(_has_effects(first, ["bomb", "twin", "mirror", "infection"]),
		"blast, twin, mirror, and infection genuinely resolve")
	var next: Dictionary = _authority_waves.get(2, {})
	var bomb := _event(first, "bomb")
	var twin := _event(first, "twin")
	_check(not next.is_empty() and bomb.get("target") == 0 and twin.get("target") == 1
		and next.removed[0].has(bomb.get("coord")) and next.removed[1].has(twin.get("coord")),
		"blast and twin mark real removals on the next wave and its actual two boards")
	var mirror := _event(first, "mirror")
	var infection := _event(first, "infection")
	_check(_verified_mutation(first, mirror, "element", Data.Element.EARTH)
		and _verified_mutation(first, infection, "special", "infection"),
		"mirror and infection retain the IDs of the real tile targets")
	_check(seen.blast_frames.size() == 8 and seen.has("twin") and seen.has("mirror") and seen.has("infection"),
		"all eight blast frames and the actual twin, mirror, and infection sprites play")
	_check(session.stage_moves == 1 and session.steps == 7 and _matches_authority(), "five-run spends one shared step and the displayed boards settle to authority")


func _prepare(size: int) -> Dictionary:
	_authority_waves.clear()
	var setup := {"seed": 7781 + size, "steps": 8, "sides": [
		{"enemy": Data.Element.METAL, "hp": 100000},
		{"enemy": Data.Element.FIRE, "hp": 100000},
	]}
	if not session.start_lab(setup):
		_check(false, "starts a native lab battle for the %d-run" % size)
		return {}
	var fixture := Resolver.cross_fixture()
	session.boards = fixture.boards
	var board: RefCounted = fixture.boards[0]
	var properties: Dictionary
	if size == 4:
		properties = {Vector2i(3, 5): "sharp", fixture.b: "growth", Vector2i(5, 5): "gold", Vector2i(6, 5): "echo"}
	else:
		board.at(Vector2i(2, 5)).element = Data.Element.FIRE
		properties = {Vector2i(2, 5): "bomb", fixture.b: "twin", Vector2i(5, 5): "mirror", Vector2i(6, 5): "infection"}
	for cell: Vector2i in properties:
		var property: String = properties[cell]
		var params := {"radius": 1, "include_diagonal": false, "damage_bonus": 7} if property == "growth" else {}
		if property == "mirror":
			params.element = Data.Element.EARTH
		board.set_enhancement(board.at(cell), property, params)
	_check(board.matches().cells.is_empty() and fixture.boards[1].matches().cells.is_empty(), "the %d-run starts from stable boards" % size)
	session._shown_boards = session._capture_boards()
	session._publish()
	var badges := true
	for cell: Vector2i in properties:
		var tile: Button = main.boards[0].tiles[board.index_of(cell)]
		badges = badges and tile.badge_icon.texture == OfficialArt.enhancements[properties[cell]]
	_check(badges, "the four source tiles display their correct authored badges")
	return fixture


func _watch(photo: String, shot_key: String) -> Dictionary:
	var played_frames := {}
	var seen := {"blast_frames": played_frames}
	var deadline := Time.get_ticks_msec() + 9000
	var pictured := false
	while session.locked and Time.get_ticks_msec() < deadline:
		for actor: Node in main.battle_effects.actors.get_children():
			if actor is AnimatedSprite2D and actor.sprite_frames == OfficialArt.blast_frames:
				if not seen.has("blast"):
					seen.blast = true
					played_frames[actor.frame] = true
					actor.frame_changed.connect(func() -> void: played_frames[actor.frame] = true)
			elif actor is Sprite2D:
				for id: String in ["sharp", "growth", "gold", "twin", "mirror", "echo", "infection"]:
					if actor.texture == OfficialArt.enhancement_fx.get(id):
						seen[id] = true
			elif actor is Label and actor.text == "+7":
				seen.growth_amount = true
		if seen.get(shot_key, false) and not pictured:
			pictured = true
			await _shot(photo)
		await process_frame
	_check(not session.locked, "the native input lock releases after staged feedback")
	return seen


func _remember_wave(snapshot: Dictionary) -> void:
	if not snapshot.wave.is_empty() and not _authority_waves.has(snapshot.wave.index):
		_authority_waves[snapshot.wave.index] = snapshot.wave.duplicate(true)


func _natural_run(wave: Dictionary, length: int) -> bool:
	return wave.matches[0].any(func(group: Dictionary) -> bool:
		return group.source == "natural" and group.runs.has(length)
	)


func _has_effects(wave: Dictionary, properties: Array) -> bool:
	return properties.all(func(id: String) -> bool: return not _event(wave, id).is_empty())


func _event(wave: Dictionary, id: String) -> Dictionary:
	for event: Dictionary in wave.effects:
		if event.get("special") == id:
			return event
	return {}


func _verified_growth(wave: Dictionary, effect: Dictionary) -> bool:
	if effect.is_empty():
		return false
	var slot: int = session.boards[effect.target].index_of(effect.coord)
	var before: Dictionary = wave.after_drop[effect.target][slot]
	var after: Dictionary = wave.boards[effect.target][slot]
	return effect.amount == 7 and after.id == before.id and after.value == before.value + effect.amount


func _verified_mutation(wave: Dictionary, effect: Dictionary, key: String, value: Variant) -> bool:
	if effect.is_empty():
		return false
	var slot: int = session.boards[effect.target].index_of(effect.coord)
	var before: Dictionary = wave.after_drop[effect.target][slot]
	var after: Dictionary = wave.boards[effect.target][slot]
	return after.id == before.id and before[key] != value and after[key] == value


func _matches_authority() -> bool:
	var snapshot: Dictionary = session.snapshot()
	return main.boards[0].rendered_cells == snapshot.players[0].board and main.boards[1].rendered_cells == snapshot.players[1].board
