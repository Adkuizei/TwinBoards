extends ColorRect

@export var preferred_size := Vector2(1060, 664)
@export var maximum_fraction := Vector2(.78,.79)
var previous: WeakRef

func _ready():
	mouse_filter = MOUSE_FILTER_STOP
	z_index = 100
	visibility_changed.connect(_visibility)
	get_viewport().size_changed.connect(_layout)
	resized.connect(_fit)
	_layout()

func _layout():
	# Packed release scenes can omit the root's editor-computed offsets.
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_fit()

func _fit():
	var bounds := get_viewport_rect().size
	if size != bounds:
		size = bounds
	var page := $Page as PanelContainer
	page.size = preferred_size.min((bounds * maximum_fraction).floor())
	page.position = ((bounds - page.size)*.5).round()

func _visibility():
	if is_visible_in_tree():
		var focus = get_viewport().gui_get_focus_owner()
		previous = weakref(focus) if focus else null
		_layout()
		var close = find_child("Back",true,false)
		if not close: close=find_child("Close",true,false)
		if close: close.grab_focus()
	elif previous:
		var old = previous.get_ref()
		if is_instance_valid(old) and old.is_visible_in_tree():
			old.grab_focus()
		previous=null

func popup_centered(_hint:Vector2i=Vector2i.ZERO):
	show()
	_layout()

func _input(event):
	if not is_visible_in_tree(): return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		hide()
	elif event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		var focus=get_viewport().gui_get_focus_owner()
		var backwards=event.is_action_pressed("ui_focus_prev")
		var active=find_children("*","Control",true,false).filter(func(c):return c.is_visible_in_tree() and c.focus_mode==FOCUS_ALL and not (c is BaseButton and c.disabled))
		if active.size()>0:
			active[posmod(active.find(focus)+(-1 if backwards else 1),active.size())].grab_focus()
		get_viewport().set_input_as_handled()
