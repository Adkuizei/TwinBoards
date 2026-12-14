@tool
extends StyleBox

## Rounded paper, bevel and shadow share a silhouette at every control size.
@export var radius := 26
@export var outline := 4
@export var ink := Color("#60391f")
@export var glaze := Color("#fff5db")
@export var paper := Color("#ffe2b4")
@export var lip := Color("#ecc18e")
@export var lift := 4

func _draw(canvas: RID, rect: Rect2) -> void:
	var shell := StyleBoxFlat.new()
	shell.bg_color = lip
	shell.border_color = ink
	shell.set_border_width_all(outline)
	shell.set_corner_radius_all(radius)
	shell.shadow_size = 6
	shell.shadow_offset = Vector2(1, lift)
	shell.shadow_color = Color(0.24, 0.11, 0.035, 0.3)
	shell.draw(canvas, rect)
	var inset := rect.grow(-outline)
	inset.size.y -= lift
	var layer := StyleBoxFlat.new()
	layer.set_corner_radius_all(maxi(radius - outline, 1))
	layer.bg_color = glaze
	layer.draw(canvas, inset)
	inset.position.y += 4
	inset.size.y -= 4
	layer.bg_color = paper
	layer.draw(canvas, inset)
