extends VBoxContainer

const ELEMENTS := ["金", "木", "水", "火", "土"]

var _enemy: OptionButton
var _hp: SpinBox
var _boss: OptionButton
var _gold: SpinBox
var _normal: SpinBox
var _relics: Array[OptionButton] = []
var _items: Array[OptionButton] = []
var _imprints := {}
var _skills := {}
var _loaded_skills: Array = []
var _element_weights: Array[SpinBox] = []
var _element_values: Array[SpinBox] = []
var _special_weights: Array[Dictionary] = []


const Words = preload("res://scripts/ui/words.gd")

func setup(side: int, config: Dictionary) -> void:
	var title := _label(Words.t("玩家 A") if side == 0 else Words.t("玩家 B"))
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#235947") if side == 0 else Color("#62447c"))
	add_child(title)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)
	_build_loadout(_new_tab(tabs, Words.t("配装与敌人")), config)
	_build_pool(_new_tab(tabs, Words.t("生成池")), config)
	_build_imprints(_new_tab(tabs, Words.t("强化印")), config)


func load_side(spec: Dictionary, config: Dictionary) -> void:
	_select_slots(_relics, spec.get("relics", []))
	_select_slots(_items, spec.get("items", []))
	_select(_enemy, spec.get("enemy", 0))
	_select(_boss, spec.get("boss", ""))
	_hp.value = int(spec.get("hp", 2000))
	_gold.value = int(spec.get("gold", config.starting_gold))
	var imprints: Array = spec.get("imprints", [])
	var skills: Array = spec.get("skills", [])
	_loaded_skills = skills.duplicate()
	for id in _imprints:
		_imprints[id].value = imprints.count(id)
	for id in _skills:
		_skills[id].button_pressed = id in skills
	var pool: Dictionary = spec.get("pool", {})
	var base_weights: Array = config.element_weights
	var base_values: Array = config.element_values
	var weights: Array = pool.get("element_weights", base_weights)
	var values: Array = pool.get("element_values", base_values)
	var defaults: Dictionary = config.special_weights
	var customs: Dictionary = pool.get("special_weights", {})
	var normal := float(pool.get("normal_weight", config.normal_weight))
	_normal.value = normal
	for index in ELEMENTS.size():
		_element_weights[index].value = float(weights[index]) if index < weights.size() else float(base_weights[index])
		_element_values[index].value = int(values[index]) if index < values.size() else int(config.base_value)
		var base_row: Dictionary = defaults.get(index, defaults.get(str(index), {}))
		var row: Dictionary = customs.get(index, customs.get(str(index), base_row))
		for property in _special_weights[index]:
			var fallback := normal if property.is_empty() else 0.0
			_special_weights[index][property].value = float(row.get(property, fallback))


func collect() -> Dictionary:
	var imprints: Array[String] = []
	for id: String in _imprints:
		for stamp in int(_imprints[id].value):
			imprints.append(id)
	var skills: Array[String] = []
	for id: String in _loaded_skills + _skills.keys():
		if _skills.has(id) and _skills[id].button_pressed and id not in skills:
			skills.append(id)
	var details := {}
	var weights: Array[float] = []
	var values: Array[int] = []
	for index in ELEMENTS.size():
		weights.append(_element_weights[index].value)
		values.append(int(_element_values[index].value))
		var row := {}
		for property: String in _special_weights[index]:
			row[property] = _special_weights[index][property].value
		details[index] = row
	return {
		"relics": _selected_ids(_relics), "items": _selected_ids(_items), "imprints": imprints,
		"enemy": int(_enemy.get_selected_metadata()), "boss": str(_boss.get_selected_metadata()),
		"hp": int(_hp.value), "gold": int(_gold.value), "skills": skills,
		"pool": {"element_weights": weights, "element_values": values, "special_weights": details},
	}


func _build_loadout(body: VBoxContainer, config: Dictionary) -> void:
	var targets := GridContainer.new()
	targets.columns = 4
	body.add_child(targets)
	var enemy_rows := {}
	for monster: Dictionary in config.monsters:
		enemy_rows[monster.element] = monster
	_enemy = _option("Enemy", enemy_rows)
	_hp = _spin(1, 10000000)
	_hp.name = "HP"
	_boss = _option("Boss", config.boss_catalog, Words.t("无 Boss"))
	_gold = _spin(0, 99999)
	_field(targets, Words.t("敌人"), _enemy)
	_field(targets, Words.t("生命"), _hp)
	_field(targets, "Boss", _boss)
	_field(targets, Words.t("金币"), _gold)
	_section(body, Words.t("敌人技能"))
	var skills := GridContainer.new()
	skills.columns = 4
	body.add_child(skills)
	for id in config.skill_catalog:
		var skill: Dictionary = config.skill_catalog[id]
		var button := CheckBox.new()
		button.text = skill.name
		button.tooltip_text = Words.t("%s\n每 %d 步 · 作用 %d 格") % [skill.description, skill.every, skill.count]
		skills.add_child(button)
		_skills[id] = button
	_section(body, Words.t("遗物与消耗品"))
	var slots := GridContainer.new()
	slots.columns = 4
	body.add_child(slots)
	for index in int(config.relic_slots):
		var option := _option("Relic%d" % index, config.relic_catalog, Words.t("空槽"))
		_relics.append(option)
		_field(slots, Words.t("遗物 %d") % (index + 1), option)
	for index in int(config.consumable_slots):
		var option := _option("Item%d" % index, config.item_catalog, Words.t("空槽"))
		_items.append(option)
		_field(slots, Words.t("道具 %d") % (index + 1), option)


func _build_imprints(body: VBoxContainer, config: Dictionary) -> void:
	body.add_child(_label(Words.t("设置持有数量，同一种强化印按数量叠加。")))
	var upgrades := GridContainer.new()
	upgrades.columns = 4
	body.add_child(upgrades)
	for id in config.imprint_catalog:
		var stamp: Dictionary = config.imprint_catalog[id]
		var input := _spin(0, 200)
		input.name = id
		input.tooltip_text = Words.t("%s\n每枚增加 %.2f 权重") % [stamp.description, float(stamp.amount)]
		_field(upgrades, stamp.name, input)
		_imprints[id] = input


func _build_pool(body: VBoxContainer, config: Dictionary) -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	_normal = _spin(0, 1000000, 0.001)
	_normal.name = "NormalWeight"
	_field(row, Words.t("统一普通权重"), _normal)
	var apply := Button.new()
	apply.text = Words.t("应用到五行")
	row.add_child(apply)
	apply.pressed.connect(func():
		for table in _special_weights:
			table[""].value = _normal.value
	)
	var hint := _label(Words.t("补充时先抽元素，再按该元素的各强化权重抽取。印记与遗物在此基础上叠加。"))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)
	var grid := GridContainer.new()
	grid.columns = 6
	body.add_child(grid)
	grid.add_child(_label(""))
	for index in ELEMENTS.size():
		grid.add_child(_label(config.elements[index].get("name", ELEMENTS[index])))
	grid.add_child(_label(Words.t("元素权重")))
	for index in ELEMENTS.size():
		var input := _spin(0.001, 1000000, 0.001)
		grid.add_child(input)
		_element_weights.append(input)
		_special_weights.append({})
	grid.add_child(_label(Words.t("基础伤害")))
	for index in ELEMENTS.size():
		var input := _spin(0, 1000000)
		grid.add_child(input)
		_element_values.append(input)
	var property_keys := [""]
	property_keys.append_array(config.special_catalog.keys())
	for id: String in property_keys:
		grid.add_child(_label(Words.t("普通") if id.is_empty() else str(config.special_catalog[id].name)))
		for index in ELEMENTS.size():
			var input := _spin(0.0, 1000000, 0.001)
			grid.add_child(input)
			_special_weights[index][id] = input


func _new_tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	scroll.add_child(margin)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	margin.add_child(body)
	return body


func _option(node_name: String, catalog: Dictionary, empty: String = "") -> OptionButton:
	var option := OptionButton.new()
	option.name = node_name
	option.custom_minimum_size.x = 106
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.clip_text = true
	option.fit_to_longest_item = false
	if not empty.is_empty():
		option.add_item(empty)
		option.set_item_metadata(option.item_count - 1, "")
	var ids := catalog.keys()
	if not ids.is_empty() and ids[0] is String:
		ids.sort_custom(func(a: String, b: String) -> bool:
			return str(catalog[a].name).naturalnocasecmp_to(str(catalog[b].name)) < 0
		)
	for id: Variant in ids:
		var details: Dictionary = catalog[id]
		option.add_item(details.name)
		var index := option.item_count - 1
		option.set_item_metadata(index, id)
		option.get_popup().set_item_tooltip(index, str(details.get("description", "")))
	option.select(0)
	return option


func _select(option: OptionButton, value: Variant) -> void:
	for index in option.item_count:
		if option.get_item_metadata(index) == value:
			option.select(index)
			return
	option.select(0)


func _select_slots(slots: Array[OptionButton], items: Array) -> void:
	for index in slots.size():
		_select(slots[index], items[index] if index < items.size() else "")


func _selected_ids(slots: Array[OptionButton]) -> Array[String]:
	var ids: Array[String] = []
	for option in slots:
		var id := str(option.get_selected_metadata())
		if not id.is_empty():
			ids.append(id)
	return ids


func _spin(minimum: float, maximum: float, increment: float = 1.0) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = increment
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return input


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _field(parent: Container, caption: String, input: Control) -> void:
	parent.add_child(_label(caption))
	parent.add_child(input)


func _section(parent: Container, title: String) -> void:
	var label := _label(title)
	label.add_theme_color_override("font_color", Color("#684627"))
	parent.add_child(label)
