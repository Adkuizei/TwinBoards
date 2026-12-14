@tool
extends Control

@export var rim := Color("#573420")
@export var cream := Color("#ffedc9")
@export var ink := Color("#a1482e")
@export var ruby := Color("#db714b")
@export_range(1, 6) var thickness := 3
@export_range(1, 9) var margin := 5
@export_range(0.0, 1.0, 0.001) var value: float = 1.0:
	set(ratio):
		value = clampf(ratio, 0.0, 1.0)
		queue_redraw()


func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	_capsule(full, rim)
	_capsule(full.grow(-thickness), cream)
	var inside := full.grow(-margin)
	if value > 0 and inside.size.y > 0:
		inside.size.x = maxf(2.0, inside.size.x * value)
		_capsule(inside, ink)
		if inside.size.x > 4:
			_capsule(inside.grow(-1.6), ruby)
			if inside.size.x > inside.size.y:
				draw_line(Vector2(inside.position.x + inside.size.y * 0.5, margin + 4),
					Vector2(inside.end.x - inside.size.y * 0.5, margin + 4), Color(1, 0.86, 0.68, 0.35), 2, true)


func _capsule(rect: Rect2, color: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(roundi(minf(rect.size.x, rect.size.y) * 0.5))
	style.corner_detail = 12
	draw_style_box(style, rect)
