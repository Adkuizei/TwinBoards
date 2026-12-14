class_name TwinGameSession
extends Node

signal state_changed(state: Dictionary)
signal request_rejected(player: int, reason: String)

const Board = preload("res://scripts/core/board_model.gd")
const Resolver = preload("res://scripts/core/resolver.gd")
const Data = preload("res://scripts/core/game_data.gd")
const GameConfig = preload("res://scripts/data/game_configuration.gd")
const Campaign = preload("res://scripts/core/campaign_data.gd")
const Encounters = preload("res://scripts/core/encounter_rules.gd")
const ItemRules = preload("res://scripts/core/item_rules.gd")
const RelicEffects = preload("res://scripts/core/relic_effects.gd")
const LabSetup = preload("res://scripts/core/lab_setup.gd")
const TurnMetrics = preload("res://scripts/core/turn_metrics.gd")
const OPENING_RELICS := ["metal_stamp", "triad", "water_echo", "twin_stamp", "element_aid"]
const MAX_OPENING_CHOICES := 3
const MAX_TOTAL_DAMAGE := 9223372036854775807

@export var game_configuration: GameConfig = Data.DEFAULT_CONFIG
@export var balance_overrides: Dictionary = {}
@export_range(0.0, 1.0, 0.01) var swap_time := 0.16
@export_range(0.0, 2.0, 0.01) var wave_time := 0.40
## Optional client-facing cadence. The transaction is fully resolved before playback.
var presentation_interval: Callable

var phase := "menu"
var phase_id := 0
var move_id := 0
var revision := 0
var locked := false
var game_seed := 0
var stage := 1
var run_mode := "quick"
var stage_moves := 0
var base_steps := 0
var bonus_steps := 0
var steps: int:
	get:
		return base_steps + bonus_steps
	set(value):
		base_steps = maxi(0, value - bonus_steps)
var players: Array[Dictionary] = []
var boards: Array = []
var config: Dictionary = {}

var _route_random := RandomNumberGenerator.new()
var _shop_random: Array[RandomNumberGenerator] = []
var _stock_serial := 0
var _inventory_serial := 0
var _event_serial := 0
var _catalog_ui: Dictionary = {}
var _relic_events: Array[Dictionary] = []
var _next_bonus_steps := 0
var _campaign_stages: Array = []
var _pending_routes: Array = []
var _boss: Dictionary = {}
var _previous_elements := [-1, -1]
var _board_events: Array = []
var _shown_boards: Array = []
var _wave: Dictionary = {}
var _recent := ""
var _active_player := -1
var _training: Dictionary = {}
var _lab_spec: Dictionary = {}
var _lab_bosses: Array[Dictionary] = []
var _lab_metrics: Dictionary = {}
var _last_swap: Dictionary = {}
var _turn_delta := [0, 0]
var _turn_damage_by_element := [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]]


func start(seed_value: int = 0, mode: String = "quick") -> void:
	if not _can_start():
		return
	run_mode = "campaign" if mode == "campaign" else "quick"
	_initialize(seed_value)
	_open_routes()


func start_training(variant: String = "relic") -> void:
	if not _can_start():
		return
	var enhanced := variant == "enhancement"
	var fixture: Dictionary = Resolver.enhancement_fixture() if enhanced else Resolver.cross_fixture()
	run_mode = "quick"
	_initialize(3101)
	config.merge(fixture.get("config", {}), true)
	boards = fixture.boards
	config.board_size = boards[0].size
	config.targets = [int(fixture.get("max_hp", 100))]
	steps = int(config.steps)
	for i in 2:
		var fixture_player: Dictionary = fixture.players[i]
		var loadout: Array = fixture_player.relics.duplicate()
		players[i].inventory = loadout.duplicate()
		loadout.resize(int(config.relic_slots))
		for slot in loadout.size():
			if loadout[slot] == null:
				loadout[slot] = ""
		players[i].relics = loadout
		players[i].monster = int(fixture_player.monster)
		players[i].max_hp = int(config.targets[0])
		players[i].charge = fixture_player.get("charge", false)
		players[i].pool = boards[i].pool_snapshot()
	_training = {"from": fixture.a, "to": fixture.b, "variant": "enhancement" if enhanced else "relic"}
	_shown_boards = _capture_boards()
	_recent = "连锁演示 · 在任一棋盘交换高亮的两格。"
	_change_phase("playing")
	_publish()


func lab_validation_errors(spec: Dictionary) -> PackedStringArray:
	var errors := configuration_errors()
	if not OS.is_debug_build() or multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		errors.append("构筑实验室仅在本地调试版本开放。")
	if errors.is_empty():
		return LabSetup.validation_errors(spec, _runtime_config("campaign"))
	return errors


func start_lab(spec: Dictionary) -> bool:
	var errors := lab_validation_errors(spec)
	if not errors.is_empty():
		return _reject(0, "\n".join(errors))
	var setup := spec.duplicate(true)
	run_mode = "campaign"
	_initialize(int(setup.seed), false)
	_lab_spec = setup
	_lab_metrics = {"turns": 0, "peak_damage": [0, 0], "longest_chain": 0, "cross_triggers": 0,
		"battle_gold": [0, 0], "damage_gap": 0, "capped_turns": 0, "limited_turns": 0,
		"saturated_turns": 0, "last": {}}
	for side in 2:
		var loadout: Dictionary = setup.sides[side]
		var player := players[side]
		_lab_bosses.append(Campaign.boss(loadout.get("boss", ""), game_seed, 0, config))
		player.monster = loadout.enemy
		player.max_hp = loadout.hp
		player.gold = loadout.get("gold", player.gold)
		for skill: String in loadout.get("skills", []):
			player.enemy_skills.append(Campaign.skill(skill, config))
		var relics: Array = loadout.get("relics", [])
		for slot in relics.size():
			player.relics[slot] = relics[slot]
			player.inventory.append(relics[slot])
		for id: String in loadout.get("imprints", []):
			player.pool_upgrades.append(Data.pool_upgrade(id, config))
		for id: String in loadout.get("items", []):
			_put_item(player, id, 0)
	base_steps = Encounters.max_steps(int(setup.steps), _lab_bosses)
	_open_boards()
	return true


func reset() -> void:
	_invalidate_move()
	players.clear()
	boards.clear()
	_training.clear()
	_shown_boards.clear()
	_clear_encounter()
	run_mode = "quick"
	_recent = ""
	_change_phase("menu")
	_publish()


func wait_for_partner(mode: String = "quick") -> void:
	_invalidate_move()
	players.clear()
	boards.clear()
	_shown_boards.clear()
	_training.clear()
	_clear_encounter()
	run_mode = "campaign" if mode == "campaign" else "quick"
	_recent = "正在等待队友加入。"
	_change_phase("waiting")
	_publish()


func mark_disconnected(reason: String) -> void:
	_invalidate_move()
	_recent = reason
	_change_phase("disconnected")
	_publish()


func submit(player: int, action: String, payload: Dictionary = {}) -> bool:
	if player < 0 or player >= players.size():
		return _reject(player, "当前无法操作。")
	if action in ["buy","sell","move_item","equip","unequip","refresh","ready"] and payload.has("serial") and payload.serial != players[player].get("trade_serial",0):
		return _reject(player,"商品已更新，请重新选择。")
	match action:
		"move_item":
			return _move_item(player,payload)
		"route":
			return _choose_route(player, payload.get("index"))
		"opening_relic":
			return _choose_opening_relic(player, payload.get("id"))
		"swap":
			return _make_swap(player, payload.get("from"), payload.get("to"))
		"buy":
			return _buy(player, payload.get("index"), payload.get("offer_id"), payload.get("stock_token"), payload.get("expected_price"), payload.get("destination",-2))
		"sell":
			return _sell(player, payload)
		"use_item":
			return _use_item(player, payload)
		"equip":
			return _equip(player, payload.get("id"), payload.get("slot"),payload.get("exchange")==true)
		"unequip":
			return _equip(player, "", payload.get("slot"))
		"refresh":
			return _refresh(player, payload.get("expected_price"))
		"ready":
			return _ready_for_next(player)
		"restart":
			if phase in ["won", "lost"] and not locked:
				if not _lab_spec.is_empty():
					return start_lab(_lab_spec)
				elif _training.is_empty():
					start(0, run_mode)
				else:
					start_training(_training.variant)
				return true
	return _reject(player, "当前阶段无法执行这个操作。")


func snapshot(viewer: int = -1, observe_both: bool = true) -> Dictionary:
	var public_players: Array[Dictionary] = []
	for i in players.size():
		var player := players[i].duplicate(true)
		for field in ["relic_stage_uses", "relic_run_uses", "relic_pool_mods"]:
			player.erase(field)
		# Read-only build projection. Never export a hidden pool or tile coordinates.
		if (viewer < 0 or viewer == i) and not player.pool.is_empty():
			var projection: Dictionary = boards[i].pool_snapshot() if phase == "playing" and not locked and i < boards.size() else player.pool.duplicate(true)
			for row in projection.get("elements", []):
				row.factor = Resolver._element_multiplier(row.element, player.monster, config)
			projection.growth = players[i].get("relic_pool_mods", []).duplicate(true)
			player.build = projection
		player.element = player.monster
		player.monster_name = _monster_catalog()[player.monster].name if player.monster >= 0 else ""
		if not _wave.is_empty():
			_apply_damage(player, int(_wave.damage[i]), _wave.damage_by_element[i], int(_wave.untyped[i]))
			player.gold += int(_wave.gold[i])
		player.remaining_hp = maxi(0, int(player.max_hp) - int(player.damage))
		player.defeated = player.max_hp > 0 and player.remaining_hp == 0
		player.interest = _interest(int(player.gold)) if run_mode == "campaign" else 0
		player.interest_preview = player.interest
		player.refresh_price = _refresh_price(i) if phase == "shop" else int(config.refresh_cost)
		for skill in player.enemy_skills:
			var cadence := int(skill.every)
			skill.next_in = cadence - stage_moves % cadence if cadence > 0 else 0
		# Compatibility for consumers of the original demo snapshot.
		player.score = player.damage
		player.target = player.max_hp
		player.remaining = player.remaining_hp
		var share_board := observe_both or i == viewer or viewer < 0
		player.board = _shown_boards[i].duplicate(true) if share_board and _shown_boards.size() == 2 else []
		if viewer >= 0 and i != viewer:
			player.offers = []
			player.inventory = []
			player.pool = {}
			player.consumables = []
			player.relic_sales = {}
		public_players.append(player)
	var current_wave := _wave.duplicate(true)
	var public_board_events := _board_events.duplicate(true)
	var public_relic_events := _relic_events.duplicate(true)
	if not current_wave.is_empty():
		current_wave.removed_counts = [current_wave.removed[0].size(), current_wave.removed[1].size()]
		current_wave.untyped_damage = current_wave.untyped
	if viewer >= 0 and not observe_both:
		_hide_remote_effect_cells(public_board_events, viewer)
		_hide_remote_effect_cells(public_relic_events, viewer)
		if not current_wave.is_empty():
			for key in ["before", "after_drop", "boards", "matches", "removed", "drops", "forced"]:
				if current_wave.has(key) and current_wave[key] is Array and current_wave[key].size() == 2:
					current_wave[key][1 - viewer] = []
			_hide_remote_effect_cells(current_wave.effects, viewer)
	var active_config := config if not config.is_empty() else Data.DEFAULTS
	return {
		"phase": phase, "phase_id": phase_id, "move_id": move_id, "revision": revision,
		"stage": stage, "stage_count": _stage_count(active_config), "steps": steps, "run_mode": run_mode,
		"chapter": _chapter(stage), "chapter_stage": posmod(stage - 1, 4) + 1,
		"base_steps": base_steps, "bonus_steps": bonus_steps, "stage_moves": stage_moves,
		"boss": _boss.duplicate(true), "upcoming_boss": _upcoming_boss(),
		"board_events": public_board_events, "board_event_id": _event_serial,
		"shared_locked": _shared_lock_snapshot(), "previous_elements": _previous_elements.duplicate(),
		"consumable_slots": int(active_config.get("consumable_slots", 3)) if run_mode == "campaign" else 0,
		"opening_relic_selection": phase == "route" and stage == 1 and not players[0].opening_options.is_empty(),
		"locked": locked, "seed": game_seed if observe_both or viewer < 0 else 0, "players": public_players,
		"size": int(active_config.board_size), "board_size": int(active_config.board_size),
		"counter_multiplier": float(active_config.counter_multiplier),
		"resistance_multiplier": float(active_config.resistance_multiplier),
		"element_resistances": active_config.element_resistances.duplicate(true),
		"relic_slots": int(active_config.relic_slots), "refresh_cost": int(active_config.refresh_cost),
		"wave": current_wave, "recent": _recent, "active_player": _active_player,
		"training": _training.duplicate(), "swap": _last_swap.duplicate(),
		"turn_delta": _turn_delta.duplicate(), "viewer": viewer, "observe_both": observe_both,
		"turn_damage_by_element": _turn_damage_by_element.duplicate(true),
		"catalog_ui": _catalog_ui.duplicate(true), "relic_events": public_relic_events,
		"lab": not _lab_spec.is_empty(), "lab_bosses": _lab_bosses.duplicate(true),
		"lab_metrics": _lab_metrics.duplicate(true),
	}


static func _hide_remote_effect_cells(events: Array, viewer: int) -> void:
	for event: Dictionary in events:
		var target: int = event.get("target", -1)
		var source: int = event.get("source", -1)
		if source == 1 - viewer or (source < 0 and target == 1 - viewer):
			if event.has("origin"):
				event.origin = Vector2i(-1, -1)
			for field in ["tile_id", "copy_params"]:
				event.erase(field)
		if target == 1 - viewer:
			if event.has("coord"):
				event.coord = Vector2i(-1, -1)
			if event.has("element"):
				event.element = -1
			for field in ["coords", "previous_element", "target_tile_id"]:
				event.erase(field)


func _runtime_config(mode: String) -> Dictionary:
	var source: GameConfig = game_configuration if game_configuration != null else Data.DEFAULT_CONFIG
	var runtime := Data.defaults(source, mode)
	runtime.merge(balance_overrides.duplicate(true), true)
	if not balance_overrides.has("relic_catalog") and (
			balance_overrides.has("enable_expanded_relics") or balance_overrides.has("relic_price_by_rarity")):
		runtime.relic_catalog = source.relic_entries(runtime.relic_price_by_rarity, bool(runtime.enable_expanded_relics))
	return runtime


func _initialize(seed_value: int, randomize_zero: bool = true) -> void:
	_invalidate_move()
	_clear_encounter()
	config = _runtime_config(run_mode)
	_catalog_ui = _public_catalog()
	config.board_size = clampi(int(config.board_size), 3, 20)
	config.steps = maxi(1, int(config.steps))
	config.relic_slots = clampi(int(config.relic_slots), 1, maxi(1, _relic_catalog().size()))
	if not config.targets is Array or config.targets.is_empty():
		config.targets = Data.DEFAULTS.targets.duplicate()
	if run_mode == "campaign":
		_campaign_stages = Campaign.stages(config)
		config.consumable_slots = clampi(int(config.consumable_slots), 0, 3)
		config.campaign_item_offer_count = clampi(int(config.campaign_item_offer_count), 0, 6)
	if seed_value == 0 and randomize_zero:
		_route_random.randomize()
		game_seed = int(_route_random.randi())
	else:
		game_seed = seed_value
	_route_random.seed = game_seed ^ 4498732
	_shop_random.clear()
	players.clear()
	for i in 2:
		var random := RandomNumberGenerator.new()
		random.seed = game_seed ^ (98723 * (i + 1))
		_shop_random.append(random)
		var slots: Array[String] = []
		slots.resize(int(config.relic_slots))
		slots.fill("")
		var consumables: Array[Dictionary] = []
		for slot in int(config.get("consumable_slots", 0)) if run_mode == "campaign" else 0:
			consumables.append({})
		players.append({
			"damage": 0, "damage_by_element": [0, 0, 0, 0, 0], "untyped_damage": 0,
			"max_hp": 0, "gold": maxi(0, int(config.starting_gold)),
			"monster": -1, "charge": false, "inventory": [], "relics": slots,
			"pool_upgrades": [], "pool": {}, "route_index": -1, "routes": [],
			"offers": [], "ready": false, "opening_options": [], "opening_choice": "",
			"enemy_skills": [], "next_routes": [], "reward": {}, "earned_in_battle": 0,
			"consumables": consumables, "relic_sales": {}, "relic_stage_uses": {},
			"relic_run_uses": {}, "relic_pool_mods": [],
		})
	_training.clear()
	boards.clear()
	_shown_boards.clear()
	_recent = ""
	stage = 1
	base_steps = int(config.steps)


func _open_routes() -> void:
	_boss = _boss_at(stage)
	var info := _stage_at(stage)
	base_steps = _stage_steps(info, _boss)
	bonus_steps = _next_bonus_steps
	_next_bonus_steps = 0
	stage_moves = 0
	_previous_elements = [-1, -1]
	var candidates := _pending_routes if not _pending_routes.is_empty() else _roll_routes(stage, info, _boss)
	_pending_routes = []
	boards.clear()
	_shown_boards.clear()
	_clear_presentation()
	for i in 2:
		var player := players[i]
		player.damage = 0
		player.damage_by_element = [0, 0, 0, 0, 0]
		player.untyped_damage = 0
		player.max_hp = maxi(1, int(info.hp))
		player.monster = -1
		player.route_index = -1
		player.routes = candidates[i]
		player.next_routes = []
		player.offers = []
		player.ready = false
		player.enemy_skills = []
		player.reward = {}
		player.earned_in_battle = 0
		player.relic_stage_uses.clear()
		player.opening_options = _opening_options(i) if stage == 1 else []
		_refresh_pool(i)
	_recent = "双方各选择一条路线。"
	if not players[0].opening_options.is_empty():
		_recent = "双方各选择一条路线和一件开局遗物。"
	_change_phase("route")
	_publish()


func _choose_route(player_index: int, index: Variant) -> bool:
	var player := players[player_index]
	if phase != "route" or player.route_index >= 0 or not _valid_index(index, player.routes.size()):
		return _reject(player_index, "路线已确认或选项无效。")
	player.route_index = index
	player.monster = player.routes[index].element
	player.enemy_skills = player.routes[index].get("skills", []).duplicate(true)
	_finish_route_choices("玩家 %d 已选定路线。" % (player_index + 1))
	return true


func _stage_count(active_config: Dictionary) -> int:
	if not _lab_spec.is_empty():
		return 1
	return Campaign.ENCOUNTERS.size() if run_mode == "campaign" else active_config.targets.size()


func _stage_at(number: int) -> Dictionary:
	if run_mode == "campaign":
		return _campaign_stages[number - 1]
	return {"hp": config.targets[number - 1], "steps": config.steps, "reward": config.clear_gold,
		"route_rewards": config.route_rewards, "skills": []}


func _chapter(number: int) -> int:
	return floori(float(number - 1) / 4.0) + 1


func _boss_at(number: int) -> Dictionary:
	if run_mode != "campaign" or number % 4 != 0:
		return {}
	return Campaign.boss_for(number, game_seed, config)


func _upcoming_boss() -> Dictionary:
	if run_mode != "campaign" or players.is_empty() or phase in ["won", "lost"] or not _lab_spec.is_empty():
		return {}
	var ahead := stage + 1 if phase == "shop" else stage
	var boss_stage := _chapter(ahead) * 4
	var boss := _boss_at(boss_stage)
	if not boss.is_empty():
		boss.stage = boss_stage
		boss.chapter = _chapter(boss_stage)
	return boss


func _stage_steps(info: Dictionary, boss: Dictionary) -> int:
	return Encounters.max_steps(int(info.steps), [boss])


func _roll_routes(number: int, info: Dictionary, boss: Dictionary) -> Array:
	var elements := [0, 1, 2, 3, 4]
	_shuffle(elements, _route_random)
	var result := [[], []]
	var rewards: Array = info.route_rewards
	var skills: Array = info.skills.duplicate()
	if not skills.is_empty():
		_shuffle(skills, _route_random)
	for side in 2:
		for option in 2:
			var element: int = elements[side * 2 + option]
			var reward := int(rewards[_route_random.randi_range(0, rewards.size() - 1)]) if not rewards.is_empty() else 0
			var route_skills: Array = []
			if not skills.is_empty():
				var offset := side + option if boss.is_empty() else side * 2 + option
				for index in mini(skills.size(), 1 if boss.is_empty() else 2):
					var definition := Campaign.skill(str(skills[posmod(offset + index, skills.size())]), config)
					if not definition.is_empty():
						route_skills.append(definition)
			result[side].append({"element": element, "name": _monster_catalog()[element].name,
				"gold": maxi(0, reward), "max_hp": maxi(1, int(info.hp)), "skills": route_skills,
				"boss": boss.duplicate(true), "steps": _stage_steps(info, boss), "stage": number})
	return result


func _opening_options(player_index: int) -> Array[String]:
	var candidates: Array[String] = []
	if not bool(config.get("opening_relic_selection", false)):
		return candidates
	var pool: Variant = config.get("opening_relic_pool", OPENING_RELICS)
	if not pool is Array or pool.is_empty():
		pool = OPENING_RELICS
	for id in pool:
		if id is String and _relic_catalog().has(id) and id not in candidates:
			candidates.append(id)
	var random := RandomNumberGenerator.new()
	random.seed = game_seed ^ (4278919 * (player_index + 1))
	_shuffle(candidates, random)
	var desired := clampi(int(config.get("opening_relic_choices", MAX_OPENING_CHOICES)), 1, MAX_OPENING_CHOICES)
	candidates.resize(mini(candidates.size(), desired))
	return candidates


func _choose_opening_relic(player_index: int, id: Variant) -> bool:
	var player := players[player_index]
	if phase != "route" or stage != 1 or not id is String or not player.opening_choice.is_empty() or id not in player.opening_options:
		return _reject(player_index, "开局遗物已选定或选项无效。")
	player.opening_choice = id
	player.inventory.append(id)
	player.relics[0] = id
	if run_mode == "campaign":
		_record_relic_owner(player, id, 0)
	_refresh_pool(player_index)
	_finish_route_choices("玩家 %d 选定了%s。" % [player_index + 1, _relic_catalog()[id].name])
	return true


func _finish_route_choices(message: String) -> void:
	for player in players:
		if player.route_index < 0 or (not player.opening_options.is_empty() and player.opening_choice.is_empty()):
			_recent = message
			_publish()
			return
	_open_boards()


func _open_boards() -> void:
	boards.clear()
	_apply_paired_relic_event("stage_start")
	for i in 2:
		var board := Board.new(int(config.board_size), game_seed ^ (476903 * stage) ^ (8291211 * (i + 1)), stage * 2 + i + 1)
		_configure_pool(board, players[i])
		board.generate()
		boards.append(board)
		if not _lab_spec.is_empty():
			players[i].pool = board.pool_snapshot()
	if not Board.has_shared_move(boards):
		boards[0].generate(true)
	_shown_boards = _capture_boards()
	_recent = "在任一棋盘滑动相邻方块，两盘同步。"
	if not _lab_spec.is_empty():
		_sample_lab_balances()
	_change_phase("playing")
	_publish()


func _make_swap(player_index: int, from: Variant, to: Variant) -> bool:
	if phase != "playing" or locked or steps <= 0:
		return _reject(player_index, "当前无法滑动。")
	if not from is Vector2i or not to is Vector2i or not boards[0].valid_pair(from, to):
		return _reject(player_index, "请选择相邻的两格。")
	if not Board.shared_swap_allowed(boards, from, to):
		return _reject(player_index, "至少一张棋盘的对应格已被锁定。")
	# The authority computes a complete transaction before publishing any wave.
	# Invalid trials leave the move token available for another valid request.
	locked = true
	var options := _resolve_options()
	options.steps_remaining = maxi(0, steps - 1)
	var transaction: Dictionary = Resolver.new().resolve(boards, from, to, players, options)
	if not transaction.valid:
		locked = false
		return _reject(player_index, "两张棋盘都没有形成匹配，步数未消耗。")
	_relic_events.clear()
	if base_steps > 0:
		base_steps -= 1
	else:
		bonus_steps -= 1
	stage_moves += 1
	if run_mode == "campaign":
		var dominant: Array = transaction.get("dominant_elements", [-1, -1]).duplicate()
		_apply_enemy_turn(transaction, options)
		_previous_elements = dominant
	_begin_transaction(transaction, player_index, {"from": from, "to": to}, "玩家 %d 发起共享滑动。" % (player_index + 1))
	return true


func _use_item(player_index: int, payload: Dictionary) -> bool:
	if run_mode != "campaign" or phase != "playing" or locked:
		return _reject(player_index, "当前无法使用消耗品。")
	var player := players[player_index]
	var item := _held_item(player, payload)
	if item.is_empty():
		return _reject(player_index, "该消耗品已变更或不存在。")
	locked = true
	var result := ItemRules.apply(boards, player_index, item.id, payload, config)
	if not result.ok:
		locked = false
		return _reject(player_index, result.reason)
	_relic_events.clear()
	player.consumables[payload.slot] = {}
	bonus_steps += maxi(0, int(result.extra_steps))
	var feedback: Dictionary = result.effects.front() if not result.effects.is_empty() else {}
	var actions := _session_actions("item_used", player_index, {"item": item.id, "kind": "item",
		"coord": feedback.get("coord", Vector2i(-1, -1)), "element": feedback.get("element", -1),
		"property": feedback.get("special", "")})
	_apply_relic_actions(actions)
	var options := _resolve_options()
	options.external_actions = actions.filter(func(action: Dictionary) -> bool:
		return action.op not in ["gold", "steps", "award_item", "permanent_pool", "discount"]
	)
	var external: Array = []
	for event: Dictionary in result.effects:
		if event.kind == "obstacle_hit" and event.has("obstacle"):
			var obstacle := event.duplicate()
			obstacle.kind = "obstacle"
			external.append(obstacle)
		elif event.get("source", -1) >= 0 and event.get("source") != event.get("target"):
			external.append(event)
	if not external.is_empty():
		options.external_events = external
	var transaction: Dictionary = Resolver.new().resolve_board_changes(boards, players, options, result.forced)
	transaction.board_events = result.effects
	transaction.event_after_wave = 0
	transaction.event_boards = transaction.swap_boards
	_begin_transaction(transaction, player_index, {}, "玩家 %d 使用了%s。" % [player_index + 1, item.name])
	return true


func _resolve_options() -> Dictionary:
	var options := config.duplicate()
	options.stage = stage
	options.steps_remaining = steps
	if run_mode == "campaign":
		options.bosses = [_boss_for_side(0), _boss_for_side(1)]
		options.previous_elements = _previous_elements.duplicate()
	return options


func _apply_enemy_turn(transaction: Dictionary, options: Dictionary) -> void:
	var projected_players := [players[0].duplicate(), players[1].duplicate()]
	for i in 2:
		var credit := mini(int(transaction.damage[i]), MAX_TOTAL_DAMAGE - int(projected_players[i].damage))
		projected_players[i].damage += credit
		projected_players[i].gold += transaction.gold[i]
	var skills := [players[0].enemy_skills, players[1].enemy_skills]
	var result := Encounters.enemy_turn(boards, projected_players, skills, stage_moves, options)
	if result.effects.is_empty():
		return
	transaction.board_events = result.effects
	transaction.event_after_wave = transaction.waves.size()
	transaction.event_boards = _capture_boards()
	var followup_options := options.duplicate()
	followup_options.prior_rule_uses = transaction.rule_uses
	followup_options.steps_remaining += transaction.extra_steps[0] + transaction.extra_steps[1]
	var followup: Dictionary = Resolver.new().resolve_board_changes(boards, projected_players, followup_options, result.forced)
	for side in 2:
		for field in ["charge", "relic_stage_uses", "relic_run_uses", "relic_pool_mods"]:
			players[side][field] = projected_players[side][field]
	for followup_wave in followup.waves:
		var number: int = transaction.waves.size() + 1
		followup_wave.number = number
		for effect in followup_wave.effects:
			effect.wave = number
		for field in ["matches", "forced"]:
			for side in followup_wave[field]:
				for event in side:
					event.wave = number
		_offset_damage(followup_wave, transaction)
		transaction.waves.append(followup_wave)
	_offset_damage(transaction, followup)
	transaction.capped = transaction.capped or followup.capped
	transaction.reshuffled = transaction.reshuffled or followup.reshuffled
	transaction.safety_limited = transaction.safety_limited or followup.safety_limited
	transaction.numeric_saturated = transaction.get("numeric_saturated", false) or followup.get("numeric_saturated", false)
	transaction.boards = followup.boards
	for side in 2:
		transaction.extra_steps[side] += followup.extra_steps[side]


func _offset_damage(projection: Dictionary, extra: Dictionary) -> void:
	for i in 2:
		projection.damage[i] += extra.damage[i]
		projection.untyped[i] += extra.untyped[i]
		projection.gold[i] += extra.gold[i]
		var combined: Array = projection.damage_by_element[i].duplicate()
		for element in combined.size():
			combined[element] += extra.damage_by_element[i][element]
		projection.damage_by_element[i] = combined
		if projection.has("scores"):
			projection.scores[i] = projection.damage[i]
		if projection.has("points"):
			projection.points[i] = projection.damage[i]


func _begin_transaction(transaction: Dictionary, player_index: int, swapped: Dictionary, message: String) -> void:
	move_id += 1
	_active_player = player_index
	_last_swap = swapped
	_board_events = []
	_turn_delta = [0, 0]
	_turn_damage_by_element = [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]]
	_shown_boards = transaction.swap_boards
	_recent = message
	var token := move_id
	_publish()
	_present_transaction(transaction, token)


func _present_transaction(transaction: Dictionary, token: int) -> void:
	if swap_time > 0.0:
		await get_tree().create_timer(swap_time).timeout
	if token != move_id:
		return
	var waves: Array = transaction.waves
	for index in range(waves.size() + 1):
		if index == int(transaction.get("event_after_wave", -1)):
			_board_events = transaction.board_events
			_event_serial += 1
			_shown_boards = transaction.event_boards
			_publish()
			var event_delay := _presentation_delay(maxi(1, index))
			if event_delay > 0.0:
				await get_tree().create_timer(event_delay).timeout
			if token != move_id:
				return
		if index == waves.size():
			break
		_wave = waves[index].duplicate(true)
		_wave.index = index + 1
		_shown_boards = _wave.boards
		_recent = _wave_summary(_wave)
		_publish()
		var wave_delay := _presentation_delay(index + 1)
		if wave_delay > 0.0:
			await get_tree().create_timer(wave_delay).timeout
		if token != move_id:
			return
	_finish_transaction(transaction)


func _presentation_delay(index: int) -> float:
	if wave_time <= 0.0 or not presentation_interval.is_valid():
		return wave_time
	return maxf(0.0, float(presentation_interval.call(index, wave_time)))


func _finish_transaction(transaction: Dictionary) -> void:
	_wave = {}
	_shown_boards = _capture_boards()
	_turn_delta = transaction.damage.duplicate()
	_turn_damage_by_element = transaction.damage_by_element.duplicate(true)
	for i in 2:
		var saturated := _apply_damage(players[i], int(transaction.damage[i]), transaction.damage_by_element[i], int(transaction.untyped[i]))
		if saturated:
			transaction.numeric_saturated = true
		players[i].gold += int(transaction.gold[i])
		players[i].earned_in_battle += int(transaction.gold[i])
		bonus_steps += maxi(0, int(transaction.extra_steps[i]))
	if not _lab_spec.is_empty():
		_measure_lab_turn(transaction)
	_recent = "本步伤害 · 玩家 1 %d · 玩家 2 %d" % _turn_delta
	if transaction.capped:
		_recent += " · 连锁达到安全上限，棋盘已稳定。"
	elif transaction.reshuffled:
		_recent += " · 无合法交换，棋盘已重排。"
	if transaction.safety_limited:
		_recent += " · 本步效果触及处理上限。"
	if transaction.get("numeric_saturated", false):
		_recent += " · 伤害触及数字安全上限。"
	locked = false
	if players[0].damage >= players[0].max_hp and players[1].damage >= players[1].max_hp:
		for player in players:
			_award_clear(player)
		_apply_paired_relic_event("stage_clear")
		if stage >= _stage_count(config):
			_change_phase("won")
		else:
			_open_shop()
	elif steps == 0:
		_change_phase("lost")
	_publish()


func _measure_lab_turn(transaction: Dictionary) -> void:
	var measured := TurnMetrics.summarize(transaction)
	_lab_metrics.turns += 1
	_lab_metrics.longest_chain = maxi(_lab_metrics.longest_chain, measured.waves)
	_lab_metrics.cross_triggers += measured.cross
	_lab_metrics.capped_turns += int(measured.capped)
	_lab_metrics.limited_turns += int(measured.limited)
	_lab_metrics.saturated_turns += int(measured.numeric_saturated)
	for side in 2:
		_lab_metrics.peak_damage[side] = maxi(_lab_metrics.peak_damage[side], measured.damage[side])
		measured.gold[side] = int(players[side].earned_in_battle) - int(_lab_metrics.battle_gold[side])
	_sample_lab_balances()
	_lab_metrics.last = measured


func _sample_lab_balances() -> void:
	_lab_metrics.battle_gold = [players[0].earned_in_battle, players[1].earned_in_battle]
	_lab_metrics.damage_gap = absi(int(players[0].damage) - int(players[1].damage))


func _boss_for_side(side: int) -> Dictionary:
	return _lab_bosses[side] if _lab_bosses.size() == 2 else _boss


func _open_shop() -> void:
	if run_mode == "campaign":
		_pending_routes = _roll_routes(stage + 1, _stage_at(stage + 1), _boss_at(stage + 1))
	_apply_paired_relic_event("shop_open")
	for i in 2:
		players[i].ready = false
		players[i].offers = _new_offers(i)
		if run_mode == "campaign":
			players[i].next_routes = _pending_routes[i]
	_update_shop_prices()
	_change_phase("shop")


func _interest(gold: int) -> int:
	var divisor := maxi(1, int(config.get("interest_divisor", 5)))
	var cap := maxi(0, int(config.get("interest_cap", 5)))
	return mini(cap, floori(float(maxi(0, gold)) / float(divisor)))


func _award_clear(player: Dictionary) -> void:
	var route_gold := int(player.routes[player.route_index].gold) if player.route_index >= 0 else 0
	var base_reward := maxi(0, int(_stage_at(stage).reward))
	var step_reward := 0
	var interest_reward := 0
	if run_mode == "campaign":
		step_reward = floori(float(base_steps) / maxi(1, int(config.get("step_reward_interval", 1)))) * maxi(0, int(config.base_step_reward))
		interest_reward = _interest(int(player.gold))
	var total := base_reward + route_gold + step_reward + interest_reward
	player.reward = {
		"base": base_reward, "route": route_gold, "steps": step_reward, "interest": interest_reward,
		"total": total, "gold_before": player.gold, "remaining_base_steps": base_steps,
		"earned_in_battle": player.earned_in_battle,
		"relic_bonus": 0,
	}
	player.gold += total


func _new_offers(player_index: int) -> Array:
	var player := players[player_index]
	var random := _shop_random[player_index]
	var previous: Array = []
	for offer in player.offers:
		previous.append(offer.id)
	var relic_ids: Array = []
	var relic_catalog := _relic_catalog()
	var restriction: Array = config.get("relic_shop_pool", [])
	for id in relic_catalog:
		if id not in player.inventory and (restriction.is_empty() or id in restriction):
			relic_ids.append(id)
	var upgrade_ids: Array = []
	for id in config.get("imprint_catalog", Data.POOL_UPGRADES):
		if float(Data.pool_upgrade(id, config).amount) > 0.0:
			upgrade_ids.append(id)
	var upgrades := _ordered_stock(upgrade_ids, previous, random)
	var offers: Array = []
	var size := maxi(1, int(config.shop_size))
	var imprint_count := clampi(int(config.get("shop_imprint_count", 1)), 0, mini(size, upgrades.size()))
	var relic_count := size - imprint_count
	var weighted := (run_mode == "campaign" or bool(config.enable_expanded_relics)) and not bool(config.get("legacy_relic_stock", false))
	var relics := _weighted_relic_stock(relic_ids, previous, relic_count, random) if weighted else _ordered_stock(relic_ids, previous, random)
	var relic_prices: Dictionary = config.get("relic_prices", {})
	_stock_serial += 1
	for i in mini(relic_count, relics.size()):
		var id: String = relics[i]
		var relic: Dictionary = relic_catalog[id]
		var offer := _public_definition(id, relic, ["name", "description", "rarity", "tags"])
		offer.kind = "relic"
		offer.price = maxi(0, int(relic_prices.get(id, relic.price)))
		offers.append(offer)
	for i in imprint_count:
		var id: String = upgrades[i]
		var offer := Data.pool_upgrade(id, config)
		offer.id = id
		offer.kind = "upgrade"
		offer.preview = _preview_upgrade(player, offer)
		offers.append(offer)
	if run_mode == "campaign" and int(config.consumable_slots) > 0:
		var candidates: Array = []
		var item_catalog: Dictionary = config.get("item_catalog", Campaign.ITEMS)
		for id in config.get("campaign_item_pool", item_catalog.keys()):
			if item_catalog.has(id) and id not in candidates:
				candidates.append(id)
		var items := _ordered_stock(candidates, previous, random)
		for i in mini(items.size(), int(config.campaign_item_offer_count)):
			var offer := Campaign.item(items[i], config)
			offer.kind = "item"
			offers.append(offer)
	for offer in offers:
		offer.stock_token = _stock_serial
		offer.base_price = maxi(0, int(offer.price))
	return offers


func _weighted_relic_stock(candidates: Array, previous: Array, count: int, random: RandomNumberGenerator) -> Array:
	var grouped := {}
	var catalog := _relic_catalog()
	for id in candidates:
		var rarity: String = catalog[id].get("rarity", "common")
		if not grouped.has(rarity):
			grouped[rarity] = []
		grouped[rarity].append(id)
	var weights: Dictionary = config.get("relic_rarity_weights", {})
	var result: Array = []
	for slot in count:
		var rarity := _pick_rarity(grouped, weights, random)
		if rarity.is_empty():
			break
		var pool: Array = grouped[rarity]
		var fresh := pool.filter(func(candidate_id: String) -> bool: return candidate_id not in previous)
		var available := fresh if not fresh.is_empty() else pool
		var id: String = available[random.randi_range(0, available.size() - 1)]
		pool.erase(id)
		result.append(id)
	return result


func _pick_rarity(grouped: Dictionary, weights: Dictionary, random: RandomNumberGenerator) -> String:
	var eligible := {}
	var total := 0.0
	for rarity in ["common", "rare", "epic", "legendary"]:
		var weight := float(weights.get(rarity, 0.0))
		if weight > 0.0 and is_finite(weight) and not grouped.get(rarity, []).is_empty():
			eligible[rarity] = weight
			total += weight
	if eligible.is_empty():
		return ""
	var value := random.randf() * total
	var last := ""
	for rarity: String in eligible:
		last = rarity
		value -= float(eligible[rarity])
		if value < 0.0:
			return rarity
	return last


func _ordered_stock(candidates: Array, previous: Array, random: RandomNumberGenerator) -> Array:
	_shuffle(candidates, random)
	var first: Array = []
	var repeat: Array = []
	for id in candidates:
		if id in previous:
			repeat.append(id)
		else:
			first.append(id)
	first.append_array(repeat)
	return first


func _buy(player_index: int, index: Variant, expected_id: Variant, expected_stock: Variant, expected_price: Variant, destination: Variant = -2) -> bool:
	var player := players[player_index]
	if not _can_shop(player) or not _valid_index(index, player.offers.size()):
		return _reject(player_index, "该商品当前不可购买。")
	var offer: Dictionary = player.offers[index]
	if (expected_id != null and (not expected_id is String or offer.id != expected_id)) \
			or (expected_stock != null and (not expected_stock is int or offer.stock_token != expected_stock)):
		return _reject(player_index, "商品已更新，请重新选择。")
	var context := _offer_context(offer)
	var price := _quote_price("shop_buy", player_index, int(offer.base_price), context)
	if expected_price != null and (not expected_price is int or price != expected_price):
		return _reject(player_index, "报价已更新，请重新选择。")
	if int(player.gold) < price:
		return _reject(player_index, "金币不足。")
	if not destination is int or (destination != -2 and not (
			(offer.kind == "relic" and (destination == -1 or _valid_index(destination,player.relics.size())))
			or (offer.kind == "item" and _valid_index(destination,player.consumables.size()) and player.consumables[destination].is_empty()))):
		return _reject(player_index,"该槽位当前不可调整。")
	if offer.kind == "item" and player.consumables.find({}) < 0:
		return _reject(player_index, "消耗品背包已满。")
	_relic_events.clear()
	var actions := _session_actions("shop_buy", player_index, context)
	player.gold -= price
	player.offers.remove_at(index)
	if offer.kind == "upgrade":
		var upgrade := Data.pool_upgrade(offer.id, config)
		upgrade.id = offer.id
		player.pool_upgrades.append(upgrade)
		_recent = "玩家 %d 已扩大%s的生成权重。" % [player_index + 1, offer.name]
	elif offer.kind == "item":
		_put_item(player, offer.id, price, destination)
		_recent = "玩家 %d 购买了%s。" % [player_index + 1, offer.name]
	else:
		player.inventory.append(offer.id)
		if run_mode == "campaign":
			_record_relic_owner(player, offer.id, price)
		var free_slot: int = player.relics.find("") if destination == -2 else destination
		if free_slot >= 0:
			player.relics[free_slot] = offer.id
		_recent = "玩家 %d 获得了%s。" % [player_index + 1, offer.name]
	_refresh_pool(player_index)
	_apply_relic_actions(actions)
	_update_shop_prices()
	_trade_done(player)
	return true


func _record_relic_owner(player: Dictionary, id: String, paid: int) -> void:
	_inventory_serial += 1
	player.relic_sales[id] = {"token": _inventory_serial, "refund": _sell_refund(paid)}


func _sell_refund(paid: int) -> int:
	if paid <= 0:
		return 0
	var rate := clampf(float(config.sell_rate), 0.0, 1.0)
	return mini(paid, maxi(int(config.sell_min), floori(float(paid) * rate)))


func _sell(player_index: int, payload: Dictionary) -> bool:
	var player := players[player_index]
	if run_mode != "campaign" or not _can_shop(player):
		return _reject(player_index, "当前无法出售。")
	var id: Variant = payload.get("id")
	var token: Variant = payload.get("token")
	var kind: Variant = payload.get("kind")
	if not kind is String:
		return _reject(player_index, "请选择要出售的商品。")
	var refund: int
	if kind == "item":
		var item := _held_item(player, payload)
		if item.is_empty():
			return _reject(player_index, "消耗品已变更。")
		id = item.id
		refund = int(item.refund)
	elif kind == "relic" and id is String and id in player.inventory:
		var quote: Dictionary = player.relic_sales.get(id, {})
		if not token is int or quote.get("token", -1) != token:
			return _reject(player_index, "遗物已变更。")
		refund = int(quote.refund)
	else:
		return _reject(player_index, "请选择要出售的商品。")
	_relic_events.clear()
	var actions := _session_actions("shop_sell", player_index, {"kind": kind, "item": id, "price": refund})
	if kind == "item":
		player.consumables[payload.slot] = {}
	else:
		var equipped: int = player.relics.find(id)
		if equipped >= 0:
			player.relics[equipped] = ""
		player.inventory.erase(id)
		player.relic_sales.erase(id)
		_refresh_pool(player_index)
	player.gold += refund
	_apply_relic_actions(actions)
	_update_shop_prices()
	_recent = "玩家 %d 出售物品，获得 %d 金币。" % [player_index + 1, refund]
	_trade_done(player)
	return true


func _held_item(player: Dictionary, payload: Dictionary) -> Dictionary:
	var slot: Variant = payload.get("slot")
	var token: Variant = payload.get("token")
	if not token is int or not _valid_index(slot, player.consumables.size()):
		return {}
	var item: Dictionary = player.consumables[slot]
	return item if item.get("token", -1) == token else {}


func _move_item(index: int, p: Dictionary) -> bool:
	var owner := players[index]
	var to = p.get("to")
	if not _can_shop(owner) or _held_item(owner,p).is_empty() or not _valid_index(to,owner.consumables.size()) or to == p.slot or p.get("target") != owner.consumables[to].get("token",0):
		return _reject(index,"消耗品已变更。")
	var other = owner.consumables[to]
	owner.consumables[to] = owner.consumables[p.slot]
	owner.consumables[p.slot] = other
	_trade_done(owner)
	return true

func _trade_done(owner: Dictionary):
	owner.trade_serial = int(owner.get("trade_serial",0))+1
	_publish()

func _put_item(player: Dictionary, id: String, paid: int, destination: int = -2) -> bool:
	var slot: int = player.consumables.find({}) if destination == -2 else destination
	var entry := Campaign.item(id, config)
	if slot < 0 or entry.is_empty():
		return false
	_inventory_serial += 1
	entry.token = _inventory_serial
	entry.refund = _sell_refund(paid)
	player.consumables[slot] = entry
	return true


func _equip(player_index: int, id: Variant, slot: Variant, exchange := false) -> bool:
	var player := players[player_index]
	if not _can_shop(player) or not id is String or not _valid_index(slot, player.relics.size()):
		return _reject(player_index, "该槽位当前不可调整。")
	if not id.is_empty() and id not in player.inventory:
		return _reject(player_index, "请先购买这件遗物。")
	var previous_slot: int = player.relics.find(id)
	if not id.is_empty() and previous_slot >= 0:
		player.relics[previous_slot] = player.relics[slot] if exchange else ""
	player.relics[slot] = id
	_refresh_pool(player_index)
	_update_shop_prices()
	_trade_done(player)
	return true


func _refresh(player_index: int, expected_price: Variant) -> bool:
	var player := players[player_index]
	if not _can_shop(player):
		return _reject(player_index, "商店已锁定。")
	var cost := _refresh_price(player_index)
	if expected_price != null and (not expected_price is int or cost != expected_price):
		return _reject(player_index, "刷新价格已更新。")
	if int(player.gold) < cost:
		return _reject(player_index, "金币不足。")
	var stock := _new_offers(player_index)
	if stock.is_empty():
		return _reject(player_index, "当前没有可补充的商品。")
	_relic_events.clear()
	var actions := _session_actions("shop_refresh", player_index, {"price": int(config.refresh_cost)})
	player.gold -= cost
	player.offers = stock
	_apply_relic_actions(actions)
	_update_shop_prices()
	_trade_done(player)
	return true


func _ready_for_next(player_index: int) -> bool:
	var player := players[player_index]
	if not _can_shop(player):
		return _reject(player_index, "当前无法结束购物。")
	player.ready = true
	if players[0].ready and players[1].ready:
		stage += 1
		_open_routes()
	else:
		_recent = "玩家 %d 已完成构筑调整。" % (player_index + 1)
		_publish()
	return true


func _can_shop(player: Dictionary) -> bool:
	return phase == "shop" and not player.ready


func _session_actions(event: String, side: int, details: Dictionary = {}, consume: bool = true) -> Array:
	var player := players[side]
	var skills: Array = player.enemy_skills.map(func(skill: Dictionary) -> String: return skill.id)
	var context := {
		"gold": int(player.gold), "steps": steps, "base_steps": base_steps,
		"stage": stage, "boss": str(_boss_for_side(side).get("id", "")), "skills": skills,
		"reward": int(player.reward.get("total", 0)),
	}
	context.merge(details, true)
	return RelicEffects.actions(event, side, players, context, {}, config, consume)


func configuration_errors() -> PackedStringArray:
	var source: GameConfig = game_configuration if game_configuration != null else Data.DEFAULT_CONFIG
	return source.validation_errors()


func _can_start() -> bool:
	var issues := configuration_errors()
	if issues.is_empty():
		return true
	push_error("双生棋盘配置无效：%s" % "\n".join(issues))
	reset()
	_reject(0, "游戏配置无效，请在检查器校验配置。")
	return false


func _apply_paired_relic_event(event: String) -> void:
	var actions: Array = []
	for side in 2:
		var details := {"gold": int(players[side].reward.gold_before)} if event == "stage_clear" else {}
		actions.append_array(_session_actions(event, side, details))
	_apply_relic_actions(actions)


func _apply_relic_actions(actions: Array) -> void:
	for action: Dictionary in actions:
		var side: int = action.target
		var player := players[side]
		var amount := roundi(float(action.get("amount", 0)))
		var applied := 0
		var event: String = action.event
		match action.op:
			"gold":
				applied = maxi(-int(player.gold), amount)
				player.gold += applied
				if event == "stage_clear":
					player.reward.relic_bonus += applied
					player.reward.total += applied
				elif event == "item_used" or event == "stage_start":
					player.earned_in_battle += applied
			"steps":
				var next_stage := event == "stage_clear" or event.begins_with("shop_")
				var previous := _next_bonus_steps if next_stage else bonus_steps
				applied = maxi(-previous, amount)
				if next_stage:
					_next_bonus_steps += applied
				else:
					bonus_steps += applied
			"award_item":
				var item: String = action.get("item", "")
				for count in clampi(amount, 1, 3):
					if not _put_item(player, item, 0):
						break
					applied += 1
			"permanent_pool":
				var element: Variant = action.get("element")
				if element is int and element >= 0 and element < 5 and amount != 0:
					player.relic_pool_mods.append({
						"element": element, "property": action.get("property", ""), "amount": amount,
						"element_weight_delta": action.get("element_weight_delta", 0.0),
						"damage_delta": action.get("damage_delta", 0),
					})
					_refresh_pool(side)
					applied = amount
			"discount":
				applied = maxi(0, amount) if action.source == side else 0
		if applied != 0:
			_relic_events.append({"relic": action.relic, "source": action.source, "target": side,
				"event": event, "op": action.op, "amount": applied})


func _offer_context(offer: Dictionary) -> Dictionary:
	return {"kind": offer.kind, "item": offer.id, "rarity": offer.get("rarity", ""),
		"price": int(offer.base_price), "element": offer.get("element", -1), "property": offer.get("property", "")}


func _refresh_price(side: int) -> int:
	var price := maxi(0, int(config.refresh_cost))
	return _quote_price("shop_refresh", side, price, {"price": price})


func _quote_price(event: String, side: int, base_price: int, details: Dictionary) -> int:
	var price := base_price
	for action: Dictionary in _session_actions(event, side, details, false):
		if action.op == "discount" and action.target == side:
			price -= maxi(0, roundi(float(action.amount)))
	return maxi(0, price)


func _update_shop_prices() -> void:
	for side in players.size():
		for offer: Dictionary in players[side].offers:
			offer.price = _quote_price("shop_buy", side, int(offer.base_price), _offer_context(offer))


func _valid_index(index: Variant, count: int) -> bool:
	return index is int and index >= 0 and index < count


func _shuffle(entries: Array, random: RandomNumberGenerator) -> void:
	for i in range(entries.size() - 1, 0, -1):
		var j := random.randi_range(0, i)
		var item: Variant = entries[i]
		entries[i] = entries[j]
		entries[j] = item


func _apply_damage(player: Dictionary, amount: int, element_amounts: Array, untyped: int) -> bool:
	var available := MAX_TOTAL_DAMAGE - int(player.damage)
	var credited := mini(amount, available)
	player.damage += credited
	var remaining := credited
	for element in element_amounts.size():
		var part := mini(int(element_amounts[element]), remaining)
		player.damage_by_element[element] += part
		remaining -= part
	player.untyped_damage += mini(untyped, remaining)
	return credited < amount


func _configure_pool(board: Board, player: Dictionary, extra_upgrade: Dictionary = {}) -> void:
	var upgrades: Array = player.pool_upgrades.duplicate()
	upgrades.append_array(player.relic_pool_mods)
	if not extra_upgrade.is_empty():
		upgrades.append(extra_upgrade)
	var pool_config := config
	if not _lab_spec.is_empty():
		var side: int = 0 if is_same(player, players[0]) else 1
		pool_config = LabSetup.pool_config(config, _lab_spec.sides[side].get("pool", {}))
	board.configure(player.relics, int(pool_config.base_value), pool_config, upgrades)


func _refresh_pool(player_index: int) -> void:
	var player := players[player_index]
	var board: Board = boards[player_index] if player_index < boards.size() else Board.new()
	_configure_pool(board, player)
	player.pool = board.pool_snapshot()
	for offer in player.offers:
		if offer.kind == "upgrade":
			offer.preview = _preview_upgrade(player, offer)


func _preview_upgrade(player: Dictionary, upgrade: Dictionary) -> Dictionary:
	var element: int = upgrade.element
	var property: String = upgrade.property
	var before: Dictionary = player.pool.elements[element]
	var candidate := Board.new()
	_configure_pool(candidate, player, upgrade)
	var after := candidate.distribution(element)
	var old_conditional := float(before.probabilities[property])
	var new_conditional := float(after.probabilities[property])
	return {
		"element": element, "property": property,
		"old_weight": float(before.weights[property]), "new_weight": float(after.weights[property]),
		"old_total_weight": _total_weight(before.weights), "new_total_weight": _total_weight(after.weights),
		"old_conditional": old_conditional, "new_conditional": new_conditional,
		"old_overall": old_conditional * float(before.chance), "new_overall": new_conditional * float(after.chance),
		"element_odds": float(after.chance),
	}


func _total_weight(weights: Dictionary) -> float:
	var total := 0.0
	for weight in weights.values():
		total += float(weight)
	return total


func _capture_boards() -> Array:
	return [boards[0].snapshot(), boards[1].snapshot()]


func _wave_summary(wave: Dictionary) -> String:
	var message := "第 %d 波 · 玩家 1 伤害 %d · 玩家 2 伤害 %d" % [wave.index, wave.damage[0], wave.damage[1]]
	if not wave.effects.is_empty():
		message += " · 效果 ×%d" % wave.effects.size()
	return message


func _clear_presentation() -> void:
	_wave = {}
	_board_events = []
	_relic_events.clear()
	_last_swap = {}
	_turn_delta = [0, 0]
	_turn_damage_by_element = [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]]
	_active_player = -1


func _invalidate_move() -> void:
	move_id += 1
	locked = false
	_clear_presentation()


func _clear_encounter() -> void:
	_lab_spec.clear()
	_lab_bosses.clear()
	_lab_metrics.clear()
	_campaign_stages.clear()
	_pending_routes.clear()
	_boss.clear()
	_catalog_ui.clear()
	_relic_events.clear()
	_next_bonus_steps = 0
	_previous_elements = [-1, -1]
	stage = 1
	stage_moves = 0
	base_steps = 0
	bonus_steps = 0


func _relic_catalog() -> Dictionary:
	return config.get("relic_catalog", Data.RELICS)


func _monster_catalog() -> Array:
	return config.get("monsters", Data.MONSTERS)


func _public_catalog() -> Dictionary:
	var relics := _public_definitions(_relic_catalog(), ["name", "description", "price", "rarity", "tags"])
	var prices: Dictionary = config.get("relic_prices", {})
	for id in relics:
		# Keep full rules server-side. Expose only verifiable connections for shop hints.
		var original: Dictionary = _relic_catalog()[id]
		var links := []
		for rule in original.get("rules",[]):
			var condition: Dictionary = rule.get("when",{})
			if rule.on in ["shop_buy","item_used"] and (condition.get("kind")=="item" or condition.has("item")):
				links.append({"item":condition.get("item","*")})
			if condition.has("property"):
				links.append({"property":condition.property,"element":condition.get("element",-1)})
		for rule in original.get("enhancement_effects",[]):
			if rule.has("property"):
				links.append({"property":rule.property,"element":rule.get("element",-1)})
		if not links.is_empty():
			relics[id].links = links
		if prices.has(id):
			relics[id].price = maxi(0, int(prices[id]))
	return {
		"relics": relics,
		"specials": _public_definitions(config.get("special_catalog", Data.SPECIALS), ["name", "description", "symbol"]),
		"imprints": _public_definitions(config.get("imprint_catalog", Data.POOL_UPGRADES), ["name", "description", "price", "element", "property"]),
		"items": _public_definitions(config.get("item_catalog", Campaign.ITEMS), ["name", "description", "price", "target"]),
		"elements": _public_catalog_rows(config.get("elements", Data.ELEMENTS), ["name", "color", "symbol"]),
		"monsters": _public_catalog_rows(_monster_catalog(), ["name", "element"]),
		"counter_elements": config.get("counter_elements", Data.DEFAULTS.counter_elements).duplicate(),
	}


func _public_catalog_rows(rows: Array, fields: Array) -> Array:
	var visible: Array = []
	for row: Dictionary in rows:
		visible.append(_public_definition(row.id, row, fields))
	return visible


func _public_definitions(catalog: Dictionary, fields: Array) -> Dictionary:
	var public := {}
	for id in catalog:
		public[id] = _public_definition(id, catalog[id], fields)
	return public


func _public_definition(id: String, definition: Dictionary, fields: Array) -> Dictionary:
	var public := {"id": id}
	for field in fields:
		if definition.has(field):
			public[field] = definition[field].duplicate() if definition[field] is Array else definition[field]
	var icon: Variant = definition.get("icon", definition.get("icon_path", ""))
	if icon is Resource:
		icon = icon.resource_path
	public.icon = icon if icon is String else ""
	return public


func _shared_lock_snapshot() -> Array[Vector2i]:
	if run_mode != "campaign" or _shown_boards.size() != 2:
		return []
	var locked_coords: Array[Vector2i] = []
	var width := int(config.board_size)
	for index in _shown_boards[0].size():
		for side in 2:
			var overlays: Dictionary = _shown_boards[side][index].get("overlays", {})
			if overlays.has("freeze") or overlays.has("rock") or overlays.has("vine"):
				locked_coords.append(Vector2i(index % width, index / width))
				break
	return locked_coords


func _change_phase(next: String) -> void:
	phase = next
	phase_id += 1


func _publish() -> void:
	revision += 1
	state_changed.emit(snapshot())


func _reject(player: int, reason: String) -> bool:
	request_rejected.emit(player, reason)
	return false
