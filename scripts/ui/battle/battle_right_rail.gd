extends VBoxContainer

signal item_chosen(slot: int)
signal item_canceled
signal item_element_chosen(element: int)

const Art = preload("res://scripts/ui/game_art.gd")
const SLOT_COUNT := 3

@export var slot_size := Vector2(140, 140)
@export var empty_color := Color("#8a6747")
@export var item_color := Color("#523723")
@export var selected_color := Color("#613916")
@export var item_icons: Dictionary[String, Texture2D] = {}
@export var normal_skin: StyleBox = preload("res://scenes/battle/Item.tres")
@export var select_time := 0.23
var reduced_motion := false
var _effects := {}

@export var selected_skin: StyleBox = preload("res://scenes/battle/Selected.tres")

@onready var items: VBoxContainer = $Items
@onready var element: OptionButton = $Element
@onready var cancel: Button = $Cancel
@onready var prompt: Label = $Prompt


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	var normal := normal_skin if normal_skin != null else Art.panel_skin("slot_normal", 28, Vector4(6, 6, 6, 6))
	var selected := selected_skin if selected_skin != null else Art.panel_skin("slot_selected", 28, Vector4(6, 6, 6, 6))
	var disabled := normal
	for index in items.get_child_count():
		var slot: Button = items.get_child(index)
		slot.custom_minimum_size = slot_size
		slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		if normal != null:
			slot.add_theme_stylebox_override("normal", normal)
		if selected != null:
			for style in ["pressed", "hover_pressed", "hover"]:
				slot.add_theme_stylebox_override(style, selected)
		if disabled != null:
			slot.add_theme_stylebox_override("disabled", disabled)
		slot.pressed.connect(item_chosen.emit.bind(index))
	for control: Button in [element, cancel]:
		var plate := Art.panel_skin("counter", 10, Vector4(8, 6, 8, 6))
		if plate != null:
			control.add_theme_stylebox_override("normal", plate)
			control.add_theme_stylebox_override("hover", plate)
			control.add_theme_stylebox_override("pressed", plate)
	for index in Art.NAMES.size():
		element.add_icon_item(Art.element_art(index), Art.NAMES[index], index)
	element.item_selected.connect(item_element_chosen.emit)
	cancel.pressed.connect(item_canceled.emit)


func update_player(info: Dictionary, slots: int, locked: bool, pending: Dictionary = {},
		catalog: Dictionary = {}) -> void:
	var inventory: Array = info.get("consumables", [])
	for index in mini(SLOT_COUNT, items.get_child_count()):
		var slot: Button = items.get_child(index)
		var item := Art.item_details(inventory[index], catalog) if index < slots and index < inventory.size() else {}
		var selected := not item.is_empty() and int(pending.get("slot", -1)) == index
		var prior: Texture2D = slot.icon
		if not reduced_motion and selected and not slot.get_meta("aiming", false):
			slot.pivot_offset = slot.size / 2.0
			slot.scale = Vector2.ONE * 1.12
			if _effects.has(index):
				_effects[index].kill()
			var zoom := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			zoom.tween_property(slot, "scale", Vector2.ONE, select_time)
			_effects[index] = zoom
		slot.set_meta("aiming", selected)
		slot.set_pressed_no_signal(selected)
		slot.disabled = locked or item.is_empty()
		slot.add_theme_color_override("icon_disabled_color", Color.WHITE)
		if item.is_empty():
			slot.text = ""
			if prior and locked and not reduced_motion:
				_consume(slot, prior)
			slot.icon = null
			slot.tooltip_text = Words.t("消耗品可在远征商店获得。")
		else:
			var id: String = item.get("id", "")
			var item_name := str(item.get("name", id))
			slot.icon = item_icons.get(id, Art.consumable_art(id))
			slot.text = "" if slot.icon != null else item_name
			slot.tooltip_text = "%s\n%s" % [item_name, str(item.get("description", ""))]
			slot.accessibility_name = item_name
		var color := empty_color if item.is_empty() else (selected_color if selected else item_color)
		slot.add_theme_color_override("font_color", color)
		slot.add_theme_color_override("font_hover_color", color)
		slot.add_theme_color_override("font_disabled_color", color)
		slot.add_theme_color_override("font_pressed_color", selected_color)
		slot.add_theme_color_override("icon_normal_color", Color.WHITE)
		slot.add_theme_color_override("icon_hover_color", Color.WHITE)
		slot.add_theme_color_override("icon_pressed_color", Color.WHITE)

	var targeting := not pending.is_empty() and not locked
	element.visible = targeting and pending.get("id") == "dye"
	element.disabled = locked
	if element.visible:
		for index in element.item_count:
			element.set_item_text(index, Words.t("染为%s") % Art.element_name(index, catalog))
			element.set_item_icon(index, Art.element_art(index, catalog))
		element.select(clampi(int(pending.get("element", 0)), 0, element.item_count - 1))
	cancel.visible = targeting
	prompt.visible = targeting and not element.visible
	if targeting:
		prompt.text = Words.t("点选两格") if pending.get("target") == "pair" else Words.t("点选一格")


func _consume(slot: Button, prior: Texture2D) -> void:
	var sprite := TextureRect.new()
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sprite.texture = prior
	slot.add_child(sprite)
	sprite.position = slot.size * 0.12
	sprite.size = slot.size * 0.76
	sprite.pivot_offset = sprite.size / 2.0
	var vanish := sprite.create_tween().set_parallel()
	vanish.tween_property(sprite, "scale", Vector2.ZERO, select_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	vanish.tween_property(sprite, "modulate:a", 0.0, select_time)
	vanish.chain().tween_callback(sprite.queue_free)


func cancel_feedback() -> void:
	for tween: Tween in _effects.values():
		tween.kill()
	_effects.clear()
	for slot in items.get_children():
		slot.scale = Vector2.ONE
		for transient in slot.get_children():
			if transient is TextureRect:
				transient.queue_free()
