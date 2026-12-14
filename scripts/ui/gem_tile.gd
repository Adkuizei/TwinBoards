extends Button

const Art = preload("res://scripts/ui/game_art.gd")
const FormalArt = preload("res://scripts/data/art_library.gd")
const DEFAULT_MOTION = preload("res://data/battle_presentation.tres")
const LEGACY_BADGES := {
	"twin": preload("res://assets/specials/twin.svg"),
	"bomb": preload("res://assets/specials/blast.svg"),
	"mirror": preload("res://assets/specials/mirror.svg"),
	"gold": preload("res://assets/specials/gold.svg"),
}
const MARKS := {"freeze": "冰", "rock": "岩", "vine": "藤", "curse": "咒", "seal": "印", "fog": "雾"}
const CELL_OVERLAYS := ["freeze", "rock", "vine", "fog"]
const COVERED_BY := ["rock", "vine", "fog"]
const OVERLAY_NOTES := {
	"freeze": "禁止交换和下落。直接或正交邻格消除可打破冰层。",
	"rock": "阻隔交换、匹配和下落。正交邻格消除可破坏。",
	"vine": "阻隔交换、匹配和下落。正交邻格消除可破坏。",
	"curse": "减少此格的基础伤害。",
	"seal": "此格的强化暂时不能生效。",
	"fog": "暂时隐藏格子内容，仍可操作。",
}

@export var art_library: Resource
@export var presentation: Resource = DEFAULT_MOTION
@export var fallback_inset := Color("#633d24")
@export var selected_edge := Color("#fff2b4")
@export var locked_edge := Color("#a6d9ed")
@export var shared_edge := Color("#ffd46d")
@export_range(0.0, 1.0, 0.01) var transparent_overlay_opacity: float = 0.84
@export_range(0, 20, 1) var corner_radius := 7
@export var clear_texture: Texture2D = preload("res://assets/fx/spark.png")
@export var cross_texture: Texture2D = preload("res://assets/fx/magic.png")
@export_range(0.05, 1.0, 0.01) var flash_duration := 0.20

var coordinate := Vector2i.ZERO
var current_element := -1
var selected := false
var reduced_motion := false
var tile_id: int = -1
var _lock := 0
var _aim: StyleBoxFlat
var _targetable := false
var linked := false
var _linked_edge: StyleBoxFlat
@export var linked_color := Color("#b6fff3")
var _moving := false
var _hovered := false
var _overlay_icons := {}
var _overlay_tweens := {}
var _retired_overlays: Array[Control] = []
var _last_overlays := {}
var _hover_tween: Tween
var _pose_tween: Tween
var _flash: Tween
var _burst_tween: Tween
var _frames: Array[StyleBoxFlat] = []

@onready var inset: TextureRect = $Inset
@onready var clip: Control = $Clip
@onready var motion: Control = $Clip/Motion
@onready var visual: Control = $Clip/Motion/Visual
@onready var artwork: TextureRect = $Clip/Motion/Visual/Artwork
@onready var symbol: Label = $Clip/Motion/Visual/Symbol
@onready var badge: Panel = $Clip/Motion/Visual/Badge
@onready var badge_icon: TextureRect = $Clip/Motion/Visual/Badge/Icon
@onready var badge_letter: Label = $Clip/Motion/Visual/Badge/Letter
@onready var tile_overlays: Control = $Clip/Motion/Visual/TileOverlays
@onready var cell_overlays: Control = $CellOverlays
@onready var frame: Panel = $Frame
@onready var burst: TextureRect = $Burst
@onready var obstacle: Label = $Obstacle


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	_linked_edge = Art.plate(Color(0.7,1,0.94,0.18), linked_color, 3, corner_radius)
	_aim = Art.plate(Color(1,0.88,0.5,0.04), Color(1,0.89,0.53,0.65), 1, corner_radius)
	inset.texture = _texture("ui", "cell_inset")
	$InsetFallback.visible = inset.texture == null
	$InsetFallback.add_theme_stylebox_override("panel", Art.plate(fallback_inset, Color("#ab7b53"), 1, corner_radius))
	for edge in [Color.TRANSPARENT, locked_edge, shared_edge, selected_edge]:
		_frames.append(Art.plate(Color.TRANSPARENT, edge, 0 if edge == Color.TRANSPARENT else 2, corner_radius))
	_skin()
	resized.connect(_sync_sizes)
	mouse_entered.connect(_hover.bind(true))
	mouse_exited.connect(_hover.bind(false))
	_sync_sizes()


func show_tile(tile: Dictionary, shared_lock: bool = false, catalog: Dictionary = {}, transition_speed: float = 0.0) -> void:
	var next_id := int(tile.get("id", -1))
	var retained := next_id >= 0 and tile_id == next_id
	if not retained:
		reset_motion()
	tile_id = next_id
	var overlays: Dictionary = tile.get("overlays", {})
	var concealed := COVERED_BY.any(func(kind: String) -> bool: return overlays.has(kind))
	var element: int = -1 if concealed else int(tile.get("element", -1))
	var dyed := retained and current_element >= 0 and element >= 0 and current_element != element
	current_element = element
	var own_lock := overlays.has("freeze") or overlays.has("rock") or overlays.has("vine")
	var next_lock := 1 if own_lock else (2 if shared_lock else 0)
	if next_lock != _lock:
		_lock = next_lock
		_skin()

	var color := Art.element_color(element, catalog) if element >= 0 else Color("#f8d3a1")
	var image: Texture2D = _texture("elements", FormalArt.element_key(element)) if element >= 0 else null
	var uses_formal_art := image != null
	artwork.texture = image if uses_formal_art else Art.element_art(element, catalog)
	artwork.modulate = Color.WHITE if uses_formal_art else color
	symbol.visible = artwork.texture == null and not concealed
	symbol.text = Art.element_name(element, catalog)
	symbol.add_theme_color_override("font_color", color)
	var special: String = "" if concealed else str(tile.get("special", ""))
	var enhancement := Art.special_info(special, catalog)
	badge_icon.texture = _texture("enhancements", special)
	if badge_icon.texture == null:
		badge_icon.texture = LEGACY_BADGES.get(special)
	badge_letter.visible = badge_icon.texture == null
	badge_letter.text = enhancement.get("symbol", "")
	badge.visible = not special.is_empty() and (badge_icon.texture != null or not enhancement.is_empty())
	tooltip_text = Words.t("%s · %s · 基础伤害 %s") % [Art.coord_label(coordinate), symbol.text, tile.get("value", 10)] if element >= 0 else Art.coord_label(coordinate)
	if badge.visible and element >= 0 and not enhancement.is_empty():
		var defaults: Dictionary = enhancement.get("params", {})
		var params := defaults.merged(tile.get("params", {}), true)
		var details := _parameter_text(params, catalog)
		tooltip_text += "\n%s · %s" % [enhancement.name, enhancement.description]
		if not details.is_empty():
			tooltip_text += "\n" + details
	_update_overlays(overlays, shared_lock, transition_speed if retained else 0.0)
	if dyed and transition_speed > 0.0 and not reduced_motion:
		_animate_color_change(transition_speed)


func _update_overlays(overlays: Dictionary, shared_lock: bool, speed: float) -> void:
	var marks := PackedStringArray()
	for kind: String in MARKS:
		var previous: Dictionary = _last_overlays.get(kind, {})
		if not overlays.has(kind):
			_retire_overlay(kind, speed)
			continue
		var info: Dictionary = overlays[kind]
		var image := _texture("obstacles", kind)
		if image != null and not _overlay_icons.has(kind):
			_add_overlay(kind, image)
		if speed > 0.0 and not reduced_motion and _overlay_icons.has(kind) and not previous.is_empty() \
				and int(previous.get("health", 0)) > int(info.get("health", 0)):
			var layer: TextureRect = _overlay_icons[kind]
			_stop_overlay_tween(kind)
			layer.self_modulate = Color("#ffe1aa")
			var tween := layer.create_tween()
			tween.tween_property(layer, "self_modulate", Color.WHITE, float(presentation.tile_change_time) / speed)
			_overlay_tweens[kind] = tween
		_append_overlay_tooltip(kind, info)
		var count: int = info.get("health", 0) if kind in ["freeze", "rock", "vine"] else 0
		if count > 1 or image == null:
			marks.append(Words.t(MARKS[kind]) + (str(count) if count > 0 else ""))
	if shared_lock and _lock != 1:
		marks.append(Words.t("同锁"))
		tooltip_text += Words.t("\n共享坐标受锁，普通交换暂不可用。")
	_last_overlays = overlays.duplicate(true)
	obstacle.visible = not marks.is_empty()
	obstacle.text = marks[0] + ("+" if marks.size() > 1 else "") if not marks.is_empty() else ""
	obstacle.modulate = shared_edge if shared_lock else Color("#fff1d6")


func _add_overlay(kind: String, image: Texture2D) -> void:
	var layer := TextureRect.new()
	layer.name = kind
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	layer.texture = image
	layer.modulate.a = transparent_overlay_opacity if kind in ["freeze", "curse", "seal"] else 1.0
	var parent := cell_overlays if kind in CELL_OVERLAYS else tile_overlays
	parent.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay_icons[kind] = layer


func _retire_overlay(kind: String, speed: float) -> void:
	if not _overlay_icons.has(kind):
		return
	var layer: TextureRect = _overlay_icons[kind]
	_stop_overlay_tween(kind)
	_overlay_icons.erase(kind)
	if speed <= 0.0 or reduced_motion:
		layer.hide()
		layer.queue_free()
		return
	_retired_overlays.append(layer)
	var tween := layer.create_tween()
	tween.tween_property(layer, "modulate:a", 0.0, float(presentation.tile_change_time) / speed)
	tween.tween_callback(func() -> void:
		_retired_overlays.erase(layer)
		layer.queue_free()
	)


func _stop_overlay_tween(kind: String) -> void:
	var tween: Tween = _overlay_tweens.get(kind)
	if tween:
		tween.kill()
		_overlay_tweens.erase(kind)


func _append_overlay_tooltip(kind: String, info: Dictionary) -> void:
	tooltip_text += "\n" + Words.t(Art.Campaign.SKILLS.get(kind, {}).get("name", kind)) + " · "
	if kind in ["freeze", "rock", "vine"] and int(info.get("health", 0)) > 0:
		tooltip_text += Words.t("%d 层 · ") % int(info.health)
	if int(info.get("duration", 0)) > 0:
		tooltip_text += Words.t("剩余 %d 步 · ") % int(info.duration)
	if kind == "curse" and info.has("amount"):
		tooltip_text += Words.t("基础伤害 −%d · ") % int(info.amount)
	if kind == "vine" and int(info.get("spread_every", 0)) > 0:
		tooltip_text += Words.t("每 %d 步向正交邻格蔓延 · ") % int(info.spread_every)
	tooltip_text += Words.t(OVERLAY_NOTES[kind])


func _parameter_text(params: Dictionary, catalog: Dictionary) -> String:
	var details := PackedStringArray()
	if params.has("damage_bonus"):
		details.append(Words.t("基础伤害 %+d") % params.damage_bonus)
	if params.has("radius"):
		details.append(Words.t("半径 %d 格（%s）") % [params.radius, Words.t("含对角") if params.get("include_diagonal", false) else Words.t("仅正交")])
	if params.has("element") and params.element in range(Art.NAMES.size()):
		details.append(Words.t("染为 %s") % Art.element_name(params.element, catalog))
	if params.has("gold"):
		details.append(Words.t("金币 %+d") % params.gold)
	if params.has("repeats"):
		details.append(Words.t("额外结算 %d 次") % params.repeats)
	if params.has("target_limit"):
		details.append(Words.t("每次至多 %d 格") % params.target_limit)
	if params.has("turn_limit"):
		details.append(Words.t("每步至多传播 %d 次") % params.turn_limit)
	if params.has("target"):
		details.append(Words.t("作用于") + (Words.t("队友棋盘") if params.target == "ally" else Words.t("自身棋盘")))
	return " · ".join(details)


func set_selected(value: bool) -> void:
	if selected != value:
		selected = value
		_skin()
		_animate_hover()


func aim(active: bool, legal: bool = true) -> void:
	_targetable = active and legal
	modulate = Color.WHITE if legal else Color(0.49, 0.46, 0.42)
	_skin()


func set_linked_mark(value: bool) -> void:
	linked = value
	_skin()


func _skin() -> void:
	if linked and not selected:
		frame.add_theme_stylebox_override("panel", _linked_edge)
		return
	if _targetable and not selected and not _lock:
		frame.add_theme_stylebox_override("panel", _aim)
		return
	if _frames.size() == 4:
		frame.add_theme_stylebox_override("panel", _frames[3 if selected else _lock])


func _hover(active: bool) -> void:
	_hovered = active
	_animate_hover()


func _animate_hover() -> void:
	if _moving or not is_node_ready():
		return
	if _hover_tween:
		_hover_tween.kill()
	var target := float(presentation.tile_hover_scale) if not reduced_motion and (selected or _hovered) else 1.0
	_hover_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(visual, "scale", Vector2.ONE * target, float(presentation.tile_hover_time))


func animate_swap(delta: Vector2, speed: float, valid: bool) -> float:
	_begin_pose()
	var out_time := float(presentation.tile_swap_time) / speed
	var back_time := 0.0 if valid else float(presentation.tile_reject_time) / speed
	var strength := 0.0 if reduced_motion else 1.0
	var arc: Vector2 = delta.orthogonal() * float(presentation.tile_swap_arc) * strength
	var tilt := deg_to_rad(float(presentation.tile_swap_tilt)) * strength
	var path := func(progress: float) -> void:
		var rise := sin(progress * PI)
		motion.position = delta * progress + arc * rise
		motion.rotation = tilt * rise * (1.0 if delta.x > 0.0 or delta.y > 0.0 else -1.0)
	_pose_tween = create_tween()
	_pose_tween.tween_method(path, 0.0, 1.0, out_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if not valid:
		_pose_tween.tween_method(path, 1.0, 0.0, back_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_pose_tween.tween_callback(_rest_pose)
	return out_time + back_time


func animate_clear(speed: float) -> float:
	_begin_pose()
	var prepare := float(presentation.clear_prepare) / speed
	var shrink := float(presentation.clear_shrink) / speed
	var peak := 1.0 if reduced_motion else float(presentation.tile_clear_scale)
	var finish := 0.94 if reduced_motion else float(presentation.tile_shrink_scale)
	_pose_tween = create_tween().set_parallel(true)
	_pose_tween.tween_property(visual, "scale", Vector2.ONE * peak, prepare).set_trans(Tween.TRANS_QUAD)
	_pose_tween.tween_property(visual, "modulate", Color(1.25, 1.18, 1.12, 1.0), prepare)
	_pose_tween.chain().tween_property(visual, "scale", Vector2.ONE * finish, shrink).set_trans(Tween.TRANS_QUAD)
	_pose_tween.parallel().tween_property(visual, "modulate:a", 0.0, shrink)
	return prepare + shrink


func animate_drop(delta: Vector2, rows: float, entry_offset: float, speed: float) -> float:
	_begin_pose()
	var is_refill := is_finite(entry_offset)
	var rest := Vector2.ZERO
	if is_refill:
		clip.offset_top = entry_offset
		clip.offset_left = -3.0
		clip.offset_right = 3.0
		clip.clip_contents = true
		rest = Vector2(3.0, -entry_offset)
	motion.position = rest + delta
	visual.scale = Vector2.ONE if reduced_motion else presentation.tile_fall_scale
	var fall := clampf(rows * float(presentation.tile_drop_per_row), float(presentation.tile_drop_min), float(presentation.tile_drop_max)) / speed
	var land := float(presentation.tile_land_time) / speed
	var landing: Vector2 = Vector2.ONE if reduced_motion else presentation.tile_land_scale
	_pose_tween = create_tween()
	_pose_tween.tween_property(motion, "position", rest, fall).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_pose_tween.tween_callback(func() -> void: visual.scale = landing)
	_pose_tween.tween_property(visual, "scale", Vector2.ONE, land).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pose_tween.tween_callback(_rest_pose)
	return fall + land


func _animate_color_change(speed: float) -> void:
	if _moving:
		pulse(Color(1.20, 1.16, 1.12, 1.0))
		return
	_begin_pose()
	visual.scale.x = 0.58
	visual.modulate = Color(1.20, 1.16, 1.12, 1.0)
	_pose_tween = create_tween().set_parallel(true)
	var duration := float(presentation.tile_change_time) / speed
	_pose_tween.tween_property(visual, "scale", Vector2.ONE, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pose_tween.tween_property(visual, "modulate", Color.WHITE, duration)
	_pose_tween.chain().tween_callback(_rest_pose)


func animate_reorder(delta: Vector2, speed: float) -> void:
	if reduced_motion:
		return
	_begin_pose()
	motion.position = delta
	visual.modulate = Color(1.17, 1.12, 1.06, 0.88)
	var duration := float(presentation.tile_change_time) / speed
	_pose_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pose_tween.tween_property(motion, "position", Vector2.ZERO, duration)
	_pose_tween.tween_property(visual, "modulate", Color.WHITE, duration)
	_pose_tween.chain().tween_callback(_rest_pose)


func pulse(color: Color, effect: String = "") -> void:
	if _flash:
		_flash.kill()
	visual.modulate = color.lerp(Color.WHITE, 0.4 if reduced_motion else 0.0)
	_flash = create_tween()
	_flash.tween_property(visual, "modulate", Color.WHITE, flash_duration)
	if effect in ["clear", "cross"] and not reduced_motion:
		_show_burst(effect)


func _show_burst(effect: String) -> void:
	if _burst_tween:
		_burst_tween.kill()
	burst.texture = cross_texture if effect == "cross" else clear_texture
	if burst.texture == null:
		return
	burst.self_modulate = Color("#e0bdf0") if effect == "cross" else Color.WHITE
	burst.pivot_offset = burst.size / 2.0
	burst.scale = Vector2.ONE * 0.72
	burst.show()
	_burst_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_burst_tween.tween_property(burst, "scale", Vector2.ONE * 1.35, flash_duration)
	_burst_tween.tween_property(burst, "self_modulate:a", 0.0, flash_duration)
	_burst_tween.chain().tween_callback(burst.hide)


func _begin_pose() -> void:
	_reset_tweens()
	_rest_pose()
	_moving = true
	clip.z_index = 1


func reset_motion() -> void:
	_reset_tweens()
	_rest_pose()
	for layer: Control in _retired_overlays:
		if is_instance_valid(layer):
			layer.hide()
			layer.queue_free()
	_retired_overlays.clear()
	for kind: String in _overlay_icons:
		_stop_overlay_tween(kind)
		var layer: TextureRect = _overlay_icons[kind]
		layer.self_modulate = Color.WHITE


func _reset_tweens() -> void:
	for tween in [_hover_tween, _pose_tween, _flash, _burst_tween]:
		if tween:
			tween.kill()
	burst.hide()


func _rest_pose() -> void:
	_moving = false
	clip.clip_contents = false
	clip.z_index = 0
	clip.offset_left = 0.0
	clip.offset_top = 0.0
	clip.offset_right = 0.0
	clip.offset_bottom = 0.0
	motion.position = Vector2.ZERO
	motion.rotation = 0.0
	visual.scale = Vector2.ONE
	visual.modulate = Color.WHITE


func _sync_sizes() -> void:
	motion.size = size
	motion.pivot_offset = size / 2.0
	visual.pivot_offset = size / 2.0


func _texture(category: StringName, key: String) -> Texture2D:
	return art_library.find_texture(category, key) if art_library != null else null
