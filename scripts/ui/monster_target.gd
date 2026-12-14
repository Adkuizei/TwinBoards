extends PanelContainer

const Art = preload("res://scripts/ui/game_art.gd")
var previous_damage := -1
var previous_element := -1
var strike: Tween


const Words = preload("res://scripts/ui/words.gd")

func update_target(player: Dictionary, counter_multiplier: float, catalog: Dictionary = {}) -> void:
	var element: int = player.get("element", -1)
	var damage: int = player.get("damage", player.get("score", 0))
	var max_hp: int = player.get("max_hp", player.get("target", 0))
	var remaining_hp: int = player.get("remaining_hp", maxi(0, max_hp - damage))
	var beaten := max_hp > 0 and remaining_hp == 0
	$Row/Art.texture = Art.monster_art(element, catalog)
	$Row/Art.modulate = Color(0.56, 0.65, 0.75, 0.66) if beaten else Color.WHITE
	var name_text := Art.monster_name(element, catalog, player.get("monster_name", ""))
	$Row/Info/Name.text = "%s · %s" % [name_text, Art.element_name(element, catalog)] if element >= 0 else Words.t("等待遭遇")
	$Row/Info/Name.add_theme_color_override("font_color", Art.element_color(element, catalog))
	var hint := Words.t("已造成 %d 伤害") % damage
	if beaten:
		hint += Words.t(" · 已击败")
	elif element >= 0 and counter_multiplier != 1.0:
		var counter := Art.counter_name(element, catalog)
		if not counter.is_empty():
			hint += Words.t(" · %s克制 ×%s") % [counter, str(counter_multiplier)]
	$Row/Info/Hint.text = hint
	$Row/Info/Life.max_value = maxi(1, max_hp)
	$Row/Info/Life.value = remaining_hp
	$Row/Score.text = Words.t("生命\n%d / %d") % [remaining_hp, max_hp]
	var element_damage: Array = player.get("damage_by_element", [0, 0, 0, 0, 0])
	var breakdown := Art.damage_breakdown(element_damage, player.get("untyped_damage", 0), true, catalog)
	$Row/Info/Breakdown.text = breakdown
	$Row/Info/Breakdown.tooltip_text = Words.t("累计元素伤害\n") + breakdown
	var skills: Array = player.get("enemy_skills", [])
	var skill_line: Label = $Row/Info/Skills
	skill_line.visible = not skills.is_empty()
	skill_line.text = Words.t("技能已停止") if beaten else Words.t("下次 · ") + Art.skill_summary(skills, true)
	skill_line.tooltip_text = Art.skill_details(skills)
	if damage > previous_damage and previous_damage >= 0 and element == previous_element:
		if strike:
			strike.kill()
		self_modulate = Color(1.8, 1.9, 2.1)
		strike = create_tween()
		strike.tween_property(self, "self_modulate", Color.WHITE, 0.35)
	previous_damage = damage
	previous_element = element

