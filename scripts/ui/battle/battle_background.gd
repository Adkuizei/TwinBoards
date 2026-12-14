extends Control

const Art = preload("res://scripts/ui/game_art.gd")

@export var starting_chapter: int = 1
@export var chapter_overrides: Dictionary[int, Texture2D] = {}
@export var scene_wash := Color(0.941, 0.876, 0.718, 0.03)

@onready var scenery: TextureRect = $Scenery
@onready var lighting: ColorRect = $Lighting
@onready var _fallback: Texture2D = scenery.texture

var _chapter := -1


func _ready() -> void:
	lighting.color = scene_wash
	show_chapter(starting_chapter)


func show_chapter(chapter: int) -> void:
	if chapter == _chapter:
		return
	_chapter = chapter
	var official: Texture2D = chapter_overrides.get(chapter)
	if official == null:
		official = Art.asset(&"backgrounds", chapter)
	scenery.texture = official if official != null else _fallback
