@tool
extends Control

signal focus_changed(player: int)
signal settings_requested
signal mode_changed
signal leave_requested
signal observe_toggled(enabled: bool)

@export_group("Layout")
@export var edge_inset := Vector2(28, 14)
@export_range(0.5, 0.75, 0.005) var board_height_ratio := 0.665
@export_range(0.0, 0.1, 0.005) var bottom_inset_ratio := 0.025
@export var enemy_width := 382.0
@export var partner_display_size := Vector2(324, 86)
@export var rail_widths := Vector2(272, 146)
@export var rail_separation := Vector2(55, 100)
@export var rail_drop_ratio := Vector2(0.083, 0.085)
@export var actor_board_gap := 0.0
@export_tool_button("刷新布局", "Control") var preview_layout: Callable = _editor_refresh
@export_group("Colors")
@export var board_a_color := Color("#8ae2cc")
@export var board_b_color := Color("#d0b9ef")

@export_group("Solo preview")
@export var preview_dual := false
var solo_enabled := false
var paired := false
var switching_locked := false
var dual_used := false
var _queued_mode := -1
var _last_side := 0
@onready var dual = $Dual
var focused_player := 0
var _viewer := -1
var _observe_both := false

@onready var boards: Array[PanelContainer] = [$BoardArea/Boards/BoardA, $BoardArea/Boards/BoardB]
@onready var enemy: Control = $Enemy
@onready var left_rail: Control = $LeftRail
@onready var right_rail: Control = $RightRail
@onready var partner: Control = $Partner
@onready var effects: Control = $Effects
@onready var _progress: VBoxContainer = $Progress
@onready var _notice: Label = $Caption/Notice
@onready var _feed: Label = $Caption/Feed
@onready var _lab_stats: Label = $LabStats
@onready var _observation: CheckButton = $Progress/Actions/Observe


const Words = preload("res://scripts/ui/words.gd")

func _editor_refresh() -> void:
	if Engine.is_editor_hint():
		set_mode(preview_dual, preview_dual)
	_place()


func _ready() -> void:
	resized.connect(_place)
	_place()
	if Engine.is_editor_hint():
		if preview_dual:
			set_mode(true, true)
		return
	for side in 2:
		boards[side].coordinate_changed.connect(_mirror_coordinates)
		boards[side].interaction_started.connect(_start_side.bind(side))
	$ViewMode.pressed.connect(toggle_mode)
	$Dual/Tools/Leave.pressed.connect(func(): leave_requested.emit())
	$Dual/Tools/Record.pressed.connect(_open_journal)
	$Dual/Tools/Settings.pressed.connect(func(): settings_requested.emit())
	$Progress/Actions/Leave.pressed.connect(func() -> void: leave_requested.emit())
	_observation.toggled.connect(func(enabled: bool) -> void: observe_toggled.emit(enabled))
	partner.switch_requested.connect(_switch_to_partner)
	_apply_focus()
	$Progress/Actions/Journal.pressed.connect(_open_journal)
	$Journal/Page/Pages/Close.pressed.connect($Journal.hide)
	$Caption.hide()
	$TipTimer.timeout.connect($Caption.hide)


func set_mode(allowed: bool, show_pair: bool) -> void:
	solo_enabled = allowed
	paired = allowed and show_pair
	dual_used = allowed and (dual_used or paired)
	if paired:
		focused_player = 0
	_queued_mode = -1
	set_progress($Progress/Chapter.text)
	$ViewMode.visible = allowed
	$ViewMode.text = Words.t("专注视角  V") if paired else Words.t("双盘视角  V")
	$Dual.visible = paired
	for node in [enemy, left_rail, right_rail, partner, $Progress/Actions, $Progress/Focus]:
		node.visible = not paired
	$Caption.hide()
	for board in boards:
		if not Engine.is_editor_hint():
			board.set_linked(paired)
	_apply_focus()
	_place()


func toggle_mode() -> void:
	if not solo_enabled:
		return
	if _queued_mode >= 0:
		_queued_mode = -1
		$ViewMode.text = Words.t("专注视角  V") if paired else Words.t("双盘视角  V")
		return
	_request_mode(_last_side if paired else 2)


func _visuals_busy() -> bool:
	if switching_locked or effects.has_live_motion() or dual.secondary.has_live_motion():
		return true
	for board in boards:
		if board.visible and board.has_live_motion():
			return true
	return false


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() and _queued_mode >= 0 and is_visible_in_tree():
		settle_switch()


func _request_mode(next: int) -> void:
	if _visuals_busy():
		_queued_mode = next
		$ViewMode.text = Words.t("结算后切换…")
		return
	if next < 2:
		focused_player = next
		_last_side = next
	set_mode(true, next == 2)
	mode_changed.emit()


func settle_switch() -> void:
	if _queued_mode >= 0 and solo_enabled and not _visuals_busy():
		_request_mode(_queued_mode)


func _start_side(side: int) -> void:
	track_side(side)
	var other = boards[1 - side]
	if other.selected != other.NONE:
		other._select(other.NONE)


func _mirror_coordinates() -> void:
	if not paired or switching_locked:
		return
	var marked := []
	for board in boards:
		for cell in [board.hovered, board.held, board.selected]:
			if cell != board.NONE and cell not in marked:
				marked.append(cell)
	for board in boards:
		board.show_marks(marked)


func reset_view_choice() -> void:
	_last_side = 0
	_queued_mode = -1
	focused_player = 0


func track_side(side: int) -> void:
	if paired:
		_last_side = side


func _open_journal() -> void:
	var sections := PackedStringArray()
	if not _lab_stats.text.is_empty():
		sections.append(_lab_stats.text)
	sections.append(_notice.text)
	sections.append(_feed.tooltip_text)
	$Journal/Page/Pages/History.text = "\n\n".join(sections)
	$Journal.popup_centered(Vector2i(460, 490))


func update_viewer(viewer: int, observe_both: bool) -> void:
	var changed := viewer != _viewer
	_viewer = viewer
	_observe_both = observe_both
	if viewer >= 0 and (changed or not _observe_both):
		focused_player = viewer
	elif viewer == -1 and changed:
		focused_player = 0
	_apply_focus()


func focus_player(index: int) -> bool:
	if index not in [0, 1] or (index != _viewer and not _can_switch()):
		return false
	if paired:
		_last_side = index
		return true
	if dual_used and index != focused_player:
		_request_mode(index)
		return true
	if index != focused_player:
		focused_player = index
		_apply_focus()
		focus_changed.emit(index)
	return true


func _switch_to_partner() -> void:
	if _can_switch():
		focus_player(1 - focused_player)


func _can_switch() -> bool:
	return _viewer < 0 or _observe_both


func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not is_visible_in_tree() or not _can_switch():
		return
	if solo_enabled and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		toggle_mode()
		get_viewport().set_input_as_handled()
		return
	if (not paired and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB
			and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed):
		_switch_to_partner()
		get_viewport().set_input_as_handled()


func _apply_focus() -> void:
	for side in boards.size():
		boards[side].visible = paired or side == focused_player
	var title := Words.t("棋盘 %s") % ("A" if focused_player == 0 else "B")
	$Progress/Focus.text = title + (Words.t(" · Tab 切换") if _can_switch() else "")
	$Progress/Focus.add_theme_color_override("font_color", board_a_color if focused_player == 0 else board_b_color)
	if not Engine.is_editor_hint():
		partner.set_switch_enabled(_can_switch())


func set_progress(value: String) -> void:
	$Progress/Chapter.text = value
	$Progress/Chapter.add_theme_font_size_override("font_size", 21 if paired and value.length() > 5 else 33)


func set_leave_text(value: String) -> void:
	$Progress/Actions/Leave.text = value
	$Dual/Tools/Leave.text = value


func set_notice(value: String) -> void:
	_notice.text = value
	$Progress/Actions/Journal.tooltip_text = value + Words.t("\n查看本场记录")
	if value.contains(Words.t("未消耗")) or value.contains(Words.t("高亮")) or value.contains(Words.t("无法")) or value.contains(Words.t("请选择")):
		$Caption.show()
		$TipTimer.start()


func set_feed(lines: Variant) -> void:
	_feed.text = "" if lines.is_empty() else str(lines[lines.size() - 1]).replace("\n", "  ·  ")
	_feed.tooltip_text = "\n\n".join(lines)


func set_lab_stats(value: String) -> void:
	_lab_stats.text = value
	_lab_stats.hide()


func set_observation_control(shown: bool, editable: bool, checked: bool) -> void:
	_observation.visible = shown
	_observation.disabled = not editable
	_observation.set_pressed_no_signal(checked)


func _place() -> void:
	if not is_node_ready() or size.x <= 0 or size.y <= 0:
		return
	var center := size.x * 0.5
	if paired:
		dual.size = size
		dual.arrange()
		_frame($BoardArea, Rect2(Vector2.ZERO, size))
		for side in 2:
			if not Engine.is_editor_hint():
				boards[side].set_board_span(dual.span)
			_frame(boards[side], dual.side_rect(side))
		_frame(_progress, Rect2(12, 17, dual.left - 20, 0))
		_frame($ViewMode, Rect2(center - 85, 103, 170, 42))
		_frame($Caption, Rect2(center - 124, 159, 248, 0))
		return
	_frame($ViewMode, Rect2(edge_inset.x, 156, 171, 42))
	var span := floorf(minf(size.y * board_height_ratio, size.x - 2.0 * (rail_widths.x + edge_inset.x + rail_separation.x)))
	var left := center - span * 0.5
	var top := floorf(size.y * (1.0 - bottom_inset_ratio) - span)
	_frame($BoardArea, Rect2(left, top, span, span))
	for board in boards:
		if not Engine.is_editor_hint():
			board.set_board_span(span)
		_frame(board, Rect2(0, 0, span, span))
	_frame(enemy, Rect2(center - enemy_width * 0.5, edge_inset.y, enemy_width, top - edge_inset.y - actor_board_gap))
	_frame(partner, Rect2(Vector2(size.x - edge_inset.x - partner_display_size.x, 54), partner_display_size))
	_frame(_progress, Rect2(edge_inset, Vector2(left - edge_inset.x, 0)))
	var left_x := left - rail_separation.x - rail_widths.x
	var right_x := left + span + rail_separation.y
	_frame(left_rail, Rect2(left_x, top + span * rail_drop_ratio.x, rail_widths.x, 0))
	_frame(right_rail, Rect2(right_x, top + span * rail_drop_ratio.y, rail_widths.y, 0))
	_frame($Caption, Rect2(left_x - 12, top - 52, rail_widths.x + 24, 0))


func _frame(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size
