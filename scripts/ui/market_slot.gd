extends Control
signal picked(slot)
signal pulled(slot,point)
signal dropped(slot,point)
signal inspect(slot)
@export var zone := "stock"
@export var index := 0
@export var lift := 6.0
@export var active_color := Color("#ffe799")
@export var valid_color := Color("#a4efb3")
var data:Dictionary
var origin:Vector2
var holding:=false
var dragging:=false
var reaction:=0
var hover:=false
var animated:=true
var bounce:Tween
const Tip=preload("res://scenes/ui/Tooltip.tscn")

func _ready():
	mouse_entered.connect(func():
		hover=true
		inspect.emit(self)
		_pose())
	mouse_exited.connect(func():
		hover=false
		_pose())
	resized.connect(_pose)
	visibility_changed.connect(reset)
	_pose()

func display(row:Dictionary,art:Texture2D,tip:String,price:=-1):
	data=row
	tooltip_text=tip
	$Art.texture=art
	$Tag.visible=price>=0
	$Tag/Value.text=str(price)
	mouse_default_cursor_shape=CURSOR_POINTING_HAND
	_pose()

func _make_custom_tooltip(value):
	if holding or reaction!=0: return Control.new()
	var tip=Tip.instantiate()
	tip.get_node("Copy").text=value
	return tip

func _pose():
	if not is_node_ready():return
	var edge=5 if zone=="stock" else 3
	var r=size-Vector2(edge*2,edge*2+(24 if $Tag.visible else 0))
	$Art.size=r
	$Art.pivot_offset=r*.5
	$Art.position=Vector2(edge,edge)
	$Tag.position=Vector2((size.x-60)/2,size.y-31)
	if bounce and bounce.is_valid(): bounce.kill()
	var up=hover or reaction==2
	if animated and is_visible_in_tree():
		bounce=create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		bounce.tween_property($Art,"position:y",edge-(lift if up else 0),.12)
		bounce.tween_property($Art,"scale",Vector2.ONE*(1.08 if up else 1.0),.12)
	else: $Art.scale=Vector2.ONE
	queue_redraw()

func _draw():
	var c=Vector2(size.x*.5,(size.y-(24 if $Tag.visible else 0))*.5)
	var r=minf(c.x,c.y)
	if reaction or hover:
		var color=valid_color if reaction==1 else Color("#fa8872") if reaction<0 else active_color
		draw_circle(c,r-2,Color(color,.25 if hover or reaction>0 else .075))
		draw_arc(c,r-2,0,TAU,48,Color(color,1.0 if hover or reaction>0 else .38),3,true)
	elif zone in ["equip","item","bag","seal","sell"] and data.is_empty():
		draw_circle(c,r*.84,Color("66321818"))
		draw_arc(c,r*.84,0,TAU,40,Color("89572d57"),2,true)
	if $Art.texture:
		draw_set_transform(c+Vector2(0,r*.82),0,Vector2(1,.18))
		draw_circle(Vector2.ZERO,r*.69,Color("29171252"))
		draw_set_transform(Vector2.ZERO)
	if zone=="stock" and data.get("kind")=="relic":
		draw_circle(Vector2(10,12),7,Color("#42231a"))
		draw_circle(Vector2(10,12),5,preload("res://scripts/ui/game_art.gd").rarity_color(data.get("rarity","common")))

func reset():
	reaction=0
	holding=false
	dragging=false
	$Art.modulate=Color.WHITE
	_pose()

func _gui_input(e):
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		accept_event()
		if e.pressed:
			holding=true
			origin=e.global_position
		elif holding:
			holding=false
			if dragging:
				dragging=false
				dropped.emit(self,e.global_position)
			elif get_global_rect().has_point(e.global_position):
				picked.emit(self)
	elif e is InputEventMouseMotion and holding and (e.button_mask & MOUSE_BUTTON_MASK_LEFT) and (dragging or e.global_position.distance_to(origin)>7):
		dragging=true
		pulled.emit(self,e.global_position)
