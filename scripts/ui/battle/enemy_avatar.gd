extends Control

const Art = preload("res://scripts/ui/game_art.gd")

@export var portraits: Array[Texture2D] = []
@export var portrait_overrides: Dictionary[int, Texture2D] = {}
@export var boss_portraits: Dictionary[int, Texture2D] = {}
@export var animate_idle := true
@export_range(0.1, 4.0, 0.05) var idle_speed := 1.0
@export var show_shadow := true
@export var fit_visible_height := false
@export var foot_inset := 6.0
var _regions := {}
@export var impact_tint := Color(1.5, 0.91, 0.68)
@export var defeated_tint := Color(0.57, 0.65, 0.64, 0.62)
@export var impact_scale := Vector2(1.075, 0.94)
@export_range(0.05, 0.8, 0.01) var impact_duration := 0.32
@export_range(0.0, 12.0, 0.1) var shake_distance := 4.5
@export_range(0.0, 1.0, 0.01) var glow_strength := 0.27
@export_range(0.08, 0.6, 0.01) var cast_duration := 0.26
@export_range(0.0, 0.55, 0.01) var cast_glow_boost := 0.21

var _impact: Tween
var _shake: Tween
var _cast: Tween
var _shake_enabled := true
var _defeated := false
var _reduced_motion := false
var _glow := Color(0.2, 1.0, 0.73, 0.22)

@onready var pose: Control = $Pose
@onready var sprite: TextureRect = $Pose/Sprite
@onready var shadow: TextureRect = $Shadow
@onready var aura: TextureRect = $Aura
@onready var idle: AnimationPlayer = $IdleAnimation


func _ready() -> void:
	shadow.visible = show_shadow
	aura.visible = show_shadow
	visibility_changed.connect(_refresh_idle)
	pose.resized.connect(_baseline)
	sprite.resized.connect(_baseline)
	_baseline()
	_refresh_idle()


func show_avatar(element: int, catalog: Dictionary, defeated: bool, boss_chapter: int = 0) -> void:
	var texture: Texture2D = _get_portrait(element, catalog, boss_chapter)
	if texture == null and element >= 0 and element < portraits.size():
		texture = portraits[element]
	# Only the central portrait is trimmed. The source texture stays unchanged.
	if fit_visible_height and texture:
		if not _regions.has(texture):
			var bounds := texture.get_image().get_used_rect()
			var region := AtlasTexture.new()
			region.atlas = texture
			region.region = Rect2(bounds)
			_regions[texture] = region if bounds.has_area() else texture
		texture = _regions[texture]
		pose.offset_top = foot_inset
		pose.offset_bottom = -foot_inset
	var reset_pose := sprite.texture != texture or _defeated != defeated
	sprite.texture = texture
	_defeated = defeated
	var glow := Art.element_color(element, catalog)
	glow.a = glow_strength * (0.4 if defeated else 1.0)
	if glow != _glow:
		_glow = glow
		aura.modulate = glow
	if reset_pose:
		reset_motion()
		_refresh_idle()


func _get_portrait(element: int, catalog: Dictionary, boss_chapter: int) -> Texture2D:
	if boss_chapter > 0:
		var boss_art: Texture2D = boss_portraits.get(boss_chapter)
		if boss_art == null:
			boss_art = Art.asset(&"bosses", boss_chapter)
		if boss_art != null:
			return boss_art
	var portrait: Texture2D = portrait_overrides.get(element)
	return portrait if portrait != null else Art.monster_art(element, catalog)


func play_hit(speed: float = 1.0, heavy: bool = false) -> void:
	if not is_visible_in_tree() or _reduced_motion:
		return
	if _impact:
		_impact.kill()
	_clear_cast()
	pose.scale = impact_scale
	pose.modulate = impact_tint
	_impact = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var duration := impact_duration / maxf(0.25, speed)
	_impact.tween_property(pose, "scale", Vector2.ONE, duration)
	_impact.tween_property(pose, "modulate", defeated_tint if _defeated else Color.WHITE, duration)
	if heavy and _shake_enabled and shake_distance > 0.0:
		_clear_shake()
		_shake = create_tween().set_trans(Tween.TRANS_SINE)
		var tick := 0.028 / maxf(0.25, speed)
		_shake.tween_property(sprite, "position:x", shake_distance, tick)
		_shake.tween_property(sprite, "position:x", -shake_distance * 0.72, tick)
		_shake.tween_property(sprite, "position:x", shake_distance * 0.4, tick)
		_shake.tween_property(sprite, "position:x", 0.0, tick)


func play_cast(speed: float = 1.0) -> void:
	if not is_visible_in_tree() or _defeated or _reduced_motion:
		return
	reset_motion()
	var duration := cast_duration / maxf(0.25, speed)
	var tint := Color(1.12, 1.15, 0.92)
	_cast = create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	_cast.tween_property(pose, "modulate", tint, duration * 0.38)
	_cast.tween_property(pose, "scale", Vector2(0.97, 1.06), duration * 0.38)
	_cast.tween_property(aura, "modulate:a", minf(0.65, _glow.a + cast_glow_boost), duration * 0.38)
	_cast.chain()
	_cast.tween_property(pose, "modulate", Color.WHITE, duration * 0.62)
	_cast.tween_property(pose, "scale", Vector2.ONE, duration * 0.62)
	_cast.tween_property(aura, "modulate:a", _glow.a, duration * 0.62)


func reset_motion() -> void:
	if _impact:
		_impact.kill()
	_clear_shake()
	_clear_cast()
	pose.scale = Vector2.ONE
	pose.modulate = defeated_tint if _defeated else Color.WHITE


func set_reduced_motion(enabled: bool) -> void:
	if _reduced_motion != enabled:
		_reduced_motion = enabled
		reset_motion()
		_refresh_idle()


func set_shake_enabled(enabled: bool) -> void:
	_shake_enabled = enabled
	if not enabled:
		_clear_shake()


func _clear_shake() -> void:
	if _shake:
		_shake.kill()
	sprite.position.x = 0.0


func _clear_cast() -> void:
	if _cast:
		_cast.kill()
	aura.modulate = _glow


func _refresh_idle() -> void:
	if animate_idle and is_visible_in_tree() and not _defeated and not _reduced_motion:
		idle.speed_scale = idle_speed
		if not idle.is_playing():
			idle.play("breath")
	elif idle.is_playing():
		idle.stop()


func _baseline() -> void:
	pose.pivot_offset = Vector2(pose.size.x * 0.5, pose.size.y)
	sprite.pivot_offset = Vector2(sprite.size.x * 0.5, sprite.size.y)
