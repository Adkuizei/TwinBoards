extends MarginContainer

signal start_requested(spec: Dictionary)
signal close_requested

const Preset = preload("res://scripts/data/lab_preset.gd")
const DefaultPreset = preload("res://data/lab/relay.tres")
const SideForm = preload("res://scripts/ui/lab_side_form.gd")
const Data = preload("res://scripts/core/game_data.gd")
const Configuration = preload("res://scripts/data/game_configuration.gd")
const PresetDirectory := "res://data/lab"

@export var preset: Preset = DefaultPreset
var _forms: Array[VBoxContainer] = []
var _config: Dictionary = {}

@onready var seed_input: LineEdit = $Stack/Header/Seed
@onready var steps: SpinBox = $Stack/Header/Steps
@onready var preset_picker: OptionButton = $Stack/Header/Preset
@onready var status: Label = $Stack/Status
@onready var start_button: Button = $Stack/Actions/Start
@onready var side_list: HBoxContainer = $Stack/Sides


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	start_button.pressed.connect(_start)
	$Stack/Actions/Restore.pressed.connect(_load_preset)
	$Stack/Actions/Close.pressed.connect(func(): close_requested.emit())
	preset_picker.item_selected.connect(func(_index: int): _load_preset())


func initialize(source: Configuration) -> void:
	if not _forms.is_empty():
		return
	_config = Data.defaults(source, "campaign").duplicate(true)
	Words.localize(_config)
	for side in 2:
		var form := VBoxContainer.new()
		form.set_script(SideForm)
		form.name = "SideA" if side == 0 else "SideB"
		form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		side_list.add_child(form)
		form.setup(side, _config)
		_forms.append(form)
	_add_presets()
	_load_preset()


func retranslate(source: Configuration) -> void:
	if _forms.is_empty():
		return
	var previous := []
	for form in _forms:
		previous.append(form.collect())
		side_list.remove_child(form)
		form.queue_free()
	_forms.clear()
	var saved := [preset_picker.selected,seed_input.text,steps.value]
	preset_picker.clear()
	initialize(source)
	preset_picker.select(saved[0])
	seed_input.text = saved[1]
	steps.value = saved[2]
	for i in 2:
		_forms[i].load_side(previous[i],_config)

func show_errors(errors: PackedStringArray) -> void:
	status.text = "\n".join(Array(errors).map(Words.formatted))


func show_form() -> void:
	show()
	status.text = ""
	seed_input.grab_focus()


func _load_preset() -> void:
	var selected: Preset = preset_picker.get_selected_metadata() if preset_picker.selected >= 0 else preset
	var spec := selected.to_runtime()
	seed_input.text = str(spec.seed)
	steps.value = int(spec.steps)
	for side in _forms.size():
		_forms[side].load_side(spec.sides[side], _config)
	status.text = ""


func _add_presets() -> void:
	var paths := {}
	if preset != null:
		_add_preset(preset)
		paths[preset.resource_path] = true
	for file: String in DirAccess.get_files_at(PresetDirectory):
		var path := PresetDirectory.path_join(file.trim_suffix(".remap"))
		if path.get_extension() != "tres" or paths.has(path):
			continue
		var candidate := load(path) as Preset
		if candidate != null:
			_add_preset(candidate)
		paths[path] = true
	preset_picker.select(0)


func _add_preset(resource: Preset) -> void:
	var caption := resource.resource_name
	if caption.is_empty():
		caption = resource.resource_path.get_file().get_basename()
	preset_picker.add_item(caption)
	preset_picker.set_item_metadata(preset_picker.item_count - 1, resource)


func _start() -> void:
	var input := seed_input.text.strip_edges()
	if not input.is_valid_int():
		show_errors(PackedStringArray([Words.t("随机种子应为整数。")]))
		return
	start_requested.emit({
		"seed": input.to_int(), "steps": int(steps.value),
		"sides": [_forms[0].collect(), _forms[1].collect()],
	})
