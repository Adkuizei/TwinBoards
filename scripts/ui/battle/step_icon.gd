@tool
extends Control

## Boot drawn in a 96 × 88 design space. All contours scale together.
@export var outline := Color("#542f1d")
@export var leather := Color("#c47b38")
@export var honey := Color("#ffca76")


func _draw() -> void:
	var ratio := minf(size.x / 96.0, size.y / 88.0)
	draw_set_transform((size - Vector2(96, 88) * ratio) * 0.5, -0.035, Vector2.ONE * ratio)
	_shape([Vector2(8, 57), Vector2(58, 42), Vector2(82, 41), Vector2(83, 68),
		Vector2(64, 73), Vector2(59, 68), Vector2(35, 80), Vector2(12, 77), Vector2(6, 68)], Color("#84502e"))
	_shape([Vector2(7, 62), Vector2(10, 52), Vector2(19, 46), Vector2(33, 43), Vector2(43, 31),
		Vector2(45, 10), Vector2(82, 12), Vector2(79, 39), Vector2(83, 55), Vector2(63, 60),
		Vector2(41, 70), Vector2(20, 71), Vector2(8, 67)], leather)
	_shape([Vector2(43, 9), Vector2(51, 6), Vector2(80, 7), Vector2(86, 11), Vector2(83, 21),
		Vector2(45, 20), Vector2(41, 16)], honey)
	draw_line(Vector2(51, 12), Vector2(77, 13), outline, 4, true)
	draw_polyline(PackedVector2Array([Vector2(24, 45), Vector2(34, 49), Vector2(39, 58), Vector2(40, 69)]), outline, 3, true)
	draw_arc(Vector2(75, 54), 13, PI, 1.53 * PI, 14, outline, 3, true)
	for i in 3:
		var at := Vector2(44 - 4 * i, 25 + i * 8)
		draw_line(at, at + Vector2(15, 4), outline, 7, true)
		draw_line(at, at + Vector2(15, 4), honey, 3, true)
	draw_arc(Vector2(22, 61), 8, PI, 1.6 * PI, 12, honey, 3, true)


func _shape(points: PackedVector2Array, color: Color) -> void:
	var contour := PackedVector2Array()
	for index in points.size():
		var start := points[index]
		var end := points[(index + 1) % points.size()]
		contour.append(start.lerp(end, 0.15))
		contour.append(start.lerp(end, 0.85))
	points = contour
	draw_colored_polygon(points, color)
	points.append(points[0])
	draw_polyline(points, outline, 4, true)
	for point in points:
		draw_circle(point, 2.0, outline, true, -1, true)
