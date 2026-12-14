@tool
extends Control
@export var wood:=Color("#b76739"):
	set(v):
		wood=v
		queue_redraw()
@export var edge:=Color("#492318")
@export var varnish:=Color("#ffca78")
func _draw():
	var w=size.x
	for i in [28,w-48]:
		draw_colored_polygon(PackedVector2Array([Vector2(i,16),Vector2(i+24,16),Vector2(i+7,41),Vector2(i,41)]),edge)
	for layer in [[0,6,w,22,Color("260d0e66")],[0,0,w,22,edge],[3,3,w-6,15,wood],[4,3,w-8,4,varnish],[16,10,w*.42,2,wood.lightened(.16)],[w*.62,14,w*.29,1,edge]]:
		draw_rect(Rect2(layer[0],layer[1],layer[2],layer[3]),layer[4])
	for x in [11,w-11]:
		draw_circle(Vector2(x,12),3,edge)
		draw_circle(Vector2(x,11),1.6,varnish)
