extends Control

const DEFAULT_ORIGIN := Vector2(-1.0, -1.0)
const Setup = preload("res://scripts/data/battle_presentation_config.gd")
const ELEMENTS := ["metal", "wood", "water", "fire", "earth"]

@export_category("Palette")
@export var damage_color := Color("#fff2c7")
@export_range(2, 14) var transfer_width := 7
@export var cross_color := Color("#a8ffe6")
@export var combo_color := Color("#ffc97b")
@export_category("Motion")
@export_range(0.05, 2.0, 0.01) var lifetime := 0.46
@export_range(0.0, 100.0, 1.0) var rise := 20.0
@export_range(0.0, 1.0, 0.01) var glow_opacity := 0.55
@export_range(1, 6) var coin_count := 3
@export var coin_flight := 0.24
@export var coin_texture: Texture2D = preload("res://assets/art_v1/enhancements/gold.png")
@export var fallback_origin := Vector2(0.66, 0.35)

var last_wave_index := 0
var profile: Setup
var artwork: Resource
var reduced_motion := false
var shake_enabled := true
var _tween: Tween
var _live: Dictionary = {}
var _impact_timer: Tween
var _main_number: Label
var _partner_number: Label

@onready var cue: VBoxContainer = $Cue
@onready var flash: TextureRect = $Flash
@onready var damage: Label = $Cue/Damage
@onready var chain: Label = $Cue/Chain
@onready var relay: Label = $Cue/Cross
@onready var actors: Node2D = $Actors


const Words = preload("res://scripts/ui/words.gd")

func play_wave(index: int, damage_delta: int, cross: bool, origin: Vector2 = DEFAULT_ORIGIN) -> void:
	last_wave_index = maxi(0, index)
	if _tween != null:
		_tween.kill()
	damage.text = "−%d" % damage_delta
	damage.visible = damage_delta > 0
	chain.text = Words.t("第 %d 波") % index
	chain.visible = index > 1
	relay.visible = cross
	cue.visible = damage.visible or chain.visible or relay.visible
	damage.add_theme_color_override("font_color", damage_color)
	chain.add_theme_color_override("font_color", combo_color)
	relay.add_theme_color_override("font_color", cross_color)
	var anchor := size * fallback_origin if origin == DEFAULT_ORIGIN else origin
	var limits := (size - cue.size).max(Vector2.ZERO)
	cue.position = (anchor - cue.size * Vector2(0.5, 0.0)).clamp(Vector2.ZERO, limits)
	cue.modulate.a = 1.0
	flash.visible = cue.visible and (cross or index > 1)
	flash.position = anchor - flash.size * 0.5
	flash.modulate = cross_color if cross else combo_color
	flash.modulate.a = glow_opacity
	if not cue.visible:
		return
	var duration := maxf(0.05, lifetime)
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(cue, "position:y", cue.position.y - rise, duration)
	_tween.tween_property(cue, "modulate:a", 0.0, duration * 0.56).set_delay(duration * 0.44)
	_tween.tween_property(flash, "modulate:a", 0.0, duration)


func has_live_motion() -> bool:
	return not _live.is_empty() or (_impact_timer != null and _impact_timer.is_running()) or (_tween != null and _tween.is_running())


func clear_effects(reset_index: bool = true) -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	cue.hide()
	flash.hide()
	if _impact_timer:
		_impact_timer.kill()
	for object: Node in _live:
		var motion: Tween = _live[object]
		if motion:
			motion.kill()
		if is_instance_valid(object):
			object.queue_free()
	_live.clear()
	_main_number = null
	_partner_number = null
	if reset_index:
		last_wave_index = 0


func present_chain(index: int, total: int, crossed: bool, screen_point: Vector2, speed: float) -> void:
	play_wave(index, 0, crossed, _local(screen_point))
	var tier: int = profile.tier(index)
	chain.text = Words.t("%s · %d 波") % [Words.t(profile.tier_name(index)), index] if index > 1 else Words.t("第 1 波")
	chain.add_theme_font_size_override("font_size", 17 + tier * 4)
	chain.visible = true
	damage.text = Words.t("累计 %d") % total
	damage.add_theme_font_size_override("font_size", 15 + tier * 3)
	damage.visible = total > 0
	cue.show()
	if _tween:
		_tween.set_speed_scale(speed)
	flash.visible = flash.visible and not reduced_motion


func scatter(samples: Array, wave: int, speed: float, centers: Dictionary = {}) -> void:
	if reduced_motion:
		return
	var budget: int = mini(samples.size(), profile.max_particles_per_wave)
	for index in budget:
		var sample: Dictionary = samples[index]
		var element: int = sample.get("element", -1)
		var color: Color = profile.element_colors[element] if element in range(profile.element_colors.size()) else damage_color
		var from := _local(sample.point)
		var spin := float(index) * 2.3999
		var stride := 13.0 + float(profile.tier(wave)) * 4.0 + float(index % 4) * 3.0
		for piece in 2 if index < 5 else 1:
			var shard := ColorRect.new()
			var px := 3.0 + float((index + piece) % 3)
			shard.size = Vector2.ONE * px
			shard.rotation = spin
			shard.color = color
			shard.mouse_filter = Control.MOUSE_FILTER_IGNORE
			shard.position = from
			if not _add_actor(shard):
				return
			var direction := Vector2.from_angle(spin + float(piece)) * stride
			var destination := _local(centers.get(element, sample.point))
			var motion := _animate_actor(shard)
			motion.set_parallel()
			motion.tween_method(func(weight: float):
				var far_edge := from.lerp(from + direction, weight)
				var gather := (from + direction).lerp(destination, weight)
				shard.position = far_edge.lerp(gather, weight)
			, 0.0, 1.0, 0.23 / speed)
			motion.tween_property(shard, "modulate:a", 0.0, 0.23 / speed)
			motion.chain().tween_callback(_retire.bind(shard))


func attack(delta: Dictionary, sources: Dictionary, fallback: Vector2, target: Vector2,
		duration: float, on_impact: Callable) -> void:
	var destination := _local(target)
	var has_attack := int(delta.damage) > 0
	if has_attack and not reduced_motion:
		for element in ELEMENTS.size():
			if delta.elements[element] > 0:
				var from := _local(sources.get(element, fallback))
				_fly(_texture("attacks", ELEMENTS[element]), from, destination, profile.attack_size, duration, 1.7)
		if delta.untyped > 0:
			_fly(_texture("enhancement_fx", "twin"), _local(fallback), destination, profile.attack_size, duration)
	if _impact_timer:
		_impact_timer.kill()
	_impact_timer = create_tween()
	_impact_timer.tween_interval(duration)
	_impact_timer.tween_callback(func():
		if has_attack:
			var mark_size: float = profile.mark_size * (1.35 if shake_enabled and not reduced_motion else 1.0)
			_mark(_texture("attacks", "impact"), destination, mark_size, 0.18, shake_enabled and not reduced_motion)
			_replace_damage_number(_main_number)
			_main_number = _float_text("−%d" % delta.damage, destination, damage_color, 27, true)
		on_impact.call()
	)


func effect_mark(category: StringName, key: String, screen_point: Vector2, speed: float) -> void:
	if screen_point == DEFAULT_ORIGIN:
		return
	var point := _local(screen_point)
	if key == "bomb" and category == &"enhancement_fx" and not reduced_motion and artwork != null and artwork.blast_frames != null:
		var flame := AnimatedSprite2D.new()
		flame.sprite_frames = artwork.blast_frames
		flame.animation = &"blast"
		flame.position = point
		flame.scale = Vector2.ONE * (profile.mark_size * 1.7 / 444.0)
		flame.speed_scale = speed
		if _add_actor(flame):
			flame.animation_finished.connect(_retire.bind(flame), CONNECT_ONE_SHOT)
			flame.play()
		return
	if key == "echo" and category == &"enhancement_fx" and not reduced_motion:
		_mark(_texture(category, key), point + Vector2(8, -6), profile.mark_size * 0.7, 0.30 / speed, true)
	_mark(_texture(category, key), point, profile.mark_size, 0.21 / speed, not reduced_motion)


func partner_hit(screen_point: Vector2, amount: int, speed: float) -> void:
	var point := _local(screen_point)
	_mark(_texture("attacks", "impact"), point, profile.mark_size * 0.65, 0.18 / speed, not reduced_motion)
	_replace_damage_number(_partner_number)
	_partner_number = _float_text("−%d" % amount, point + Vector2(3, 13), damage_color, 16, true)


func board_transfer(key: String, from: Vector2, to: Vector2, speed: float) -> void:
	if reduced_motion:
		relay_link(key, from, to, speed)
		return
	var start := _local(from)
	var finish := _local(to)
	var duration := 0.32 / speed
	var ribbon := Line2D.new()
	ribbon.antialiased = true
	ribbon.width = transfer_width
	ribbon.end_cap_mode = Line2D.LINE_CAP_ROUND
	ribbon.gradient = Gradient.new()
	var tint := cross_color if start.x < finish.x else combo_color
	ribbon.gradient.colors = PackedColorArray([Color(tint, 0.0), tint, Color("#fffbdc")])
	if not _add_actor(ribbon):
		return
	var crest := (start + finish) * 0.5 + Vector2(0, -minf(159, start.distance_to(finish) * 0.32))
	var marker := Sprite2D.new()
	marker.texture = _texture("enhancement_fx", key)
	if marker.texture:
		marker.scale = Vector2.ONE * 39.0 / maxf(marker.texture.get_width(), marker.texture.get_height())
	marker.position = start
	ribbon.add_child(marker)
	var motion := _animate_actor(ribbon).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_method(func(progress: float):
		var points := PackedVector2Array()
		for segment in 13:
			var t := clampf(progress - (12 - segment) * 0.043, 0.0, 1.0)
			points.append(start.bezier_interpolate(crest, crest, finish, t))
		ribbon.points = points
		marker.position = points[-1]
		ribbon.modulate.a = clampf((1.25 - progress) * 4, 0.0, 1.0)
	, 0.0, 1.25, duration)
	motion.tween_callback(_retire.bind(ribbon))


func relay_link(key: String, from: Vector2, to: Vector2, speed: float) -> void:
	if reduced_motion:
		_mark(_texture("enhancement_fx", key), _local(to), 28.0, 0.14, false)
		return
	_fly(_texture("enhancement_fx", key), _local(from), _local(to), 35.0, 0.22 / speed)


func gold_link(from: Vector2, to: Vector2, amount: int, speed: float) -> void:
	if amount <= 0:
		return
	var destination := _local(to)
	if not reduced_motion:
		_fly(_texture("enhancement_fx", "gold"), _local(from), destination, 32.0, coin_flight / speed)
		for index in mini(coin_count, amount):
			var offset := Vector2.from_angle(index * 2.4) * (14.0 * index)
			_fly(coin_texture, _local(from) + offset, destination, 28.0 - index,
				(coin_flight + index * 0.04) / speed)
	_float_text(Words.t("+%d 金") % amount, destination, combo_color, 18)


func growth_amount(screen_point: Vector2, amount: int) -> void:
	if amount > 0:
		_float_text("+%d" % amount, _local(screen_point), Color("#d6f497"), 17)


func _local(point: Vector2) -> Vector2:
	return get_global_transform().affine_inverse() * point


func _texture(category: StringName, key: String) -> Texture2D:
	return artwork.find_texture(category, key) if artwork != null else null


func _mark(texture: Texture2D, point: Vector2, extent: float, seconds: float, kick: bool) -> void:
	var sprite := _sprite(texture, point, extent)
	if sprite == null:
		return
	var magnification := sprite.scale
	sprite.scale *= 0.55 if kick else 0.9
	var motion := _animate_actor(sprite)
	motion.set_parallel()
	motion.tween_property(sprite, "scale", magnification * 1.22, seconds)
	motion.tween_property(sprite, "modulate:a", 0.0, seconds)
	motion.chain().tween_callback(_retire.bind(sprite))


func _fly(texture: Texture2D, from: Vector2, to: Vector2, extent: float, duration: float, orient: float = 0.0) -> void:
	var sprite := _sprite(texture, from, extent)
	if sprite == null:
		return
	var peak := (from + to) * 0.5 + Vector2(22, -minf(82.0, from.distance_to(to) * 0.26))
	var motion := _animate_actor(sprite)
	motion.tween_method(func(weight: float):
		sprite.position = from.lerp(peak, weight).lerp(peak.lerp(to, weight), weight)
		if orient != 0.0:
			sprite.rotation = (peak.lerp(to, weight) - from.lerp(peak, weight)).angle() + PI * 0.25
	, 0.0, 1.0, duration)
	motion.tween_callback(_retire.bind(sprite))


func _replace_damage_number(previous: Label) -> void:
	if is_instance_valid(previous) and _live.has(previous):
		var motion: Tween = _live[previous]
		motion.kill()
		previous.hide()
		_retire(previous)


func _float_text(value: String, point: Vector2, color: Color, font_size: int, essential: bool = false) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = point + Vector2(12, -14)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("#4a2e23"))
	label.add_theme_constant_override("outline_size", 7)
	label.add_theme_font_size_override("font_size", font_size)
	if not _add_actor(label, essential):
		return null
	var motion := _animate_actor(label)
	motion.set_parallel()
	motion.tween_property(label, "position:y", label.position.y - 24.0, 0.38)
	motion.tween_property(label, "modulate:a", 0.0, 0.24).set_delay(0.14)
	motion.chain().tween_callback(_retire.bind(label))
	return label


func _sprite(texture: Texture2D, point: Vector2, extent: float) -> Sprite2D:
	if texture == null:
		return null
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.position = point
	sprite.scale = Vector2.ONE * extent / maxf(texture.get_width(), texture.get_height())
	return sprite if _add_actor(sprite) else null


func _add_actor(actor: Node, essential: bool = false) -> bool:
	var limit: int = profile.max_live_nodes if essential else profile.max_live_nodes - 4
	if _live.size() >= limit:
		actor.free()
		return false
	actors.add_child(actor)
	_live[actor] = null
	return true


func _animate_actor(actor: Node) -> Tween:
	var motion := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_live[actor] = motion
	return motion


func _retire(actor: Node) -> void:
	if actor == _main_number:
		_main_number = null
	if actor == _partner_number:
		_partner_number = null
	_live.erase(actor)
	actor.queue_free()
