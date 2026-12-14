@tool
class_name TwinArtLibrary
extends Resource

const ELEMENT_IDS := ["metal", "wood", "water", "fire", "earth"]
const ENHANCEMENT_IDS := ["sharp", "growth", "bomb", "twin", "mirror", "gold", "echo", "infection"]
const OBSTACLE_IDS := ["freeze", "rock", "vine", "curse", "seal", "fog"]
const CHAPTERS := [1, 2, 3, 4, 5, 6]
const WIDGET_IDS := ["board_wood", "counter", "slot_normal", "slot_selected", "cell_inset", "hp_track",
	"hp_fill", "chapter_plaque", "tooltip", "relic_panel"]
const TEXTURE_CATEGORIES := [
	&"elements", &"enhancements", &"obstacles", &"enemies", &"bosses", &"backgrounds",
	&"relics", &"consumables", &"ui", &"attacks", &"enhancement_fx", &"obstacle_fx",
]

@export var elements: Dictionary[String, Texture2D] = {}
@export var enhancements: Dictionary[String, Texture2D] = {}
@export var obstacles: Dictionary[String, Texture2D] = {}
@export var enemies: Dictionary[String, Texture2D] = {}
@export var bosses: Dictionary[int, Texture2D] = {}
@export var backgrounds: Dictionary[int, Texture2D] = {}
@export var relics: Dictionary[String, Texture2D] = {}
@export var consumables: Dictionary[String, Texture2D] = {}
@export var ui: Dictionary[String, Texture2D] = {}
@export var attacks: Dictionary[String, Texture2D] = {}
@export var enhancement_fx: Dictionary[String, Texture2D] = {}
@export var obstacle_fx: Dictionary[String, Texture2D] = {}
@export var blast_frames: SpriteFrames
@export_tool_button("校验美术映射") var validate_in_inspector: Callable = _show_validation


func find_texture(category: StringName, key: Variant) -> Texture2D:
	if category not in TEXTURE_CATEGORIES:
		return null
	var textures: Dictionary = get(category)
	return textures.get(key) as Texture2D


static func element_key(element: int) -> String:
	return ELEMENT_IDS[element] if element >= 0 and element < ELEMENT_IDS.size() else ""


func missing_mappings(config: Dictionary) -> PackedStringArray:
	var expected := {
		&"elements": ELEMENT_IDS, &"enemies": ELEMENT_IDS, &"attacks": ELEMENT_IDS + ["impact"],
		&"enhancements": ENHANCEMENT_IDS, &"enhancement_fx": ENHANCEMENT_IDS,
		&"obstacles": OBSTACLE_IDS, &"obstacle_fx": OBSTACLE_IDS,
		&"bosses": CHAPTERS, &"backgrounds": CHAPTERS, &"ui": WIDGET_IDS,
		&"relics": config.get("relic_catalog", {}).keys(), &"consumables": config.get("item_catalog", {}).keys(),
	}
	var missing := PackedStringArray()
	for category: StringName in expected:
		for key: Variant in expected[category]:
			if find_texture(category, key) == null:
				missing.append("%s/%s" % [category, str(key)])
	if blast_frames == null or not blast_frames.has_animation(&"blast") or blast_frames.get_frame_count(&"blast") != 8:
		missing.append("blast/8 帧")
	return missing


func _show_validation() -> void:
	var configuration: Resource = load("res://data/phase6/game_configuration.tres")
	var missing := missing_mappings(configuration.to_runtime("campaign"))
	if missing.is_empty():
		print("正式美术映射完整。")
	else:
		push_warning("缺少美术映射\n" + "\n".join(missing))
