extends "res://scripts/ui/modal.gd"

signal settings_changed
signal language_changed
const Words = preload("res://scripts/ui/words.gd")
const STORAGE := "user://battle_presentation.cfg"
const SPEEDS := [1.0, 1.5, 2.0]
const SIZES := [Vector2i(1216,760),Vector2i(1280,720),Vector2i(1360,850),Vector2i(1920,1080)]
var storage := STORAGE
var rate := 1.0
var skip := false
var reduced := false
var shake := true
var volume := 0.62
var master := 0.85
var music := 0.55

@onready var stack = $Page/Box/Scroll/Margin/Stack
@onready var speed_picker: OptionButton = $Page/Box/Scroll/Margin/Stack/Speed
@onready var reduced_box: CheckButton = $Page/Box/Scroll/Margin/Stack/Reduced
@onready var shake_box: CheckButton = $Page/Box/Scroll/Margin/Stack/Shake
@onready var slider: HSlider = $Page/Box/Scroll/Margin/Stack/Volume

func _ready() -> void:
	super._ready()
	var config := ConfigFile.new()
	config.load(storage)
	for code in ["简体中文","English"]:
		stack.get_node("Language").add_item(code)
	for size_value in SIZES:
		stack.get_node("Resolution").add_item("%d × %d" % [size_value.x,size_value.y])
	for choice in ["窗口","全屏"]:
		stack.get_node("Mode").add_item(choice)
	for choice in ["标准速度","快速动画 1.5×","快速动画 2×","跳过非关键特效"]:
		speed_picker.add_item(choice)
	stack.get_node("Language").select(1 if config.get_value("battle","language","zh_CN")=="en" else 0)
	for key in ["Speed","Mode","Resolution"]:
		var picker: OptionButton = stack.get_node(key)
		var field: String = "mode" if key == "Speed" else key
		picker.select(clampi(int(config.get_value("battle", field, 0)),0,picker.item_count-1))
		picker.item_selected.connect(func(_i):
			if picker != speed_picker:
				_display()
			_save())
	reduced_box.set_pressed_no_signal(bool(config.get_value("battle","reduced",false)))
	shake_box.set_pressed_no_signal(bool(config.get_value("battle","shake",true)))
	for key in ["Master","Music","Volume"]:
		var control: HSlider = stack.get_node(key)
		control.set_value_no_signal(clampf(float(config.get_value("battle",key.to_lower(),{"Master":master,"Music":music,"Volume":volume}[key])),0,1))
		control.value_changed.connect(func(_v): _save())
	_apply()
	Words.use("en" if stack.get_node("Language").selected else "zh_CN")
	if config.has_section_key("battle","Resolution"):
		_display()
	stack.get_node("Language").item_selected.connect(set_language)
	reduced_box.toggled.connect(func(_active): _save())
	shake_box.toggled.connect(func(_active): _save())
	$Page/Box/Close.pressed.connect(hide)

func set_language(index: int) -> void:
	stack.get_node("Language").select(index)
	Words.use("en" if index else "zh_CN")
	_save()
	language_changed.emit()

func _display() -> void:
	var full: bool = stack.get_node("Mode").selected == 1
	stack.get_node("Resolution").disabled = full
	if DisplayServer.get_name()=="headless" or get_tree().root.is_embedded():
		return
	var window := get_tree().root
	window.mode = Window.MODE_FULLSCREEN if full else Window.MODE_WINDOWED
	if not full:
		window.size = SIZES[stack.get_node("Resolution").selected]
		window.move_to_center()

func _apply() -> void:
	skip = speed_picker.selected == SPEEDS.size()
	rate = SPEEDS[min(speed_picker.selected, SPEEDS.size()-1)]
	reduced = reduced_box.button_pressed
	shake = shake_box.button_pressed
	volume = slider.value
	master = stack.get_node("Master").value
	music = stack.get_node("Music").value
	AudioServer.set_bus_mute(0,master <= 0)
	AudioServer.set_bus_volume_db(0,linear_to_db(maxf(master,0.0001)))
	for pair in [["AudioLabel","音效音量",volume],["MasterLabel","主音量",master],["MusicLabel","音乐音量",music]]:
		stack.get_node(pair[0]).text = Words.t(pair[1]) + "   %d%%" % roundi(pair[2]*100)

func _save() -> void:
	_apply()
	var config := ConfigFile.new()
	var values := {"mode":speed_picker.selected,"reduced":reduced,"shake":shake,"volume":volume,
		"music":music,"master":master,"language":Words.language,"Mode":stack.get_node("Mode").selected,
		"Resolution":stack.get_node("Resolution").selected}
	for key in values:
		config.set_value("battle",key,values[key])
	if config.save(storage) != OK:
		push_warning("Could not save settings.")
	settings_changed.emit()
