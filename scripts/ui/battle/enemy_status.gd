extends Control

const Art = preload("res://scripts/ui/game_art.gd")

@export var skill_capsule: PackedScene = preload("res://scenes/battle/SkillCapsule.tscn")
@export var bar_width := 280.0
@export var center_offset := 0.0
@export var capsule_gap := 9.0
@export var name_color := Color("#4f311e")
@export var hp_color := Color("#fff4d5")
@export var defeated_color := Color("#686653")
@export var skill_color := Color("#54351f")
@export var urgent_color := Color("#9b3f2b")
@export var boss_color := Color("#783923")
@export_range(0.0, 0.6, 0.01) var meter_duration := 0.18

var _meter: Tween
var _target_key := ""
var _goal := -1.0
var _reduced_motion := false
var _feedback_speed := 1.0

@onready var element_icon: TextureRect = $Heading/Element
@onready var name_label: Label = $Heading/Name
@onready var hp_label: Label = $Heading/HP
@onready var health: Control = $Life
@onready var skills_label: Label = $Rules/Skills
@onready var boss_label: Label = $Rules/Boss


const Words = preload("res://scripts/ui/words.gd")

func show_target(index: int, player: Dictionary, catalog: Dictionary, stage_moves: int, counter_multiplier: float) -> void:
	var element: int = player.get("element", -1)
	var status := vitals(player)
	var weakened := Art.counter_name(element, catalog)
	var name_text := Art.monster_name(element, catalog, player.get("monster_name", ""))
	var details := "%s · %s" % [name_text, Art.element_name(element, catalog)]
	if not weakened.is_empty():
		details += Words.t("\n%s克制 ×%s") % [weakened, String.num(counter_multiplier, 2)]
	var values: Array = player.get("damage_by_element", [])
	details += Words.t("\n累计伤害 %d") % status.damage
	var breakdown := Art.damage_breakdown(values, player.get("untyped_damage", 0), false, catalog)
	if not breakdown.is_empty():
		details += "\n" + breakdown
	name_label.text = name_text
	name_label.tooltip_text = details
	name_label.add_theme_color_override("font_color", defeated_color if status.defeated else name_color)
	element_icon.texture = Art.element_art(element, catalog)
	element_icon.modulate = Color.WHITE
	element_icon.tooltip_text = details
	hp_label.text = "%d / %d" % [status.left, status.maximum]
	hp_label.tooltip_text = (Words.t("敌人已击败\n") if status.defeated else Words.t("敌人生命\n")) + details
	hp_label.add_theme_color_override("font_color", hp_color)
	health.tooltip_text = hp_label.tooltip_text
	_set_health("%d/%d/%d" % [index, element, status.maximum], float(status.left) / maxi(1, status.maximum))
	var skills := skill_countdowns(player, stage_moves)
	var key := str([skills, status.defeated])
	if _skill_key == key:
		return
	_skill_key = key
	skills_label.text = Words.t("已击败") if status.defeated else Art.skill_summary(skills, true)
	skills_label.tooltip_text = Art.skill_details(skills)
	for child in $Rules.get_children():
		if child is PanelContainer:
			$Rules.remove_child(child)
			child.queue_free()
	var badges := 0
	for skill: Dictionary in skills:
		if status.defeated or badges >= 2:
			break
		_add_skill(skill)
		badges += 1
	health.size.x = bar_width
	$Heading.size.x = bar_width
	var strip: float = $Rules.get_combined_minimum_size().x + capsule_gap if badges else 0.0
	var x: float = (get_parent().size.x - bar_width - strip) * 0.5 + center_offset
	health.position.x = x
	$Heading.position.x = x
	$Rules.position.x = x + bar_width + capsule_gap
	$Rules.visible = badges > 0


var _skill_key := ""


func _add_skill(skill: Dictionary) -> void:
	var panel: PanelContainer = skill_capsule.instantiate()
	panel.tooltip_text = skills_label.tooltip_text
	var icon: TextureRect = panel.get_node("Row/Icon")
	var id: String = skill.get("id", "")
	icon.texture = Art.asset(&"obstacles", id)
	if icon.texture == null:
		icon.texture = Art.consumable_art("dye" if id == "dye" else "chaos_dice")
	var counter: Label = panel.get_node("Row/Count")
	counter.text = str(skill.next_in)
	counter.add_theme_color_override("font_color", urgent_color if int(skill.next_in) == 1 else skill_color)
	$Rules.add_child(panel)


func show_boss(boss: Dictionary, guardian: int = 1) -> void:
	boss_label.text = str(boss.get("name", ""))
	boss_label.tooltip_text = Art.boss_rule(boss, true)
	var detail := hp_label.tooltip_text
	if not boss.is_empty():
		detail = detail.replace(name_label.text + " · ", Art.guardian_name(guardian) + " · ")
		detail = Words.t("首领 · ") + boss_label.tooltip_text + "\n" + detail
	if not skills_label.tooltip_text.is_empty():
		detail += "\n" + skills_label.tooltip_text
	hp_label.tooltip_text = detail
	health.tooltip_text = detail
	$"../Avatar".mouse_filter = Control.MOUSE_FILTER_PASS
	$"../Avatar".tooltip_text = detail


func sync_next_view() -> void:
	_target_key = ""


func _set_health(key: String, fraction: float) -> void:
	if is_equal_approx(_goal, fraction) and _target_key == key:
		return
	if _meter:
		_meter.kill()
	_goal = fraction
	if _target_key != key or meter_duration <= 0.0 or _reduced_motion:
		health.value = fraction
	else:
		_meter = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_meter.tween_property(health, "value", fraction, meter_duration / maxf(0.25, _feedback_speed))
	_target_key = key


func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	if enabled:
		finish_meter()


func finish_meter() -> void:
	if _meter:
		_meter.kill()
	if _goal >= 0.0:
		health.value = _goal


func set_feedback_speed(speed: float) -> void:
	_feedback_speed = speed


static func vitals(player: Dictionary) -> Dictionary:
	var damage: int = player.get("damage", player.get("score", 0))
	var maximum: int = player.get("max_hp", player.get("target", 0))
	var left: int = player.get("remaining_hp", maxi(0, maximum - damage))
	return {"damage": damage, "maximum": maximum, "left": left, "defeated": maximum > 0 and left == 0}


static func skill_countdowns(player: Dictionary, stage_moves: int) -> Array[Dictionary]:
	var pending: Array[Dictionary] = []
	for skill: Dictionary in player.get("enemy_skills", []):
		var copy := skill.duplicate()
		if not copy.has("next_in"):
			var cadence: int = copy.get("every", 0)
			copy.next_in = cadence - posmod(stage_moves, cadence) if cadence > 0 else 0
		pending.append(copy)
	return pending
