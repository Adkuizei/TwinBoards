@tool
extends Control

## BoardA and BoardB stay in BattleView. Both presentations use the same tiles.
@export_range(0.50, 0.66, 0.005) var max_height := 0.635
@export var side_width := 174.0
@export var center_gap := 24.0
@export var dual_hp_width := 208.0
@export var status_offset := 38.0
@export var enemy_top := 21.0
@export var board_top := 268.0
@export var footer := 27.0
@export var pack_width := 272.0
@export var item_top := 412.0
@export var item_scale := 0.97
@export var header_scale := 0.85
@export var cue_height := 172.0
@export_tool_button("刷新双盘布局") var refresh: Callable = arrange
@onready var foes := [$EnemyA, $EnemyB]
@onready var packs := [$PackA, $PackB]
@onready var belts := [$ItemsA, $ItemsB]
@onready var captions := [$NameA, $NameB]
@onready var secondary = $EffectsB
@onready var steps = $Steps
var span := 0.0
var top := 0.0
var left := 0.0


func _ready() -> void:
	$Steps/Wallet.hide()
	$Steps/RelicPanel.hide()
	if not Engine.is_editor_hint():
		for side in 2:
			var status = foes[side].get_node("Status")
			status.bar_width = dual_hp_width
			status.center_offset = -status_offset if side == 0 else status_offset
	for pack in packs:
		pack.get_node("StepPlate").hide()
	for belt in belts:
		if Engine.is_editor_hint():
			continue
		for button in belt.get_node("Items").get_children():
			button.add_theme_constant_override("icon_max_width", roundi(belt.slot_size.x * 0.76))
	arrange()
	resized.connect(arrange)


func arrange() -> void:
	if not is_node_ready() or size.x < 1:
		return
	var mid := size.x * 0.5
	span = floorf(minf(size.y * max_height, mid - side_width - center_gap * 0.5))
	left = mid - span - center_gap * 0.5
	top = floorf((size.y - span - footer + board_top) * 0.5)
	var scale_factor := minf(0.70, (left - 20) / pack_width)
	_place(steps, Vector2(mid, 22), 232, header_scale)
	_place($Tools, Vector2(size.x - left * 0.5, 15), 126)
	for i in 2:
		var x := left * 0.5 if i == 0 else size.x - left * 0.5
		var center := left + span * 0.5 + i * (span + center_gap)
		var foe: Control = foes[i]
		foe.position = Vector2(center - 226.0, enemy_top)
		foe.size = Vector2(452.0, top - enemy_top)
		_place(captions[i], Vector2(x, 143), 156)
		_place(packs[i], Vector2(x, 187), pack_width, scale_factor)
		_place(belts[i], Vector2(x, maxf(item_top, 210 + 310 * scale_factor)), 148, item_scale)


func _place(node: Control, center: Vector2, width: float, factor: float = 1.0) -> void:
	node.scale = Vector2.ONE * factor
	node.size = Vector2(width, 0.0)
	node.position = Vector2(center.x - node.size.x * factor * 0.5, center.y)


func side_rect(side: int) -> Rect2:
	return Rect2(left + side * (span + center_gap), top, span, span)


func stop_feedback() -> void:
	secondary.clear_effects()
	steps.cancel_feedback()
	for side in 2:
		foes[side].cancel_feedback()
		packs[side].cancel_feedback()
		belts[side].cancel_feedback()


func set_preferences(reduced: bool, shake: bool) -> void:
	secondary.reduced_motion = reduced
	secondary.shake_enabled = shake
	steps.reduced_motion = reduced
	for side in 2:
		foes[side].set_reduced_motion(reduced)
		foes[side].set_shake_enabled(shake)
		packs[side].reduced_motion = reduced
		belts[side].reduced_motion = reduced
