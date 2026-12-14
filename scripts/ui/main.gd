extends Control

const Art = preload("res://scripts/ui/game_art.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Presentation = preload("res://scripts/data/battle_presentation_config.gd")
const Events = preload("res://scripts/ui/battle/battle_view_events.gd")
const Options = preload("res://scenes/battle/PresentationOptions.tscn")
const NO_POINT := Vector2(-1, -1)

@export var presentation: Presentation = preload("res://data/battle_presentation.tres")
@export var art_library: Resource = preload("res://assets/art_v1/art_library.tres")
@export_range(0.0, 0.30, 0.01) var clear_hold_seconds := 0.0

@export_group("Chain audio")
@export_range(0.0, 0.16, 0.01) var pitch_per_tier := 0.07
@export_range(0.0, 0.20, 0.01) var accent_lift := 0.09

const SoloDifficulty = preload("res://scripts/data/solo_difficulty.gd")
@export_group("Solo")
@export var solo_difficulty: SoloDifficulty = preload("res://data/solo/difficulty.tres")

var solo := false
var _shared_rules: Resource
var _prefer_dual := true
var _route_draft := [-1, -1]
var _relic_draft := ["", ""]
var _confirming := false
var _menu_page := "root"
@onready var choices: GridContainer = $Shell/Space/Menu/Stack/Choices/Options

var state: Dictionary = {}
var on_network_page := false
var on_lab_page := false
var previous_phase := ""
var last_wave := ""
var run_peaks := [0, 0]
var longest_chain := 0
var relay_waves := 0
var last_move := -1
var animation_generation := 0
var messages: Array[String] = []
var status_timer: SceneTreeTimer
var pending_items: Array[Dictionary] = [{}, {}]
var last_board_event := -1
var last_session_relics := ""
var display_catalog: Dictionary = {}
var previous_visual_wave: Dictionary = {}
var pending_swap: Dictionary = {}
var options
var voice := AudioStreamPlayer.new()
var accent := AudioStreamPlayer.new()
var sound_cache: Dictionary = {}
var last_audio: Dictionary = {}

@onready var game: Node = $GameSession
@onready var network: Node = $LanSession
@onready var shell: VBoxContainer = $Shell
@onready var top: HBoxContainer = $Shell/Top/Row
@onready var menu: CenterContainer = $Shell/Space/Menu
@onready var lab_panel: MarginContainer = $Shell/Space/BuildLab
@onready var lobby: CenterContainer = $Shell/Space/Network
@onready var routes: CenterContainer = $Shell/Space/Routes
@onready var market: CenterContainer = $Shell/Space/Market
@onready var battle = $BattleView
@onready var outcome: CenterContainer = $Shell/Space/Outcome
@onready var boards: Array[PanelContainer] = battle.boards
@onready var dual = $BattleView/Dual
@onready var enemy = $BattleView/Enemy
@onready var partner = $BattleView/Partner
@onready var left_rail = $BattleView/LeftRail
@onready var right_rail = $BattleView/RightRail
@onready var battle_effects = $BattleView/Effects
@onready var sfx: AudioStreamPlayer = $Feedback


const Words = preload("res://scripts/ui/words.gd")

var save = preload("res://scripts/ui/expedition_save.gd").new()
var score = preload("res://scripts/ui/soundscape.gd").new()
var raw_snapshot := {}
var coop_fade: Tween
var relay_streak := 0
var last_stats := {}
@onready var guide = $FieldGuide

func _install_extras() -> void:
	# CLI integration tests never read or overwrite a player's save or preferences.
	if get_tree().get_script() != null:
		var temp := "user://test-%s-" % OS.get_process_id()
		if "--restart-test" in OS.get_cmdline_user_args():
			temp = "user://test-restart11-"
		save.path = temp + "run.tb"
		options.storage = temp + "settings.cfg"
	save.current()
	for dialog in [$ConfirmOverwrite,$SaveError]:
		dialog.add_theme_stylebox_override("panel",get_theme_stylebox("panel","PanelContainer"))
		dialog.get_label().add_theme_color_override("font_color",Color("#51331f"))
		dialog.get_label().add_theme_font_size_override("font_size",18)
		dialog.min_size = Vector2i(430,155)
	add_child(score)
	var shade:=ColorRect.new()
	shade.color=Color(.1,.04,.01,.46)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.z_index=99
	shade.hide()
	for dialog in [$ConfirmOverwrite,$SaveError]:
		dialog.exclusive=true
		dialog.transient=true
		dialog.visibility_changed.connect(func(): shade.visible=$ConfirmOverwrite.visible or $SaveError.visible)
	get_viewport().size_changed.connect(func():
		for dialog in [$ConfirmOverwrite,$SaveError]:
			if dialog.visible: dialog.move_to_center())
	for page in [guide,options,battle.get_node("Journal")]:
		page.visibility_changed.connect(func():
			battle.set_process_input(not _modal_open())
			$BuildButton.disabled=_modal_open()
			if _modal_open() and market.visible:
				for shop in market.get_node("Stack/Shops").get_children(): shop.cancel())
	choices.get_node("Solo").pressed.connect(_new_run)
	choices.get_node("Resume").pressed.connect(_resume)
	choices.get_node("Exit").pressed.connect(_exit_game)
	choices.get_node("Credits").pressed.connect(guide.credits)
	choices.get_node("Codex").pressed.connect(func(): guide.open_book(game.game_configuration))
	$ConfirmOverwrite.confirmed.connect(start_solo.bind("campaign"))
	menu.get_node("Stack/Language").pressed.connect(func(): options.set_language(1 if Words.language != "en" else 0))
	options.language_changed.connect(_language)
	$BuildButton.pressed.connect(_toggle_build)
	var button := Button.new()
	button.name = "Build"
	button.text = "查看构筑 · B"
	button.pressed.connect(_toggle_build)
	top.add_child(button)

func _exit_game() -> void:
	score.silence()
	await get_tree().create_timer(0.12).timeout
	get_tree().quit()

func _toggle_build() -> void:
	if guide.visible:
		guide.hide()
	elif state.phase in ["playing","shop","route","won","lost"]:
		guide.show_build(state,last_stats)

func _language() -> void:
	lab_panel.retranslate(game.game_configuration)
	for button in [top.get_node("Presentation"),battle.get_node("Progress/Actions/Presentation")]:
		button.text = Words.t("表现")
		button.tooltip_text = Words.t("动画、动态与音量 · F8")
	_menu_section(_menu_page)
	if not raw_snapshot.is_empty():
		_render(raw_snapshot)
	if battle.visible:
		battle.set_mode(battle.solo_enabled,battle.paired)
		_resync_battle_view()

func _new_run() -> void:
	if save.available:
		$ConfirmOverwrite.popup_centered()
	else:
		start_solo("campaign")

func _save_run() -> void:
	if solo and not _confirming and not game.locked and game.run_mode == "campaign":
		var info := {"routes":_route_draft,"relics":_relic_draft,"peaks":run_peaks,
			"chain":longest_chain,"relay":relay_waves,"last_stats":last_stats,"paired":_prefer_dual,"focus":battle.focused_player}
		if not save.checkpoint(game,info):
			$SaveError.dialog_text = Words.t("存档写入失败，请检查可用空间。")
			$SaveError.popup_centered()

func _resume() -> void:
	if network.mode != "offline" or state.phase != "menu":
		return
	_shared_rules = game.game_configuration
	game.game_configuration = solo_difficulty.resolve(_shared_rules) if solo_difficulty else _shared_rules
	var info: Dictionary = save.restore(game)
	if info.is_empty():
		game.game_configuration = _shared_rules
		_menu_section("root")
		$SaveError.dialog_text = Words.t("未找到有效存档。")
		$SaveError.popup_centered()
		return
	solo = true
	_prefer_dual = info.paired
	battle.reset_view_choice()
	battle.focused_player = info.focus
	_render(game.snapshot())
	run_peaks = info.peaks
	longest_chain = info.chain
	relay_waves = info.relay
	last_stats = info.get("last_stats",{})
	if game.phase == "route":
		_route_draft = info.routes
		_relic_draft = info.relics
		_render(game.snapshot())

func _coop_notice(value: String) -> void:
	if coop_fade:
		coop_fade.kill()
	$Cooperation.text = value
	$Cooperation.size = Vector2(248,32)
	$Cooperation.position = Vector2(battle.size.x * 0.5 - 124, 238) if battle.paired else Vector2(battle.size.x - 360,147)
	$Cooperation.modulate.a = 1.0
	$Cooperation.show()
	coop_fade = create_tween()
	coop_fade.tween_interval(0.53)
	coop_fade.tween_property($Cooperation,"modulate:a",0.0,0.28)

func _enter_tree() -> void:
	Art.set_library(art_library)


func _ready() -> void:
	_shared_rules = game.game_configuration
	choices.get_node("Coop").pressed.connect(_menu_section.bind("coop"))
	choices.get_node("Settings").pressed.connect(func(): options.popup_centered())
	choices.get_node("Developer").pressed.connect(_menu_section.bind("dev"))
	choices.get_node("Back").pressed.connect(_menu_section.bind("root"))
	routes.get_node("Stack/Confirm").pressed.connect(_confirm_routes)
	dual.secondary.profile = presentation
	dual.secondary.artwork = art_library
	battle.mode_changed.connect(_on_mode_change)
	battle.settings_requested.connect(func(): options.popup_centered())
	for side in 2:
		dual.belts[side].item_chosen.connect(_on_item_chosen.bind(side))
		dual.belts[side].item_canceled.connect(_on_item_canceled.bind(side))
		dual.belts[side].item_element_chosen.connect(_on_item_element.bind(side))
	battle_effects.profile = presentation
	battle_effects.artwork = art_library
	battle_effects.flash.texture = art_library.find_texture(&"attacks", "impact")
	options = Options.instantiate()
	_install_extras()
	add_child(options)
	add_child(voice)
	voice.max_polyphony = 1
	add_child(accent)
	accent.max_polyphony = 1
	game.presentation_interval = _wave_interval
	options.settings_changed.connect(_presentation_preferences_changed)
	_setup_presentation_button(top)
	_setup_presentation_button(battle.get_node("Progress/Actions"))
	_presentation_preferences_changed()
	network.setup(game)
	game.state_changed.connect(_local_state)
	game.request_rejected.connect(_local_rejection)
	network.state_changed.connect(_render)
	network.request_rejected.connect(_rejected)
	network.status_changed.connect(_network_status)
	menu.get_node("Stack/Choices/Options/Campaign").pressed.connect(func():
		on_network_page = false
		game.start(0, "campaign")
	)
	menu.get_node("Stack/Choices/Options/Lan").pressed.connect(func():
		on_network_page = true
		_render(game.snapshot())
	)
	menu.get_node("Stack/Choices/Options/Training").pressed.connect(func():
		on_network_page = false
		game.start_training()
	)
	menu.get_node("Stack/Choices/Options/EnhancementTraining").pressed.connect(func():
		on_network_page = false
		game.start_training("enhancement")
	)
	var lab_button: Button = menu.get_node("Stack/Choices/Options/Lab")
	_menu_section("root")
	lab_button.pressed.connect(open_developer_lab)
	lab_panel.start_requested.connect(_start_lab)
	lab_panel.close_requested.connect(_home)
	lobby.get_node("Card/Stack/Buttons/Host").pressed.connect(_host)
	lobby.get_node("Card/Stack/Buttons/Join").pressed.connect(_join)
	lobby.get_node("Card/Stack/Back").pressed.connect(_home)
	top.get_node("Home").pressed.connect(_home)
	top.get_node("Observe").toggled.connect(func(enabled: bool): network.set_observe_both(enabled))
	battle.leave_requested.connect(_home)
	battle.focus_changed.connect(_on_battle_focus)
	battle.resized.connect(func():
		if battle.visible:
			_resync_battle_view.call_deferred()
	)
	battle.observe_toggled.connect(func(enabled: bool): network.set_observe_both(enabled))
	right_rail.item_chosen.connect(func(slot: int): _on_item_chosen(slot, battle.focused_player))
	right_rail.item_canceled.connect(func(): _on_item_canceled(battle.focused_player))
	right_rail.item_element_chosen.connect(func(element: int): _on_item_element(element, battle.focused_player))
	outcome.get_node("Content").home_requested.connect(_home)
	outcome.get_node("Content").restart_requested.connect(_restart)
	for index: int in 2:
		boards[index].swap_requested.connect(_on_swap.bind(index))
		boards[index].item_targeted.connect(_on_item_target.bind(index))
		var route_choice := routes.get_node("Stack/Choices/P%d" % index)
		route_choice.chosen.connect(_on_route.bind(index))
		route_choice.opening_relic_chosen.connect(_on_opening_relic.bind(index))
		market.get_node("Stack/Shops/P%d" % index).action_requested.connect(_on_shop.bind(index))
		market.get_node("Stack/Shops/P%d" % index).changed_side.connect(_switch_shop)
		market.get_node("Stack/Shops/P%d" % index).depart.connect(_confirm_shop)
	top.get_node("Title").hide()
	top.get_node("Divider").hide()
	menu.get_node("Stack/Choices").add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	menu.get_node("Fox").texture = Art.monster_art(2)
	menu.get_node("Fire").texture = Art.monster_art(3)
	menu.sort_children.connect(_position_mascots)
	for index: int in Art.NAMES.size():
		var badge: Button = menu.get_node("Stack/Elements/Element%d" % index)
		badge.icon = Art.element_art(index)
		badge.text = "" if badge.icon else Art.NAMES[index]
		var badge_skin := StyleBoxEmpty.new()
		badge.add_theme_stylebox_override("normal", badge_skin)
		badge.add_theme_stylebox_override("hover", badge.get_theme_stylebox("normal"))
		badge.add_theme_color_override("icon_normal_color", Color.WHITE)
		badge.add_theme_color_override("icon_hover_color", Color.WHITE)
		badge.add_theme_constant_override("icon_max_width", 54)
		badge.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.focus_mode = Control.FOCUS_NONE
	_render(game.snapshot())


func _menu_section(page: String) -> void:
	_menu_page = page
	var pages := {"root": ["Resume", "Solo", "Coop", "Codex", "Settings", "Credits", "Exit", "Developer"],
		"coop": ["Campaign", "Lan", "Back"],
		"dev": ["Training", "EnhancementTraining", "Lab", "Back"]}
	for button in choices.get_children():
		button.visible = str(button.name) in pages[page] and not (OS.has_feature("web") and button.name in [&"Lan", &"Exit"]) and (OS.is_debug_build() or (page != "dev" and button.name != &"Developer"))
	menu.get_node("Stack/Subtitle").text = {"root": Words.t("一次滑动，两张棋盘"), "solo": Words.t("单人冒险 · 一人掌控双盘"),
		"coop": Words.t("双人合作 · 本地或局域网"), "dev": Words.t("开发工具")}[page]
	if OS.has_feature("web") and page == "coop":
		menu.get_node("Stack/Subtitle").text = choices.get_node("Coop").text
	choices.columns = 1
	choices.get_node("Resume").visible = page == "root" and save.available


func start_solo(mode: String, seed_value: int = 0) -> void:
	if network.mode != "offline" or state.get("phase") != "menu":
		return
	solo = true
	_prefer_dual = true
	battle.reset_view_choice()
	_shared_rules = game.game_configuration
	on_network_page = false
	game.game_configuration = solo_difficulty.resolve(_shared_rules) if solo_difficulty else _shared_rules
	game.start(seed_value, mode)


func _position_mascots() -> void:
	for face: TextureRect in [menu.get_node("Fox"), menu.get_node("Fire")]:
		var direction := -1 if face.name == &"Fox" else 1
		face.position = (menu.size - face.size) * 0.5 + Vector2(direction * 465, 48)


func _setup_presentation_button(parent: Control) -> void:
	var button := Button.new()
	button.name = "Presentation"
	button.text = Words.t("表现")
	button.tooltip_text = Words.t("动画、动态与音量 · F8")
	button.pressed.connect(func(): options.popup_centered())
	parent.add_child(button)


func _presentation_preferences_changed() -> void:
	score.configure(options)
	if options.volume == 0:
		for channel in [sfx,voice,accent]:
			channel.stop()
	battle_effects.reduced_motion = options.reduced or options.skip
	dual.set_preferences(battle_effects.reduced_motion, options.shake and not battle_effects.reduced_motion)
	left_rail.reduced_motion = battle_effects.reduced_motion
	right_rail.reduced_motion = battle_effects.reduced_motion
	battle_effects.shake_enabled = options.shake and not options.skip
	enemy.set_reduced_motion(options.reduced or options.skip)
	partner.set_reduced_motion(options.reduced or options.skip)
	for board in boards:
		board.set_reduced_motion(options.reduced or options.skip)
	if battle.visible:
		_resync_battle_view()


func _wave_interval(wave: int, base: float) -> float:
	var local: bool = network.mode == "offline"
	if local and options.skip:
		return base * 0.16 / presentation.speed(wave)
	return base / (presentation.speed(wave) * (options.rate if local else 1.0))


func _visual_speed(wave: int) -> float:
	return presentation.speed(wave) * options.rate


func _local_state(snapshot: Dictionary) -> void:
	if network.mode == "offline":
		_render(snapshot)
		_save_run()


func _local_rejection(player: int, reason: String) -> void:
	if network.mode == "offline":
		_rejected(player, reason)


func _host() -> void:
	var port := _port()
	if port > 0:
		var error: Error = network.host(port, false, 0, "campaign")
		if error != OK:
			_network_status(Words.t("创建失败 · %s") % error_string(error))


func _join() -> void:
	var port := _port()
	var address: String = lobby.get_node("Card/Stack/Fields/Address").text.strip_edges()
	if port > 0 and not address.is_empty():
		var error: Error = network.join(address, port)
		if error != OK:
			_network_status(Words.t("连接失败 · %s") % error_string(error))
	elif address.is_empty():
		_network_status(Words.t("请输入主机地址。"))


func _port() -> int:
	var value: String = lobby.get_node("Card/Stack/Fields/Port").text
	if value.is_valid_int() and int(value) > 0 and int(value) <= 65535:
		return int(value)
	_network_status(Words.t("端口应为 1 至 65535。"))
	return -1


func _network_status(message: String) -> void:
	message = Words.formatted(message)
	lobby.get_node("Card/Stack/Status").text = message


func _home() -> void:
	if solo:
		battle.reset_view_choice()
	game.game_configuration = _shared_rules
	solo = false
	_menu_section("root")
	on_network_page = false
	on_lab_page = OS.is_debug_build() and bool(state.get("lab", false))
	network.leave()
	if on_lab_page:
		lab_panel.show_form()


func open_developer_lab() -> void:
	if not OS.is_debug_build() or network.mode != "offline" or state.get("phase") != "menu":
		return
	on_network_page = false
	on_lab_page = true
	game.game_configuration = preload("res://data/phase6/game_configuration.tres")
	lab_panel.initialize(game.game_configuration)
	_render(game.snapshot())
	lab_panel.show_form()


func _start_lab(spec: Dictionary) -> void:
	if not on_lab_page or network.mode != "offline":
		return
	var errors: PackedStringArray = game.lab_validation_errors(spec)
	if not errors.is_empty():
		lab_panel.show_errors(errors)
		return
	on_lab_page = false
	if not game.start_lab(spec):
		on_lab_page = true
		_render(game.snapshot())
		lab_panel.show_errors(PackedStringArray([Words.t("实验未能启动，请检查当前配置。")]))


func _restart() -> void:
	if solo and game.run_mode=="campaign" and game.phase in ["won","lost"]:
		game.game_configuration=solo_difficulty.resolve(_shared_rules) if solo_difficulty else _shared_rules
	_submit(network.local_player if network.mode != "offline" else 0, "restart")


func _on_swap(from: Vector2i, to: Vector2i, player: int) -> void:
	if _modal_open():return
	pending_swap = {"from": from, "to": to, "side": player, "move": state.get("move_id", 0)}
	_submit(player, "swap", {"from": from, "to": to})


func _on_item_chosen(slot: int, player: int) -> void:
	if _modal_open():return
	if not battle.visible or state.get("locked", false):
		return
	var viewer: int = state.get("viewer", -1)
	if viewer >= 0 and viewer != player:
		return
	var inventory: Array = state.players[player].get("consumables", [])
	if slot < 0 or slot >= inventory.size() or inventory[slot].is_empty():
		return
	if battle.paired:
		battle.track_side(player)
		_clear_item_target(1 - player)
	var item := Art.item_details(inventory[slot], display_catalog)
	var target: String = item.get("target", "none")
	if target == "none":
		_clear_item_target(player)
		if not _submit(player, "use_item", {"slot": slot, "token": item.get("token", 0)}):
			_update_item_controls()
		return
	_clear_item_target(player)
	pending_items[player] = {
		"slot": slot, "token": item.get("token", 0), "id": item.id, "name": item.name, "target": target, "element": 0,
	}
	boards[player].set_item_target(target)
	_highlight_targets(player)
	_update_item_controls()


func _on_item_target(fields: Dictionary, player: int) -> void:
	var item := pending_items[player]
	if item.is_empty() or state.get("locked", false):
		return
	var payload := {"slot": item.slot, "token": item.token}
	payload.merge(fields)
	if item.id == "dye":
		payload.element = item.element
	if _submit(player, "use_item", payload):
		_clear_item_target(player)
		_update_item_controls()


func _on_item_element(element: int, player: int) -> void:
	if pending_items[player].get("id", "") == "dye":
		pending_items[player].element = element
		_highlight_targets(player)


func _highlight_targets(player: int) -> void:
	var item: Dictionary = pending_items[player]
	var board = boards[player]
	var other: Array = state.players[1 - player].get("board", [])
	for index in board.tiles.size():
		var cell: Dictionary = board.rendered_cells[index]
		var layers: Dictionary = cell.get("overlays", {})
		var blocked := layers.has("rock") or layers.has("vine")
		var legal := true
		match item.id:
			"seed":
				legal = not blocked and cell.get("special", "") == ""
			"compass":
				legal = not blocked and not layers.has("freeze")
			"dye":
				legal = not blocked and (layers.has("fog") or cell.element != item.element)
			"prism":
				legal = not blocked
				if other.size() > index:
					var opposite: Dictionary = other[index].get("overlays", {})
					legal = legal and not opposite.has("rock") and not opposite.has("vine")
		board.tiles[index].aim(true, legal)


func _on_item_canceled(player: int) -> void:
	_clear_item_target(player)
	_update_item_controls()


func _clear_item_target(player: int) -> void:
	pending_items[player] = {}
	boards[player].set_item_target("")


func _modal_open() -> bool:
	return guide.visible or options.visible or battle.get_node("Journal").visible or $ConfirmOverwrite.visible or $SaveError.visible

func _unhandled_input(event: InputEvent) -> void:
	if _modal_open() and not guide.visible: return
	if event is InputEventKey and event.pressed and not event.echo:
		if guide.visible and event.keycode in [KEY_ESCAPE, KEY_B]:
			guide.hide()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_B and state.phase in ["playing","shop","route","won","lost"]:
			_toggle_build()
			get_viewport().set_input_as_handled()
			return
	if guide.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		options.popup_centered()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and menu.is_visible_in_tree() and _menu_page != "root":
		_menu_section("root")
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and pending_items.any(func(item: Dictionary): return not item.is_empty()):
		for index in 2:
			_clear_item_target(index)
		_update_item_controls()
		get_viewport().set_input_as_handled()


func _on_route(index: int, player: int) -> void:
	if solo:
		_route_draft[player] = index
		_render(raw_snapshot)
		_save_run()
		return
	_submit(player, "route", {"index": index})


func _on_opening_relic(id: String, player: int) -> void:
	if solo:
		_relic_draft[player] = id
		_render(raw_snapshot)
		_save_run()
		return
	_submit(player, "opening_relic", {"id": id})


func _routes_ready() -> bool:
	return -1 not in _route_draft and (not state.get("opening_relic_selection", false) or "" not in _relic_draft)


func _confirm_routes() -> void:
	if not solo or _confirming or state.phase != "route" or not _routes_ready():
		return
	_confirming = true
	# Each accepted command may publish synchronously. Never resubmit its selection.
	for side in 2:
		if state.opening_relic_selection and state.players[side].opening_choice.is_empty():
			if not _submit(side, "opening_relic", {"id": _relic_draft[side]}):
				break
		if state.players[side].route_index < 0 and not _submit(side, "route", {"index": _route_draft[side]}):
			break
	_confirming = false
	_save_run()


func _confirm_shop() -> void:
	if not solo or _confirming or state.phase != "shop":
		return
	_confirming = true
	for side in 2:
		if not state.players[side].ready and not _submit(side, "ready"):
			break
	_confirming = false
	_save_run()


var shop_side:=0

func _switch_shop(index:int):
	if state.phase!="shop" or network.mode!="offline":return
	shop_side=index
	for i in 2:
		var screen=market.get_node("Stack/Shops/P%d"%i)
		screen.cancel()
		screen.visible=index==i

func _on_shop(action: String, payload: Dictionary, player: int) -> void:
	if _modal_open():return
	var accepted := _submit(player, action, payload)
	if not accepted and market.visible and market.get_node("Stack/Shops/P%d"%player).pending!="":
		market.get_node("Stack/Shops/P%d"%player).reject(Words.t("当前无法操作。"))
	if accepted and action in ["buy","sell","equip","unequip","refresh"]:
		_play_sound("buy")
		if action == "sell":
			score.cue("coin")


func _submit(player: int, action: String, payload: Dictionary = {}) -> bool:
	if network.mode == "offline":
		return game.submit(player, action, payload)
	return network.submit(player, action, payload)


func _render(snapshot: Dictionary) -> void:
	raw_snapshot = snapshot
	score.follow(snapshot)
	if Words.language == "en":
		snapshot = snapshot.duplicate()
		for field in ["catalog_ui", "players", "boss", "upcoming_boss", "lab_bosses"]:
			if snapshot.has(field):
				snapshot[field] = snapshot[field].duplicate(true)
				Words.localize(snapshot[field])
		snapshot.recent = Words.formatted(snapshot.get("recent", ""))
	state = snapshot
	display_catalog = snapshot.get("catalog_ui", {})
	var phase: String = snapshot.get("phase", "menu")
	var stage: int = snapshot.get("stage", 1)
	var count: int = snapshot.get("stage_count", 3)
	var campaign: bool = snapshot.get("run_mode", "quick") == "campaign"
	var lab: bool = snapshot.get("lab", false)
	var encounter := Art.encounter_code(snapshot) if campaign else str(stage)
	var current_boss: Dictionary = snapshot.get("boss", {})
	var upcoming_boss: Dictionary = snapshot.get("upcoming_boss", {})
	var viewer: int = snapshot.get("viewer", -1)
	var both: bool = snapshot.get("observe_both", viewer == -1)
	var config: Dictionary = snapshot.get("config", {})
	var counter: float = float(snapshot.get("counter_multiplier", config.get("counter_multiplier", Data.DEFAULTS.counter_multiplier)))
	var observe: CheckButton = top.get_node("Observe")
	observe.visible = network.mode != "offline" and phase == "playing"
	observe.disabled = network.mode != "host"
	observe.set_pressed_no_signal(both)
	top.get_node("Home").visible = on_lab_page or phase in ["route", "playing", "shop"]
	top.get_node("Home").text = Words.t("返回配置") if lab else Words.t("主菜单")
	var connection := (Words.t("单人冒险") if solo else Words.t("本地双人")) if viewer == -1 else Words.t("局域网 · ") + Art.player_name(viewer)
	var progression := Words.t("远征 %s · 第 %d / %d 场") % [encounter, stage, count] if campaign else Words.t("第 %d / %d 关") % [stage, count]
	top.get_node("Stage").text = Words.t("双人合作三消") if phase in ["menu", "waiting"] else progression + "   ·   " + connection
	if on_lab_page:
		top.get_node("Stage").text = Words.t("开发工具")
	elif lab:
		top.get_node("Stage").text = Words.t("构筑实验室 · 随机种子 %d") % int(snapshot.get("seed", 0))
	menu.visible = phase == "menu" and not on_network_page and not on_lab_page
	top.get_node("Presentation").visible = not menu.visible
	top.get_node("Stage").self_modulate.a = 0.0 if menu.visible else 1.0
	lab_panel.visible = phase == "menu" and on_lab_page
	lobby.visible = phase == "waiting" or (phase == "menu" and on_network_page)
	for entry: Button in lobby.get_node("Card/Stack/Buttons").get_children():
		entry.disabled = phase == "waiting"
	routes.visible = phase == "route"
	market.visible = phase == "shop"
	battle.visible = phase == "playing"
	top.get_node("Build").visible = phase in ["route","shop","won","lost"]
	if not battle.visible:
		$Cooperation.hide()
	$BuildButton.visible = battle.visible
	if phase in ["route","menu"]:
		last_stats = {}
	elif snapshot.get("wave",{}).has("multiplier"):
		last_stats = {"base":snapshot.wave.base,"factor":snapshot.wave.multiplier}
	if guide.visible and guide.mode == "build" and not snapshot.locked:
		if phase in ["route","shop","playing","won","lost"]:
			guide.show_build(snapshot,last_stats)
		else:
			guide.hide()
	shell.visible = not battle.visible
	$Backdrop.visible = shell.visible
	if shell.visible:
		$Backdrop.show_chapter(int(snapshot.get("chapter", 1)) if campaign else 1)
	outcome.visible = phase in ["won", "lost", "disconnected"]
	var allow_dual: bool = viewer == -1 and network.mode == "offline" and (solo or (lab and OS.is_debug_build()))
	if phase == "playing" and (previous_phase != "playing" or battle.solo_enabled != allow_dual):
		battle.switching_locked = false
		battle.dual_used = false
		battle.set_mode(allow_dual, solo and allow_dual and _prefer_dual)
		battle.dual_used = allow_dual and (solo or battle.paired)
	$BuildButton.position.y = 86 if battle.paired else 206
	if phase != previous_phase:
		if phase=="shop": shop_side=0
		if phase == "route":
			_route_draft = [-1, -1]
			_relic_draft = ["", ""]
		if phase == "menu" or (phase == "route" and stage == 1):
			run_peaks = [0, 0]
			longest_chain = 0
			relay_waves = 0
		animation_generation += 1
		for index in 2:
			_clear_item_target(index)
		if phase in ["route", "menu"] or previous_phase in ["won", "lost", "menu"]:
			messages.clear()
			battle.set_feed(messages)
			last_wave = ""
			last_move = -1
			last_board_event = -1
			last_session_relics = ""
		_cancel_motion()
		previous_visual_wave.clear()
		pending_swap.clear()
		if phase == "won" or (phase == "shop" and previous_phase == "playing"):
			_play_sound("win")
			if phase == "shop":
				score.cue("coin")
	previous_phase = phase
	var people: Array = snapshot.get("players", [])
	if phase == "route":
		var opening_enabled: bool = snapshot.get("opening_relic_selection", false)
		var hint := Words.t("各自选择守关者，然后进入 %s。") % encounter if campaign else Words.t("路线决定各自的守关者。双方选择完毕后进入第 %d 关。") % stage
		routes.get_node("Stack/Hint").text = Words.t("各自选路线和开局遗物，选择顺序不限。") if opening_enabled else hint
		_show_boss(routes.get_node("Stack/Boss"), upcoming_boss if current_boss.is_empty() else current_boss, not current_boss.is_empty())
		for index: int in people.size():
			var card = routes.get_node("Stack/Choices/P%d" % index)
			var showing: Dictionary = people[index]
			card.editable_draft = solo
			if solo:
				showing = showing.merged({"route_index": _route_draft[index], "opening_choice": _relic_draft[index]}, true)
			card.update_choices(index, showing, viewer < 0 or viewer == index,
				counter, opening_enabled, display_catalog, Art.guardian_chapter(current_boss, int(snapshot.get("chapter", 1))))
		routes.get_node("Stack/Confirm").visible = solo
		routes.get_node("Stack/Confirm").disabled = not _routes_ready()
		if solo:
			routes.get_node("Stack/Hint").text = Words.t("为 A、B 各选路线和开局遗物，可自由改选。") if opening_enabled else Words.t("请为两张棋盘分别选择守关者。")
	elif phase == "shop":
		if viewer>=0: shop_side=viewer
		elif previous_phase!="shop": shop_side=0
		for index in 2:
			var screen=market.get_node("Stack/Shops/P%d"%index)
			screen.visible=shop_side==index
			screen.animate_ui=not options.skip and not options.reduced
			screen.update_shop(index,people[index],viewer,stage,snapshot.get("refresh_cost",Data.DEFAULTS.refresh_cost),display_catalog,solo,upcoming_boss)
	elif phase == "playing":
		var background: Node = battle.get_node("Background")
		if background.has_method("show_chapter"):
			background.show_chapter(int(snapshot.get("chapter", 1)))
		battle.set_progress(Words.t("实验  ·  %d") % int(snapshot.get("seed", 0)) if lab else (encounter if campaign else "%d / %d" % [stage, count]))
		battle.set_leave_text(Words.t("返回配置") if lab else Words.t("主菜单"))
		battle.set_observation_control(network.mode != "offline", network.mode == "host", both)
		_render_battle(snapshot, people, viewer)
	elif outcome.visible:
		var content := outcome.get_node("Content")
		content.update_result(snapshot, phase != "disconnected")
		content.get_node("Stack/Again").text = Words.t("开始新一局")
		content.get_node("Stack/Home").text = Words.t("返回主菜单")
		if lab:
			_render_lab_result(snapshot, people)
		elif phase == "won":
			content.show_highlights(people, display_catalog, run_peaks, longest_chain, relay_waves, not options.skip and not options.reduced)


func _show_boss(label: Label, boss: Dictionary, active: bool = false) -> void:
	label.text = Art.boss_rule(boss, active)
	label.visible = not boss.is_empty()


func _render_lab_result(snapshot: Dictionary, people: Array) -> void:
	var stack := outcome.get_node("Content/Stack")
	var won: bool = snapshot.get("phase") == "won"
	stack.get_node("Heading").text = Words.t("实验成功") if won else Words.t("实验结束")
	stack.get_node("Details").text = Words.t("敌方剩余生命  A %d / %d   B %d / %d\n%s") % [
		people[0].remaining_hp, people[0].max_hp, people[1].remaining_hp, people[1].max_hp,
		_lab_metrics_text(snapshot.get("lab_metrics", {})),
	]
	stack.get_node("Rewards").hide()
	stack.get_node("Again").text = Words.t("重试同一配置")
	stack.get_node("Home").text = Words.t("返回实验配置")


func _lab_metrics_text(metrics: Dictionary) -> String:
	var peak: Array = metrics.get("peak_damage", [0, 0])
	var gold: Array = metrics.get("battle_gold", [0, 0])
	var text := Words.t("已结算 %d 次\n单次峰值　A %d / B %d\n最长 %d 波　跨盘 %d 次\n战斗金币　A %d / B %d\n累计伤害差 %d") % [
		int(metrics.get("turns", 0)),
		peak[0], peak[1], int(metrics.get("longest_chain", 0)), int(metrics.get("cross_triggers", 0)),
		gold[0], gold[1], int(metrics.get("damage_gap", 0)),
	]
	var cap := int(metrics.get("capped_turns", 0))
	var limit := int(metrics.get("limited_turns", 0))
	var saturation := int(metrics.get("saturated_turns", 0))
	if cap > 0 or limit > 0 or saturation > 0:
		text += Words.t("\n波次保护 %d · 效果保护 %d · 数值保护 %d") % [
			cap, limit, saturation,
		]
	return text


func _update_item_controls() -> void:
	if not battle.visible or state.get("players", []).size() != 2:
		return
	var locked: bool = state.get("locked", false)
	var focus: int = battle.focused_player
	var viewer: int = state.get("viewer", -1)
	if locked:
		for index in 2:
			_clear_item_target(index)
	if battle.paired:
		var count: int = state.get("consumable_slots", 0)
		for side in 2:
			dual.belts[side].update_player(state.players[side], count, locked or count == 0, pending_items[side], display_catalog)
			boards[side].set_input_enabled(not locked and pending_items[1 - side].is_empty())
		return
	var observes_partner := viewer >= 0 and viewer != focus
	var item := pending_items[focus]
	var slots: int = int(state.get("consumable_slots", 0))
	right_rail.update_player(state.players[focus], 3 if slots == 0 else slots,
		locked or observes_partner or slots == 0, item, display_catalog)


func _on_mode_change() -> void:
	$BuildButton.position.y = 86 if battle.paired else 206
	if not battle.visible or state.get("locked", false):
		return
	if solo:
		_prefer_dual = battle.paired
	# Presentation only. Do not replay the previous wave or issue a session command.
	for index in 2:
		if not battle.paired and index != battle.focused_player:
			_clear_item_target(index)
		boards[index].set_input_enabled(true)
	if battle.paired:
		for foe in dual.foes:
			foe.sync_next_view()
	else:
		enemy.sync_next_view()
		partner.sync_next_view()
	_update_battle_hud(state, state.players)
	battle._mirror_coordinates()


func _on_battle_focus(player: int) -> void:
	if not battle.visible:
		return
	_clear_item_target(1 - player)
	_resync_battle_view()


func _cancel_motion(retain_wave: bool = false) -> void:
	animation_generation += 1
	battle_effects.clear_effects(not retain_wave)
	dual.stop_feedback()
	voice.stop()
	accent.stop()
	right_rail.cancel_feedback()
	if left_rail.has_method("cancel_feedback"):
		left_rail.cancel_feedback()
	if enemy.has_method("cancel_feedback"):
		enemy.cancel_feedback()
	if partner.has_method("cancel_feedback"):
		partner.cancel_feedback()
	for board in boards:
		if board.has_method("reset_motion"):
			board.reset_motion()


func _resync_battle_view() -> void:
	_cancel_motion(true)
	if state.get("players", []).size() != 2:
		return
	for side in 2:
		_draw_board(side, state.players[side].get("board", []), not state.get("locked", false))
	_update_battle_hud(state, state.players)


func _update_battle_hud(snapshot: Dictionary, people: Array, delay_impact: bool = false) -> void:
	if battle.paired:
		if not delay_impact:
			_update_dual_hud(snapshot, people)
		_update_item_controls()
		return
	var focus: int = battle.focused_player
	var own: Dictionary = people[focus]
	var other: Dictionary = people[1 - focus]
	var turns: int = snapshot.get("stage_moves", 0)
	var counter: float = snapshot.get("counter_multiplier", Data.DEFAULTS.counter_multiplier)
	if not delay_impact:
		partner.show_target(1 - focus, other, display_catalog, turns)
	var bosses: Array = snapshot.get("lab_bosses", [])
	var chapter: int = 0 if snapshot.get("lab", false) else snapshot.get("chapter", 1)
	var boss: Dictionary = bosses[focus] if bosses.size() == 2 else snapshot.get("boss", {})
	var partner_boss: Dictionary = bosses[1 - focus] if bosses.size() == 2 else snapshot.get("boss", {})
	if partner.has_method("show_boss"):
		partner.show_boss(partner_boss, chapter)
	if not delay_impact:
		enemy.set_reduced_motion(options.reduced or options.skip)
		enemy.set_feedback_speed(_visual_speed(int(snapshot.get("wave", {}).get("index", 1))))
		if enemy.has_method("set_shake_enabled"):
			enemy.set_shake_enabled(options.shake and not options.skip)
		if partner.has_method("set_shake_enabled"):
			partner.set_shake_enabled(options.shake and not options.reduced and not options.skip)
		enemy.show_target(focus, own, display_catalog, turns, counter)
		enemy.show_boss(boss, chapter)
		left_rail.update_player(own, snapshot.get("base_steps", snapshot.get("steps", 0)),
			snapshot.get("bonus_steps", 0), display_catalog, snapshot.get("run_mode") == "campaign")
	_update_item_controls()


func _update_dual_hud(snapshot: Dictionary, people: Array) -> void:
	var bosses: Array = snapshot.get("lab_bosses", [])
	var chapter: int = 0 if snapshot.get("lab", false) else snapshot.get("chapter", 1)
	var base: int = snapshot.get("base_steps", snapshot.steps)
	var bonus: int = snapshot.get("bonus_steps", 0)
	dual.steps.update_player({}, base, bonus, display_catalog, snapshot.run_mode == "campaign")
	for side in 2:
		var foe = dual.foes[side]
		foe.set_feedback_speed(_visual_speed(snapshot.get("wave", {}).get("index", 1)))
		foe.show_target(side, people[side], display_catalog, snapshot.stage_moves, snapshot.counter_multiplier)
		foe.show_boss(bosses[side] if bosses.size() == 2 else snapshot.get("boss", {}), chapter)
		dual.packs[side].update_player(people[side], base, bonus, display_catalog, snapshot.run_mode == "campaign")
		dual.captions[side].text = (("A" if side==0 else "B")+" · "+Words.t("助战")) if people[side].defeated else Words.t("棋盘 A" if side==0 else "棋盘 B")


func _draw_board(side: int, cells: Array, interactive: bool, transition_speed: float = 0.0) -> void:
	var viewer: int = state.get("viewer", -1)
	if cells.is_empty():
		boards[side].set_input_enabled(false)
		return
	boards[side].show_board(cells, int(state.get("board_size", 10)), interactive and (viewer < 0 or viewer == side),
		state.get("shared_locked", []), state.get("run_mode") == "campaign", display_catalog, transition_speed)


func _render_battle(snapshot: Dictionary, people: Array, viewer: int) -> void:
	if people.size() != 2:
		return
	var locked: bool = snapshot.get("locked", false)
	battle.switching_locked = locked
	var move_id: int = snapshot.get("move_id", 0)
	var wave: Dictionary = snapshot.get("wave", {})
	var wave_index: int = wave.get("index", 0)
	var wave_key := "%d:%d" % [move_id, wave_index]
	var animate := not wave.is_empty() and wave_key != last_wave
	var start := locked and move_id != last_move and move_id > 0
	var old_focus: int = battle.focused_player
	battle.update_viewer(viewer, snapshot.get("observe_both", viewer < 0))
	if old_focus != battle.focused_player:
		_cancel_motion(true)

	if start:
		last_move = move_id
		status_timer = null
		previous_visual_wave = {}
		pending_swap.clear()
		_cancel_motion()
		relay_streak = 0
		score.cue("swap")
		if viewer >= 0 and snapshot.active_player == 1 - viewer and not snapshot.swap.is_empty():
			_coop_notice(Words.t("队友交换"))
	var swap: Dictionary = snapshot.get("swap", {})
	var tween_swap: bool = start and not options.skip and not swap.is_empty() and float(game.swap_time) > 0.0
	var animate_wave: bool = animate and not options.skip and float(game.wave_time) > 0.0
	var board_event_id: int = snapshot.get("board_event_id", -1)
	var new_events := board_event_id != last_board_event
	var transition := _visual_speed(maxi(1, wave_index)) if new_events and locked and not options.skip else 0.0
	_update_battle_hud(snapshot, people, animate_wave)
	for side in 2:
		var cells: Array = people[side].get("board", [])
		if tween_swap and boards[side].visible and not cells.is_empty():
			boards[side].set_input_enabled(false)
			boards[side].animate_swap(swap.from, swap.to, options.rate, true)
		elif not locked or wave.is_empty() or animate or new_events:
			var before: Array = wave.get("before", [[], []])
			_draw_board(side, before[side] if animate_wave and not before[side].is_empty() else cells, not locked, transition)
		else:
			boards[side].set_input_enabled(false)
	if battle.paired:
		if locked:
			for board in boards:
				board.show_marks([swap.from, swap.to] if wave.is_empty() and not swap.is_empty() else [])
		else:
			battle._mirror_coordinates()
			_update_item_controls()
	var training: Dictionary = snapshot.get("training", {})
	var guides: Array = [training.from, training.to] if not training.is_empty() and swap.is_empty() else []
	for board: PanelContainer in boards:
		board.set_guides(guides)
	var metrics: Dictionary = snapshot.get("lab_metrics", {})
	var debug_text := ""
	if snapshot.get("lab", false) and not metrics.is_empty():
		debug_text = _lab_metrics_text(metrics) + Words.t("\n\n完整实验数据\n") + JSON.stringify(metrics, "  ")
	battle.set_lab_stats(debug_text)
	if locked or status_timer == null:
		battle.set_notice(Words.t("交换高亮的两格") if not guides.is_empty() else str(snapshot.get("recent", "")))
	if new_events:
		last_board_event = board_event_id
		_record_effects(snapshot.get("board_events", []), _visual_speed(maxi(1, wave_index)), not options.skip)
	var relic_events: Array = snapshot.get("relic_events", [])
	var event_stamp := "%d:%d:%d" % [snapshot.get("phase_id", 0), move_id, relic_events.size()]
	if not relic_events.is_empty() and event_stamp != last_session_relics:
		last_session_relics = event_stamp
		_record_effects(relic_events, _visual_speed(maxi(1, wave_index)), not options.skip)
	if animate:
		last_wave = wave_key
		animation_generation += 1
		_animate_wave(wave, people, animation_generation, animate_wave)
	if not locked:
		animation_generation += 1
		battle.settle_switch()


func _animate_wave(wave: Dictionary, people: Array, generation: int, motion: bool) -> void:
	var removed: Array = wave.get("removed", [[], []])
	var totals: Array = wave.get("damage", wave.get("scores", [0, 0]))
	var totals_by_element: Array = wave.get("damage_by_element", [[], []])
	var untyped: Array = wave.get("untyped", [0, 0])
	var counts: Array = wave.get("removed_counts", [removed[0].size(), removed[1].size()])
	var index: int = wave.get("index", 1)
	var side: int = battle.focused_player
	var speed := _visual_speed(index)
	var delta := Events.wave_delta(wave, previous_visual_wave, side)
	var ally_delta := Events.wave_delta(wave, previous_visual_wave, 1 - side)
	previous_visual_wave = wave
	var effects: Array = wave.get("effects", [])
	var crossed := effects.any(func(e: Dictionary): return e.get("source",-1) in [0,1] and e.get("target",-1)==1-e.source)
	longest_chain = maxi(longest_chain, index)
	for player in 2:
		run_peaks[player] = maxi(run_peaks[player], totals[player])
	if crossed:
		relay_waves += 1
		relay_streak += 1
		score.cue("relay",1.0+0.04*mini(relay_streak,6))

	var frame: Rect2 = boards[side].get_global_rect()
	battle.set_notice(Words.t("第 %d 波  ·  累计伤害 A %d / B %d") % [index, totals[0], totals[1]])
	var anchor := Vector2(battle.size.x * 0.5, dual.cue_height) if battle.paired else Vector2(frame.end.x + 165.0, frame.position.y - 102.0)
	battle_effects.present_chain(index, delta.total + ally_delta.total if battle.paired else delta.total, crossed, anchor, speed)
	if crossed:
		var arrows := PackedStringArray()
		for effect in effects:
			if effect.get("source",-1) in [0,1] and effect.get("target",-1)==1-effect.source:
				var arrow := "A → B" if effect.source==0 else "B → A"
				if arrow not in arrows:
					arrows.append(arrow)
		battle_effects.relay.text = ("A ↔ B" if arrows.size()>1 else " ".join(arrows))+"  "+Words.t("双盘共鸣 ×%d") % relay_streak
	var summary := Words.t("第 %d 波 · A 消除 %d / B 消除 %d\n本步累计伤害 A %d / B %d") % [index, counts[0], counts[1], totals[0], totals[1]]
	for player in 2:
		var detail := Art.damage_breakdown(totals_by_element[player], untyped[player], false, display_catalog)
		if not detail.is_empty():
			summary += "\n%s  %s" % ["A" if player == 0 else "B", detail]
	_add_message(summary, false)
	_record_effects(effects, speed, motion)
	if not options.skip:
		var level: int = presentation.tier(index)
		_play_sound("cross" if crossed else "clear", true, 1.0 + level * pitch_per_tier)
		if level > presentation.tier(index - 1):
			_play_accent("clear" if crossed else "cross", 1.0 + level * accent_lift)
	if not motion:
		return

	var prep: float = presentation.clear_prepare + presentation.clear_shrink
	if clear_hold_seconds > 0.0:
		prep = clear_hold_seconds
	var seconds := prep / speed
	var budget := _wave_interval(index, float(game.wave_time))
	seconds = minf(seconds, budget * 0.47)
	var visible_sides := [0, 1] if battle.paired else [side]
	var samples := {}
	for player: int in visible_sides:
		samples[player] = _wave_samples(wave, player, removed[player])
		boards[player].animate_clear(removed[player], maxf(speed, prep / maxf(0.02, seconds)))
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
	if generation != animation_generation or not battle.visible:
		return
	var heavy: bool = maxi(delta.damage, ally_delta.damage if battle.paired else 0) >= 1000 and options.shake and not options.reduced
	var pause: float = presentation.heavy_hit_pause if heavy else 0.0
	var travel := maxf(0.015, minf((presentation.attack_time + pause) / speed, budget - seconds - 0.025))
	for player: int in visible_sides:
		var fx = dual.secondary if battle.paired and player == 1 else battle_effects
		var hit: Dictionary = delta if player == side else ally_delta
		var sample: Dictionary = samples[player]
		fx.scatter(sample.points, index, speed, sample.centers)
		var middle: Vector2 = boards[player].get_global_rect().get_center()
		var destination: Vector2 = dual.foes[player].impact_center() if battle.paired else enemy.impact_center()
		fx.attack(hit, sample.centers, middle, destination, travel, func():
			if generation != animation_generation or not battle.visible:
				return
			if player == side:
				_update_battle_hud(state, state.players)
				if not battle.paired and int(ally_delta.damage) > 0:
					battle_effects.partner_hit(partner.impact_center(), int(ally_delta.damage), speed)
			if int(hit.damage) > 0:
				score.cue("strike",0.9 + 0.07*hit.elements.find(hit.elements.max()))
		)
		if hit.gold > 0:
			var purse = dual.packs[player] if battle.paired else left_rail
			fx.gold_link(sample.gold if sample.gold != NO_POINT else middle, purse.coin_center(), hit.gold, speed)
			score.cue("coin")
	var drops: Array = wave.get("drops", [[], []])
	var after_drop: Array = wave.get("after_drop", [[], []])
	var drop_speed := maxf(speed * 1.18, (presentation.tile_drop_max + presentation.tile_land_time)
		/ maxf(0.04, budget - seconds))
	for player in 2:
		var cells: Array = people[player].get("board", [])
		_draw_board(player, after_drop[player] if not after_drop[player].is_empty() else cells, false)
		if boards[player].visible and not cells.is_empty():
			boards[player].show_drops(drops[player], drop_speed)
	await get_tree().create_timer(minf(0.14 / speed, budget * 0.42)).timeout
	if generation == animation_generation and (not drops[0].is_empty() or not drops[1].is_empty()):
		score.cue("land",1.0,-17)
	if generation != animation_generation or not battle.visible:
		return
	for player in 2:
		_draw_board(player, people[player].get("board", []), false, speed)


func _wave_samples(wave: Dictionary, side: int, coords: Array) -> Dictionary:
	var width: int = state.get("board_size", 10)
	var before: Array = wave.get("before", [[], []])[side]
	var points: Array = []
	var totals := {}
	var counts := {}
	var gold_point := NO_POINT
	for cell: Vector2i in coords:
		var offset := cell.y * width + cell.x
		if offset not in range(before.size()):
			continue
		var tile: Dictionary = before[offset]
		var obscured: bool = tile.get("overlays", {}).has("fog")
		var element: int = -1 if obscured else tile.get("element", -1)
		var point: Vector2 = boards[side].cell_center(cell)
		points.append({"element": element, "point": point})
		if element >= 0:
			totals[element] = totals.get(element, Vector2.ZERO) + point
			counts[element] = counts.get(element, 0) + 1
		if tile.get("special") == "gold":
			gold_point = point
	for element in totals:
		totals[element] /= counts[element]
	return {"points": points, "centers": totals, "gold": gold_point}


func _record_effects(effects: Array, speed: float, motion: bool) -> void:
	var side: int = battle.focused_player
	if motion:
		score.proc(effects,speed)
	var reports := {}
	var relics := [[], []]
	var animated := {}
	var casts := {}
	var broke_obstacle := false
	for effect: Dictionary in effects:
		var report := _effect_label(effect)
		if not reports.has(report):
			_add_message(report, false)
			reports[report] = true
		var relic: String = effect.get("relic", "")
		var relic_side: int = effect.get("source", -1)
		if relic_side in [0, 1] and (relic_side == side or battle.paired) and not relic.is_empty() and relic not in relics[relic_side]:
			relics[relic_side].append(relic)
		if int(effect.get("target", -1)) == side and effect.get("kind") in ["obstacle", "obstacle_hit"]:
			broke_obstacle = broke_obstacle or int(effect.get("remaining", 1)) == 0
		if motion and effect.get("kind") == "enemy" and effect.get("action") == "applied":
			var side_casting: int = effect.get("target", -1)
			if not casts.has(side_casting):
				casts[side_casting] = true
				var avatar: Control = dual.foes[side_casting] if battle.paired and side_casting in [0, 1] else (enemy if side_casting == side else partner)
				if avatar.has_method("play_cast"):
					avatar.play_cast(speed)
		if motion and animated.size() < presentation.max_effect_marks:
			_draw_effect(effect, side, speed, animated)
	battle.set_feed(messages)
	if motion and battle.paired:
		for player in 2:
			dual.packs[player].play_relics(relics[player], speed)
	elif motion and not relics[side].is_empty():
		left_rail.play_relics(relics[side], speed)
	if motion and (broke_obstacle or not relics[0].is_empty() or not relics[1].is_empty()):
		_play_accent("clear" if broke_obstacle else "cross", 0.76 if broke_obstacle else 1.22)


func _draw_effect(effect: Dictionary, side: int, speed: float, seen: Dictionary) -> void:
	var source: int = effect.get("source", -1)
	var target: int = effect.get("target", -1)
	var kind: String = effect.get("kind", "")
	var origin_cell: Vector2i = effect.get("origin", Events.NO_CELL)
	var target_cell: Vector2i = effect.get("coord", Events.NO_CELL)
	if battle.paired and target in [0, 1]:
		side = target
	var origin := _cell_point(source, origin_cell) if source == side or (battle.paired and source in [0, 1]) else NO_POINT
	var destination := _cell_point(side, target_cell) if target == side else NO_POINT
	var art_key: String = effect.get("special", "")
	var category: StringName = &"enhancement_fx"
	if kind in ["obstacle", "obstacle_hit"]:
		if int(effect.get("remaining", 1)) != 0:
			if destination != NO_POINT:
				boards[side].pulse_at([target_cell], Color(1.14, 1.12, 1.0))
			return
		category = &"obstacle_fx"
		art_key = effect.get("obstacle", "")
	elif kind == "enemy":
		art_key = effect.get("skill", "")
		category = &"obstacle_fx" if effect.get("action") == "expired" else &"obstacles"
		if art_key == "dye" or art_key == "confusion":
			category = &"enhancement_fx"
			art_key = "mirror" if art_key == "dye" else "twin"
	elif kind == "cleanse" and not art_key.is_empty():
		category = &"obstacle_fx"
	elif art_key.is_empty() and kind in ["dye", "growth", "stamp"]:
		art_key = "growth" if kind in ["growth", "stamp"] else "mirror"
	var crossed := source >= 0 and target >= 0 and source != target
	if crossed:
		art_key = art_key if art_key in ["twin", "mirror", "growth", "infection", "echo", "bomb"] else "twin"
		var relay_key := "cross/%d/%s" % [source, art_key]
		if seen.has(relay_key):
			return
		seen[relay_key] = true
		var ally: Vector2 = boards[source].get_global_rect().get_center() if battle.paired else partner.impact_center()
		var board_point: Vector2 = boards[side].get_global_rect().get_center()
		if battle.paired:
			battle_effects.board_transfer(art_key, origin if origin != NO_POINT else ally,
				destination if destination != NO_POINT else board_point, speed)
		else:
			battle_effects.relay_link(art_key, origin if origin != NO_POINT else (board_point if source == side else ally),
				destination if destination != NO_POINT else (board_point if target == side else ally), speed)
		if destination != NO_POINT:
			boards[side].pulse_at([target_cell], Color(1.16, 1.2, 1.23))
			if kind == "growth":
				battle_effects.growth_amount(destination, int(effect.get("amount", 0)))
		return
	var point := origin if art_key == "bomb" and origin != NO_POINT else destination
	if point == NO_POINT or art_key.is_empty() or art_key == "gold":
		return
	var key := "%s/%s/%s" % [category, art_key, str(point)]
	if seen.has(key):
		return
	seen[key] = true
	if category == &"enhancement_fx" and art_key in ["growth", "infection"] and origin != NO_POINT and origin != destination:
		battle_effects.relay_link(art_key, origin, destination, speed)
	if kind in ["growth", "dye"]:
		boards[side].pulse_at([target_cell], Color(1.16, 1.24, 1.1) if kind == "growth" else Color(1.17, 1.12, 1.25))
	battle_effects.effect_mark(category, art_key, point, speed)
	if kind == "growth":
		battle_effects.growth_amount(point, int(effect.get("amount", 0)))


func _cell_point(side: int, cell: Vector2i) -> Vector2:
	var point: Vector2 = boards[side].cell_center(cell)
	return point if point.is_finite() else NO_POINT


func _effect_label(effect: Dictionary) -> String:
	var id: String = effect.get("relic", "")
	var kind: String = effect.get("kind", "")
	var elements: int = effect.get("element", -1)
	var special: String = effect.get("special", "")
	var amount: int = int(effect.get("amount", 0))
	if kind == "enemy" or kind == "obstacle" or effect.has("item"):
		return _campaign_event_label(effect)
	var element_name := Art.element_name(elements, display_catalog)
	var phrase: String = {
		"dye": Words.t("染为") + (element_name if not element_name.is_empty() else Words.t("新元素")),
		"force": Words.t("标记下一波移除"),
		"stamp": Words.t("赋予") + Art.special_name(special, display_catalog) if not special.is_empty() else Words.t("赋予强化"),
		"gold": Words.t("获得 %d 金币") % amount,
		"sharp": Words.t("本格基础伤害 %+d") % amount,
		"growth": Words.t("基础伤害 %+d") % amount,
		"echo": Words.t("追加本格基础伤害 %d") % amount,
		"infection": Words.t("传播感染"),
		"obstacle_hit": Words.t("削弱障碍"),
		"cleanse": Words.t("解除障碍或异常"),
		"charge": Words.t("蓄力"),
		"release": Words.t("释放蓄力"),
	}.get(kind, kind)
	if kind == "relic_proc" or (kind.is_empty() and effect.has("op")):
		phrase = Art.relic_effect_text(effect)
	var fallback := Art.special_name(special, display_catalog) if not special.is_empty() else id
	var effect_name: String = Art.relic_info(id, display_catalog).get("name", fallback)
	var source: int = effect.get("source", 0)
	var target: int = effect.get("target", 1 - source)
	var coord: Vector2i = effect.get("coord", Vector2i(-1, -1))
	var detail := Art.coord_label(coord) + " · " + phrase if coord.x >= 0 else phrase
	return "%s → %s  %s\n%s" % [
		"A" if source == 0 else "B", "A" if target == 0 else "B", effect_name,
		detail,
	]


func _campaign_event_label(event: Dictionary) -> String:
	var kind: String = event.get("kind", "")
	var target: int = int(event.get("target", event.get("source", 0)))
	var coord: Vector2i = event.get("coord", Vector2i(-1, -1))
	var viewer: int = state.get("viewer", -1)
	var visible_target: bool = state.get("observe_both", viewer < 0) or target == viewer
	var where := " · " + Art.coord_label(coord) if visible_target and coord.x >= 0 else ""
	if kind == "obstacle":
		var obstacle: String = event.get("obstacle", "")
		var obstacle_name: String = Art.Campaign.SKILLS.get(obstacle, {}).get("name", obstacle)
		var layers: int = event.get("remaining", 0)
		var progress := Words.t("破坏") if layers == 0 else Words.t("剩余 %d 层") % layers
		var origin: Vector2i = event.get("origin", coord)
		if visible_target and origin.x >= 0 and origin != coord:
			progress = Words.t("邻格消除 → ") + progress
		var from: int = event.get("source", target)
		return "%s → %s · %s%s · %s" % [Art.player_name(from), Art.player_name(target), Words.t(obstacle_name), where, progress]
	if event.has("item"):
		var id: String = event.get("item", event.get("id", ""))
		var item_name: String = Art.item_details({"id": id}, display_catalog).get("name", Words.t("消耗品"))
		var from: int = event.get("source", target)
		var party := Art.player_name(from)
		if from != target:
			party += " → " + Art.player_name(target)
		var element: int = event.get("element", -1)
		var detail: String = {
			"shuffle": Words.t("重排可移动方块"), "obstacle_hit": Words.t("破坏障碍"), "force": Words.t("移除方块"),
			"compass": Words.t("交换两格"), "stamp": Words.t("赋予生长"), "extra_step": Words.t("共享步数 +1"),
		}.get(kind, "")
		if kind == "dye":
			var label := Art.element_name(element, display_catalog)
			detail = Words.t("染为 ") + label if visible_target and not label.is_empty() else Words.t("改变元素")
		return "%s · %s%s%s" % [party, item_name, where, " · " + detail if not detail.is_empty() else ""]
	var skill: String = event.get("skill", "")
	var skill_name: String = Art.Campaign.SKILLS.get(skill, {}).get("name", skill)
	var action: String = event.get("action", "applied")
	var verb: String = {"applied": Words.t("施放"), "expired": Words.t("结束"), "spread": Words.t("蔓延")}.get(action, action)
	return "%s · %s%s%s" % [Art.player_name(target), Words.t(skill_name), verb, where]


func _add_message(line: String, refresh: bool = true) -> void:
	messages.append(line)
	if messages.size() > 18:
		messages.pop_front()
	if refresh:
		battle.set_feed(messages)


func _rejected(player: int, reason: String) -> void:
	reason = Words.formatted(reason)
	if battle.visible:
		if int(pending_swap.get("move", -1)) == int(state.get("move_id", 0)) and pending_swap.get("side") == player:
			if not options.skip and boards[player].visible and not state.get("locked", false):
				boards[player].animate_swap(pending_swap.from, pending_swap.to, options.rate, false)
				if battle.paired:
					boards[1 - player].animate_swap(pending_swap.from, pending_swap.to, options.rate, false)
			pending_swap.clear()
		battle.set_notice(reason)
		_add_message(reason)
		_play_sound("invalid")
		status_timer = get_tree().create_timer(2.3)
		var token := status_timer
		await token.timeout
		if status_timer == token:
			status_timer = null
			if battle.visible and not state.get("locked", false):
				battle.set_notice(state.get("recent", Words.t("请选择一组相邻方块")))
	elif lobby.visible:
		_network_status(reason)
	elif market.visible:
		market.get_node("Stack/Shops/P%d"%shop_side).reject(reason)
	elif routes.visible:
		routes.get_node("Stack/Hint").text = reason


func _play_sound(id: String, effect_channel: bool = false, pitch: float = 1.0) -> void:
	if DisplayServer.get_name() == "headless" or options.volume <= 0.0:
		return
	var now := Time.get_ticks_msec()
	if effect_channel and now - int(last_audio.get(id, -500)) < 95:
		return
	last_audio[id] = now
	if not sound_cache.has(id):
		sound_cache[id] = load("res://assets/sfx/" + id + ".ogg")
	var channel: AudioStreamPlayer = voice if effect_channel else sfx
	channel.volume_db = linear_to_db(maxf(0.001, float(options.volume))) - (16.0 if effect_channel else 10.0)
	channel.pitch_scale = pitch
	channel.stream = sound_cache[id]
	channel.play()


func _play_accent(id: String, pitch: float) -> void:
	if DisplayServer.get_name() == "headless" or options.volume <= 0.0:
		return
	var now := Time.get_ticks_msec()
	if now - int(last_audio.get("accent", -500)) < 145:
		return
	last_audio["accent"] = now
	if not sound_cache.has(id):
		sound_cache[id] = load("res://assets/sfx/" + id + ".ogg")
	accent.volume_db = linear_to_db(maxf(0.001, float(options.volume))) - 22.0
	accent.pitch_scale = pitch
	accent.stream = sound_cache[id]
	accent.play()







