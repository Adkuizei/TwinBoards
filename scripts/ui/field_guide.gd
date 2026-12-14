extends "res://scripts/ui/modal.gd"

const Art = preload("res://scripts/ui/game_art.gd")
const Words = preload("res://scripts/ui/words.gd")
const GROUPS := ["元素专精","强化联动","协作构筑","成长取舍","连锁爆发","经济道具","障碍利用"]
const RARITY := ["common","rare","epic","legendary"]
const GROUP_TAGS := [["克制","金","木","水","火","土"],["强化","感染","镜像","生长","回响","爆破","黄金","双生","锋锐"],
	["跨盘","协作","同坐标"],["永久生成池","成长","取舍","生成池"],["连锁","倍率","自然五连","首波","伤害","基础伤害"],
	["经济","金币","消耗品","商店","刷新","共享步数"],["障碍","冰冻","岩石","迷雾","封印"]]
@onready var filters := $Page/Stack/Filters
@onready var list := $Page/Stack/Scroll/List
@onready var title := $Page/Stack/Header/Heading
@onready var scroll := $Page/Stack/Scroll
var mode := ""
var config: Dictionary
var matches := []
var last_build := {}

func _ready() -> void:
	super._ready()
	$Page/Stack/Header/Back.pressed.connect(hide)
	for picker in filters.get_children():
		picker.item_selected.connect(func(_idx): refresh())

func _clear(columns: int) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	list.columns = columns
	matches.clear()

func open_book(source) -> void:
	mode = "book"
	config = source.to_runtime("campaign")
	filters.show()
	var rows := [["全部遗物","强化方块","消耗品"],["全部稀有度","普通","稀有","史诗","传说"],
		["全部元素","金","木","水","火","土"],["全部流派"] + GROUPS]
	for i in 4:
		var picker: OptionButton = filters.get_child(i)
		picker.clear()
		for label in rows[i]:
			picker.add_item(Words.t(label))
	show()
	refresh()

func _classify(row: Dictionary) -> Dictionary:
	var elements := []
	var styles := []
	var tags: Array = Array(row.get("tags",[]))
	for e in 5:
		if Art.NAMES[e] in tags or row.get("condition",{}).get("element",-1)==e:
			elements.append(e)
	var rules: Array = row.get("rules",[]).duplicate()
	rules.append_array(row.get("pool_mods",[]))
	rules.append(row)
	for r in rules:
		var element = r.get("element",r.get("when",{}).get("element",-1))
		if element is int and element in range(5) and element not in elements:
			elements.append(element)
		if r.get("target") in ["ally","partner"]:
			styles.append(2)
		if r.has("property") or r.get("effect")=="special" or r.has("enhancement_effects"):
			styles.append(1)
		if r.get("trigger") in ["wave","end","turn"] or r.get("effect") in ["add","multiply","base","charge","release"]:
			styles.append(4)
	for i in GROUP_TAGS.size():
		for tag in GROUP_TAGS[i]:
			if tag in tags:
				styles.append(i)
				break
	if not elements.is_empty():
		styles.append(0)
	if styles.is_empty():
		styles.append(4)
	return {"elements":elements,"styles":styles}

func refresh() -> void:
	_clear(2)
	scroll.scroll_vertical = 0
	var category: int = filters.get_child(0).selected
	var catalog: Dictionary = [config.relic_catalog,config.special_catalog,config.item_catalog][category]
	for i in range(1,4):
		filters.get_child(i).visible = category == 0
	for id in catalog:
		var row: Dictionary = catalog[id]
		var rarity := str(row.get("rarity",""))
		var icon: Texture2D
		if category==0:
			var classification := _classify(row)
			var picks := [filters.get_child(1).selected-1,filters.get_child(2).selected-1,filters.get_child(3).selected-1]
			if picks[0]>=0 and rarity!=RARITY[picks[0]]:
				continue
			if picks[1]>=0 and picks[1] not in classification.elements:
				continue
			if picks[2]>=0 and picks[2] not in classification.styles:
				continue
			icon = Art.relic_art(id,row)
		elif category==1:
			icon = Art.asset(&"enhancements",id)
		else:
			icon = Art.consumable_art(id)
		matches.append(id)
		_card(Words.t(row.name),Words.t(row.description),icon,rarity)
	if matches.is_empty():
		_label(list,Words.t("本次无符合条件的遗物"),21)
	title.text = Words.t("游戏图鉴")+"   ·   %d / %d" % [matches.size(),catalog.size()]

func _label(parent: Control, value: String, points: int, wrap_text: bool = false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size",points)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	if wrap_text:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _card(heading: String, body: String, icon: Texture2D = null, rarity := "") -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Inset"
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	panel.add_child(row)
	row.add_theme_constant_override("separation",14)
	list.add_child(panel)
	if icon:
		var art := TextureRect.new()
		art.texture = icon
		art.custom_minimum_size = Vector2(83,92)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(art)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(text)
	var header := HBoxContainer.new()
	text.add_child(header)
	_label(header,heading,21,true)
	if not rarity.is_empty():
		var tag := _label(header,Art.rarity_label(rarity),17)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tag.add_theme_color_override("font_color",Art.ink_color(Art.rarity_color(rarity)))
	if not body.is_empty():
		_label(text,body,17,true)
	return text

func show_build(state: Dictionary, last: Dictionary = {}) -> void:
	if not visible or mode != "build":
		scroll.scroll_vertical = 0
	mode = "build"
	filters.hide()
	_clear(2)
	title.text = Words.t("当前构筑")+"	·	B"
	last_build = {}
	for side in 2:
		var person: Dictionary = state.players[side]
		var stack := _card(Art.player_name(side)+"   ·   "+Words.t("金币 %d") % person.gold,"")
		var details: Dictionary = person.get("build",{})
		last_build[side] = details
		if details.has("elements"):
			var grid := GridContainer.new()
			grid.columns = 6
			grid.add_theme_constant_override("h_separation",8)
			stack.add_child(grid)
			_label(grid,Words.t("五行元素"),16).custom_minimum_size.x = 138
			for row in details.elements:
				_label(grid,Art.element_name(row.element,state.catalog_ui),16)
			for key in ["chance","base_damage","factor"]:
				_label(grid,Words.t({"chance":"生成概率","base_damage":"基础伤害","factor":"当前元素增伤"}[key]),16)
				for row in details.elements:
					_label(grid,_percent(row.chance) if key=="chance" else (str(row.base_damage) if key=="base_damage" else "×"+str(row.factor)),16)
			_label(stack,Words.t("强化生成概率（按元素）"),18)
			var odds := GridContainer.new()
			odds.columns = 6
			odds.add_theme_constant_override("h_separation",8)
			stack.add_child(odds)
			_label(odds,"",16).custom_minimum_size.x = 138
			for row in details.elements:
				_label(odds,Art.element_name(row.element,state.catalog_ui),16)
			for key in details.elements[0].probabilities:
				_label(odds,Words.t("普通方块") if key=="" else Art.special_name(key,state.catalog_ui),16)
				for row in details.elements:
					_label(odds,_percent(row.probabilities[key]),16)
			var growth := PackedStringArray()
			for mod in details.growth:
				var field := Art.element_name(mod.element,state.catalog_ui)
				if mod.damage_delta:
					growth.append(field+" "+Words.t("基础伤害 %+d") % mod.damage_delta)
				if mod.amount and mod.property!="":
					growth.append(field+" "+Art.special_name(mod.property,state.catalog_ui)+" +"+str(mod.amount))
				if mod.element_weight_delta:
					growth.append(field+" "+Words.t("元素权重")+" +"+str(mod.element_weight_delta))
			_label(stack,Words.t("永久成长")+"   "+(" · ".join(growth) if growth.size() else "—"),17,true)
			_label(stack,Words.t("强化印")+"   "+(Art.upgrade_summary(person.pool_upgrades) if person.pool_upgrades else "—"),17,true)
		else:
			_label(stack,Words.t("队友生成池不公开"),18)
		if not last.is_empty():
			_label(stack,Words.t("末波基础 / 倍率")+"   %s  /  ×%s" % [String.num(last.base[side],2),String.num(last.factor[side],3)],16,true)
		_label(stack,Words.t("当前装备"),19)
		for id in person.relics:
			if id!="":
				var relic := Art.relic_info(id,state.catalog_ui)
				var label := _label(stack,relic.name+" · "+relic.description,16,true)
				label.tooltip_text = Art.relic_tooltip(relic)
	show()

func _percent(n: float) -> String:
	return String.num(n*100,2)+"%"

func credits() -> void:
	mode = "credits"
	title.text = Words.t("制作人员及素材")
	filters.hide()
	_clear(1)
	scroll.scroll_vertical = 0
	_card(Words.t("双生棋盘 · 独立游戏作品"),Words.t("程序与设计")+"   ·   Twin Boards / Codex	 ·	 Godot Engine 4.7 (MIT)",Art.element_art(1))
	_card(Words.t("美术及界面"),"Twin Boards Art v1   ·   OpenAI ImageGen",Art.monster_art(2))
	_card(Words.t("原创合成音乐及音效"),"Twin Boards   ·   tools/score.py   ·   CC0 1.0",Art.consumable_art("bell"))
	_card(Words.t("第三方素材"),"Kenney · Interface Sounds, Puzzle Pack 2, Monster Builder, Particle Pack, UI Pack (CC0)\nPhosphor Icons (MIT)   ·   Noto Sans SC (SIL OFL 1.1)\n"+Words.t("完整许可见项目中的 ASSET_CREDITS.md 与 assets/licenses。"),Art.element_art(0))
	show()
