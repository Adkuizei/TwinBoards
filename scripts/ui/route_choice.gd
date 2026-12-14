extends PanelContainer

signal chosen(option: int)
signal opening_relic_chosen(id: String)

const Art = preload("res://scripts/ui/game_art.gd")
var opening_ids: Array = []
var editable_draft := false

@onready var options: Array[Button] = [$Stack/Option0, $Stack/Option1]
@onready var opening_buttons: Array[Button] = [
	$Stack/Opening/Choices/Relic0,
	$Stack/Opening/Choices/Relic1,
	$Stack/Opening/Choices/Relic2,
]


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	for index: int in options.size():
		options[index].pressed.connect(func(): chosen.emit(index))
	for index: int in opening_buttons.size():
		opening_buttons[index].pressed.connect(_choose_opening.bind(index))


func update_choices(player: int, info: Dictionary, can_choose: bool, counter: float, opening_enabled: bool = false,
		catalog: Dictionary = {}, guardian: int = 0) -> void:
	$Stack/Player.text = Art.player_name(player)
	$Stack/Player.add_theme_color_override("font_color", Art.PLAYER_COLORS[player])
	var routes: Array = info.get("routes", [])
	var selected: int = info.get("route_index", -1)
	var opening_choice: String = info.get("opening_choice", "")
	_render_opening(info, opening_choice, can_choose, opening_enabled, catalog)
	for index: int in options.size():
		var option := options[index]
		option.visible = index < routes.size()
		option.theme_type_variation = &"Primary" if editable_draft and index == selected else &""
		if not option.visible:
			continue
		var route: Dictionary = routes[index]
		var element: int = route.element
		var reward: int = route.get("gold", 0)
		var skills: Array = route.get("skills", [])
		option.custom_minimum_size.y = 134 if not skills.is_empty() else 114
		option.add_theme_font_size_override("font_size", 18 if not skills.is_empty() else 20)
		option.add_theme_constant_override("icon_max_width", 119)
		option.add_theme_constant_override("h_separation", 22)
		option.icon = Art.asset(&"bosses", guardian) if guardian > 0 else Art.monster_art(element, catalog)
		option.text = Words.t("%s · %s\n生命 %d     奖励 +%d 金") % [
			Art.guardian_name(guardian) if guardian > 0 else Art.monster_name(element, catalog, route.get("name", "")), Art.element_name(element, catalog),
			route.get("max_hp", info.get("max_hp", info.get("target", 0))), reward,
		]
		var weakness := Art.counter_name(element, catalog)
		if counter != 1.0 and not weakness.is_empty():
			option.text += Words.t("     %s克制") % weakness
			option.tooltip_text = Words.t("消除%s方块时，基础伤害 ×%s。") % [weakness, str(counter)]
		else:
			option.tooltip_text = ""
		if not skills.is_empty():
			option.text += Words.t("\n技能 · ") + Art.skill_summary(skills)
			option.tooltip_text += ("\n\n" if not option.tooltip_text.is_empty() else "") + Art.skill_details(skills)
		if guardian > 0:
			option.text = Words.t("首领 · ") + option.text
		if index == selected:
			option.text = Words.t("已选 · ") + option.text
			option.add_theme_color_override("font_disabled_color", Art.ink_color(Art.element_color(element, catalog)))
		else:
			option.remove_theme_color_override("font_disabled_color")
		option.add_theme_color_override("font_color", Art.ink_color(Art.element_color(element, catalog)))
		option.disabled = not can_choose or (not editable_draft and selected >= 0)
	var route_done := selected >= 0 and selected < routes.size()
	var relic_done := not opening_enabled or not opening_choice.is_empty()
	if editable_draft and route_done and relic_done:
		$Stack/Wait.text = Words.t("已备妥 · 确认前可改选")
	elif route_done and relic_done:
		$Stack/Wait.text = Words.t("已完成选择 · 等待队友") if can_choose else Words.t("队友已完成选择")
	elif not can_choose:
		$Stack/Wait.text = Words.t("队友正在选择")
	elif route_done:
		$Stack/Wait.text = Words.t("请选择一件开局遗物")
	else:
		$Stack/Wait.text = Words.t("请选择路线和开局遗物") if not relic_done else Words.t("请选择一条路线")


func _render_opening(info: Dictionary, selected: String, can_choose: bool, enabled: bool, catalog: Dictionary) -> void:
	opening_ids = info.get("opening_options", []) if enabled else []
	$Stack/Opening.visible = enabled and not opening_ids.is_empty()
	for index: int in opening_buttons.size():
		var button := opening_buttons[index]
		button.visible = index < opening_ids.size()
		if not button.visible:
			continue
		var id: String = opening_ids[index]
		var relic := Art.relic_info(id, catalog)
		var label: String = relic.get("name", id)
		button.text = ("✓ " if editable_draft else Words.t("已选 · ")) + label if id == selected else label
		if Words.language == "en" and button.text.length()>11:
			var gap := button.text.rfind(" ")
			if gap > 2:
				button.text = button.text.left(gap)+"\n"+button.text.substr(gap+1)
		button.custom_minimum_size.y = 68
		button.add_theme_constant_override("icon_max_width", 34 if Words.language=="en" else 45)
		button.add_theme_constant_override("h_separation",3)
		button.icon = Art.relic_art(id, relic, true)
		button.tooltip_text = Art.relic_tooltip(relic)
		button.theme_type_variation = &"Primary" if editable_draft and id == selected else &""
		button.disabled = not can_choose or (not editable_draft and not selected.is_empty())
		if id == selected:
			button.add_theme_color_override("font_disabled_color", Color("#375f41"))
		else:
			button.remove_theme_color_override("font_disabled_color")


func _choose_opening(index: int) -> void:
	if index < opening_ids.size():
		opening_relic_chosen.emit(opening_ids[index])


