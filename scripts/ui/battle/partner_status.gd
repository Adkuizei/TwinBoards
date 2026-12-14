extends PanelContainer

signal switch_requested

const Art = preload("res://scripts/ui/game_art.gd")
const Vitals = preload("res://scripts/ui/battle/enemy_status.gd")

@export var title_color := Color("#543520")
@export var hp_color := Color("#4e3220")
@export var state_color := Color("#745135")
@export var defeated_color := Color("#66624b")
@export var panel_skin: StyleBox = preload("res://scenes/battle/Partner.tres")

var _switch_enabled := false
var _target_details := ""
var _portrait_name := ""
var _boss_chapter := 0
var _element := -1
var _catalog: Dictionary = {}
var _defeated := false
var _last_hp := -1
var _side := -1
var _reduced := false
var _meter: Tween
var _goal := 1.0
var _boss_tip := ""
@export var meter_duration := 0.18

@onready var title: Label = $Body/Info/Title
@onready var health: Control = $Body/Info/Life
@onready var hp: Label = $Body/Info/Values/HP
@onready var state_label: Label = $Body/Info/Values/State
@onready var switch: Button = $Switch


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	var skin := panel_skin if panel_skin != null else Art.panel_skin("counter", 24.0, Vector4(10, 7, 10, 7))
	if skin != null:
		add_theme_stylebox_override("panel", skin)
	switch.pressed.connect(func(): switch_requested.emit())
	set_switch_enabled(_switch_enabled)


func sync_next_view() -> void:
	_side = -1


func show_target(index: int, player: Dictionary, catalog: Dictionary = {}, stage_moves: int = 0) -> void:
	var element: int = player.get("element", -1)
	var status := Vitals.vitals(player)
	var hit: bool = _side == index and _element == element and status.left < _last_hp
	_side = index
	_last_hp = status.left
	_element = element
	_catalog = catalog
	_defeated = status.defeated
	var skills := Vitals.skill_countdowns(player, stage_moves)
	var enemy := Art.monster_name(element, catalog, player.get("monster_name", ""))
	_portrait_name = enemy
	title.text = Words.t("队友 %s · %s") % ["A" if index == 0 else "B", enemy]
	title.add_theme_color_override("font_color", title_color)
	$Body/Portrait.show_avatar(element, catalog, status.defeated, _boss_chapter)
	hp.text = "%d / %d" % [status.left, status.maximum]
	hp.add_theme_color_override("font_color", defeated_color if status.defeated else hp_color)
	_goal = float(status.left) / maxi(1, status.maximum)
	if hit and not _reduced:
		if _meter:
			_meter.kill()
		_meter = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_meter.tween_property(health, "value", _goal, meter_duration)
		$Body/Portrait.play_hit(1.0, false)
	elif not _meter or not _meter.is_running():
		health.value = _goal
	if status.defeated:
		hp.text = Words.t("助战中 ✓")
	state_label.text = Words.t("助战") if status.defeated else Words.t("迎战中")
	state_label.add_theme_color_override("font_color", defeated_color if status.defeated else state_color)
	if not status.defeated and not skills.is_empty():
		var next: Dictionary = skills.front()
		for skill: Dictionary in skills:
			if skill.next_in < next.next_in:
				next = skill
		state_label.text = Words.t("%s %d步") % [next.get("name", ""), next.next_in]
		if int(next.next_in) == 1:
			state_label.add_theme_color_override("font_color", Color("#a44632"))
	_target_details = Words.t(" · %s\n敌人生命 %s · %s") % [Art.element_name(element, catalog), hp.text, state_label.text]
	if not status.defeated and not skills.is_empty():
		_target_details += "\n" + Art.skill_details(skills)
	var equipped := PackedStringArray()
	for id: String in player.get("relics", []):
		if not id.is_empty():
			equipped.append(Art.relic_info(id, catalog).get("name", id))
	if not equipped.is_empty():
		_target_details += Words.t("\n遗物  ") + " · ".join(equipped)
	_sync_tooltip()


func show_boss(boss: Dictionary, chapter: int = 1) -> void:
	_boss_tip = "\n" + Art.boss_rule(boss, true) if not boss.is_empty() else ""
	var next_chapter := Art.guardian_chapter(boss, chapter)
	if _boss_chapter != next_chapter:
		_boss_chapter = next_chapter
		$Body/Portrait.show_avatar(_element, _catalog, _defeated, _boss_chapter)
	_sync_tooltip()


func impact_center() -> Vector2:
	return $Body/Portrait.get_global_rect().get_center()


func play_cast(speed: float = 1.0) -> void:
	$Body/Portrait.play_cast(speed)


func set_reduced_motion(enabled: bool) -> void:
	_reduced = enabled
	$Body/Portrait.set_reduced_motion(enabled)


func set_shake_enabled(enabled: bool) -> void:
	$Body/Portrait.set_shake_enabled(enabled)


func cancel_feedback() -> void:
	if _meter:
		_meter.kill()
	health.value = _goal
	$Body/Portrait.reset_motion()


func set_switch_enabled(enabled: bool) -> void:
	_switch_enabled = enabled
	if not is_node_ready():
		return
	switch.disabled = not enabled
	switch.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	switch.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	$Body/Hint.visible = enabled
	_sync_tooltip()


func _sync_tooltip() -> void:
	var shown_name := Art.guardian_name(_boss_chapter) if _boss_chapter else _portrait_name
	tooltip_text = shown_name + _target_details + _boss_tip
	switch.tooltip_text = tooltip_text + Words.t("\n点击或按 Tab 切换棋盘") if _switch_enabled else ""
