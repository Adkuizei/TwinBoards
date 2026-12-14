extends PanelContainer

signal swap_requested(from: Vector2i, to: Vector2i)
signal item_targeted(payload: Dictionary)
signal coordinate_changed
signal interaction_started

const Tile = preload("res://scenes/GemTile.tscn")
const NONE := Vector2i(-1, -1)
const DefaultMotion = preload("res://data/battle_presentation.tres")

@export var tile_scene: PackedScene = Tile
@export var art_library: Resource
@export var presentation: Resource = DefaultMotion
@export_range(200, 900, 1) var board_span: float = 470.0
## Relative to the untouched board texture. Equal width and height keep every slot square.
@export var tray_inner_rect := Rect2(0.033, 0.037, 0.934, 0.934)

var dimension := 0
var tiles: Array[Button] = []
var rendered_cells: Array = []
var selected := NONE
var held := NONE
var guides: Array = []
var can_input := false
var item_target := ""
var reduced_motion := false
var _previous_coordinates := {}
var linked_input := false
var hovered := NONE
var _marks: Array = []

@onready var grid: GridContainer = $Surface/Interior/Grid
@onready var interior: Control = $Surface/Interior


func _ready() -> void:
	if art_library != null:
		$Surface/Tray.texture = art_library.find_texture(&"ui", "board_wood")
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			reset_motion()
	)
	_resize_tiles()


func show_board(cells: Array, width: int, input_enabled: bool, shared_locks: Array = [], _compact: bool = false,
		catalog: Dictionary = {}, transition_speed: float = 0.0) -> void:
	if width < 1 or cells.size() != width * width:
		set_input_enabled(false)
		return
	if dimension != width:
		_build(width)
	var changed := rendered_cells != cells
	if changed:
		_previous_coordinates = _index_coordinates(rendered_cells)
		rendered_cells = cells.duplicate(true)
	for index: int in cells.size():
		var tile: Button = tiles[index]
		tile.show_tile(cells[index], tile.coordinate in shared_locks, catalog, transition_speed)
		if changed and transition_speed > 0.0 and is_visible_in_tree():
			var origin: Vector2i = _previous_coordinates.get(tile.tile_id, NONE)
			if _contains(origin) and origin != tile.coordinate:
				tile.animate_reorder(_displacement(origin, tile.coordinate), transition_speed)
	set_input_enabled(input_enabled)


func has_live_motion() -> bool:
	return held != NONE or tiles.any(func(tile): return tile._moving)


func set_linked(enabled: bool) -> void:
	linked_input = enabled
	hovered = NONE
	show_marks([])


func show_marks(coords: Array) -> void:
	if coords == _marks:
		return
	for cell: Vector2i in _marks:
		if _contains(cell):
			_tile(cell).set_linked_mark(false)
	_marks = coords.duplicate()
	for cell: Vector2i in coords:
		if _contains(cell):
			_tile(cell).set_linked_mark(true)


func _track(coord: Vector2i, entering: bool) -> void:
	if not linked_input:
		return
	if entering or hovered == coord:
		hovered = coord if entering else NONE
		coordinate_changed.emit()


func set_input_enabled(input_enabled: bool) -> void:
	can_input = input_enabled
	if not input_enabled:
		held = NONE
		_select(NONE)


func set_item_target(kind: String) -> void:
	if item_target != kind:
		item_target = kind
		if kind.is_empty():
			for tile in tiles:
				tile.aim(false)
		held = NONE
		_select(NONE)


func set_board_span(span: float) -> void:
	var next_span := floorf(span)
	if is_equal_approx(board_span, next_span) and is_equal_approx(custom_minimum_size.x, next_span):
		return
	board_span = next_span
	_resize_tiles()


func _resize_tiles() -> void:
	custom_minimum_size = Vector2.ONE * board_span
	interior.anchor_left = tray_inner_rect.position.x
	interior.anchor_top = tray_inner_rect.position.y
	interior.anchor_right = tray_inner_rect.end.x
	interior.anchor_bottom = tray_inner_rect.end.y
	if dimension <= 0:
		return
	var gap := maxi(grid.get_theme_constant("h_separation"), grid.get_theme_constant("v_separation"))
	var inner := board_span * minf(tray_inner_rect.size.x, tray_inner_rect.size.y)
	var side := maxf(8.0, floorf((inner - gap * (dimension - 1)) / dimension))
	for tile: Button in tiles:
		tile.custom_minimum_size = Vector2.ONE * side


func _build(width: int) -> void:
	for tile: Button in tiles:
		grid.remove_child(tile)
		tile.queue_free()
	tiles.clear()
	rendered_cells.clear()
	_previous_coordinates.clear()
	selected = NONE
	held = NONE
	dimension = width
	grid.columns = width
	guides.clear()
	for y: int in width:
		for x: int in width:
			var coord := Vector2i(x, y)
			var tile := tile_scene.instantiate() as Button
			tile.coordinate = coord
			tile.art_library = art_library
			tile.presentation = presentation
			tile.reduced_motion = reduced_motion
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
			tile.button_down.connect(_start.bind(coord))
			tile.mouse_entered.connect(_track.bind(coord, true))
			tile.mouse_exited.connect(_track.bind(coord, false))
			grid.add_child(tile)
			tiles.append(tile)
	_resize_tiles()


func _start(coord: Vector2i) -> void:
	if can_input:
		held = coord
		if linked_input:
			interaction_started.emit()
			coordinate_changed.emit()


func _input(event: InputEvent) -> void:
	if held == NONE or not (event is InputEventMouseButton):
		return
	if event.button_index != MOUSE_BUTTON_LEFT or event.pressed:
		return
	var from := held
	held = NONE
	if linked_input:
		coordinate_changed.emit()
	if not can_input or not is_visible_in_tree():
		return
	var to := NONE
	for tile: Button in tiles:
		if tile.get_global_rect().has_point(get_canvas_transform().affine_inverse() * event.position):
			to = tile.coordinate
			break
	if to == NONE:
		return
	if not item_target.is_empty():
		_target_item(from, to)
		return
	if _adjacent(from, to):
		_request(from, to)
	elif from == to:
		if _adjacent(selected, to):
			_request(selected, to)
		else:
			_select(NONE if selected == to else to)


func _target_item(from: Vector2i, to: Vector2i) -> void:
	if item_target == "cell":
		if from == to:
			item_targeted.emit({"cell": to})
		return
	if from != to:
		_select(NONE)
		item_targeted.emit({"from": from, "to": to})
	elif selected != NONE and selected != to:
		var first := selected
		_select(NONE)
		item_targeted.emit({"from": first, "to": to})
	else:
		_select(NONE if selected == to else to)


func _adjacent(a: Vector2i, b: Vector2i) -> bool:
	return a != NONE and b != NONE and absi(a.x - b.x) + absi(a.y - b.y) == 1


func _select(coord: Vector2i) -> void:
	if selected != NONE:
		tiles[selected.y * dimension + selected.x].set_selected(selected in guides)
	selected = coord
	if selected != NONE:
		tiles[selected.y * dimension + selected.x].set_selected(true)
	if linked_input:
		coordinate_changed.emit()


func set_guides(coords: Array) -> void:
	if guides == coords:
		return
	guides = coords.duplicate()
	for tile: Button in tiles:
		tile.set_selected(tile.coordinate == selected or tile.coordinate in guides)


func _request(from: Vector2i, to: Vector2i) -> void:
	_select(NONE)
	swap_requested.emit(from, to)


func pulse_at(coords: Array, color: Color, effect: String = "") -> void:
	for coord: Vector2i in coords:
		if _contains(coord):
			_tile(coord).pulse(color, effect)


func animate_swap(from: Vector2i, to: Vector2i, speed: float = 1.0, valid: bool = true) -> float:
	if speed <= 0.0 or not _contains(from) or not _contains(to) or not is_visible_in_tree():
		return 0.0
	var distance := _displacement(to, from)
	_tile(from).animate_swap(distance, speed, valid)
	return _tile(to).animate_swap(-distance, speed, valid)


func animate_clear(coords: Array, speed: float = 1.0) -> float:
	if speed <= 0.0 or not is_visible_in_tree():
		return 0.0
	var duration := 0.0
	for coord: Vector2i in coords:
		if _contains(coord):
			duration = maxf(duration, _tile(coord).animate_clear(speed))
	return duration


func show_drops(drops: Array, speed: float = 1.0) -> float:
	if speed <= 0.0 or not is_visible_in_tree():
		return 0.0
	var duration := 0.0
	for drop: Dictionary in drops:
		var to: Vector2i = drop.get("to", NONE)
		var from: Vector2i = drop.get("from", NONE)
		if not _contains(to) or (from.x != to.x and not _contains(from)):
			continue
		var tile: Button = _tile(to)
		var stride := tile.size.y + grid.get_theme_constant("v_separation")
		var entry := INF
		var delta := Vector2.ZERO
		var rows := 0.0
		if from.y < 0:
			# Generated rows are relative to the authority's segment entry, which can be just below a blocker.
			var entry_row := clampi(int(drop.get("entry_y", 0)), 0, to.y)
			entry = _displacement(Vector2i(to.x, entry_row), to).y
			delta = Vector2(0.0, entry + from.y * stride)
			rows = float(to.y - entry_row - from.y)
		elif _contains(from):
			var previous: Vector2i = _previous_coordinates.get(tile.tile_id, from)
			if previous != from:
				continue
			delta = _displacement(from, to)
			rows = absf(float(to.y - from.y))
		if not delta.is_zero_approx():
			duration = maxf(duration, tile.animate_drop(delta, rows, entry, speed))
	return duration


func reset_motion() -> void:
	for tile: Button in tiles:
		tile.reset_motion()


func set_reduced_motion(value: bool) -> void:
	if reduced_motion != value:
		reduced_motion = value
		for tile: Button in tiles:
			tile.reduced_motion = value
		reset_motion()


func cell_center(coord: Vector2i) -> Vector2:
	return _tile(coord).get_global_rect().get_center() if _contains(coord) else Vector2.INF


func _displacement(origin: Vector2i, destination: Vector2i) -> Vector2:
	var inverse := get_global_transform().affine_inverse()
	return (inverse * cell_center(origin)) - (inverse * cell_center(destination))


func _index_coordinates(cells: Array) -> Dictionary:
	var result := {}
	for index in cells.size():
		var id := int(cells[index].get("id", -1))
		if id >= 0:
			result[id] = Vector2i(index % dimension, floori(float(index) / dimension))
	return result


func _contains(coord: Vector2i) -> bool:
	return coord.x >= 0 and coord.x < dimension and coord.y >= 0 and coord.y < dimension


func _tile(coord: Vector2i) -> Button:
	return tiles[coord.y * dimension + coord.x]




