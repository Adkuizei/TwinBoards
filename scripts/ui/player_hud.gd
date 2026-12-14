extends VBoxContainer

signal item_chosen(slot: int)
signal item_canceled
signal item_element_chosen(element: int)

const Art = preload("res://scripts/ui/game_art.gd")
const RelicSlot = preload("res://scenes/RelicSlot.tscn")
const CANCEL_ITEM := 100

@onready var bag: MenuButton = $Heading/Items
@onready var item_element: OptionButton = $Heading/ItemElement


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	bag.get_popup().id_pressed.connect(_choose_item)
	for i in Art.NAMES.size():
		item_element.add_item(Words.t("染为") + Art.NAMES[i], i)
	item_element.item_selected.connect(func(i: int): item_element_chosen.emit(i))


func update_player(index: int, info: Dictionary, viewer: int, counter_multiplier: float, slots: int = 0,
		locked: bool = false, pending: Dictionary = {}, catalog: Dictionary = {}) -> void:
	$Heading/Name.text = Art.player_name(index) + (Words.t(" · 你") if viewer == index else "")
	$Heading/Name.add_theme_color_override("font_color", Art.PLAYER_COLORS[index])
	var coins: Label = $Heading/Coins
	coins.text = Words.t("金币 %d") % info.get("gold", 0)
	if slots > 0:
		coins.text += Words.t(" · 利息 +%d") % info.get("interest", 0)
		coins.tooltip_text = Words.t("按当前持有金币估计的本战结算利息。")
	var upgrades: Array = info.get("pool_upgrades", [])
	$Heading/Upgrades.visible = not upgrades.is_empty()
	$Heading/Upgrades.text = Words.t("池强化 %d") % upgrades.size()
	$Heading/Upgrades.tooltip_text = Art.upgrade_summary(upgrades)
	$Target.update_target(info, counter_multiplier, catalog)
	var relics: Array = info.get("relics", [])
	while $Relics.get_child_count() < relics.size():
		$Relics.add_child(RelicSlot.instantiate())
	for i: int in $Relics.get_child_count():
		var slot := $Relics.get_child(i)
		slot.visible = i < relics.size()
		if slot.visible:
			slot.show_relic(str(relics[i]), i + 1, catalog)
	var own := viewer < 0 or viewer == index
	_update_items(info.get("consumables", []), slots if own else 0, locked, pending, catalog)


func _update_items(items: Array, slots: int, locked: bool, pending: Dictionary, catalog: Dictionary) -> void:
	bag.visible = slots > 0
	item_element.visible = bag.visible and pending.get("id", "") == "dye"
	item_element.disabled = locked
	if item_element.visible:
		for index in item_element.item_count:
			item_element.set_item_text(index, Words.t("染为") + Art.element_name(index, catalog))
		item_element.select(int(pending.get("element", 0)))
	if not bag.visible:
		return
	var popup := bag.get_popup()
	popup.clear()
	var count := 0
	for index in slots:
		var item: Dictionary = Art.item_details(items[index], catalog) if index < items.size() else {}
		if item.is_empty():
			popup.add_item(Words.t("槽 %d · 空") % (index + 1), index)
			popup.set_item_disabled(index, true)
			continue
		count += 1
		popup.add_item(Words.t("槽 %d · %s") % [index + 1, item.name], index)
		popup.set_item_tooltip(index, item.get("description", ""))
	if not pending.is_empty():
		popup.add_separator()
		popup.add_item(Words.t("取消选择"), CANCEL_ITEM)
	bag.disabled = locked or count == 0
	bag.text = Words.t("消耗品 %d/%d") % [count, slots] if pending.is_empty() else Words.t("瞄准 · ") + str(pending.get("name", Words.t("消耗品")))


func _choose_item(id: int) -> void:
	if id == CANCEL_ITEM:
		item_canceled.emit()
	else:
		item_chosen.emit(id)

