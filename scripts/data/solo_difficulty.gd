@tool
extends Resource

const Configuration = preload("res://scripts/data/game_configuration.gd")
## Leave empty to inherit the current co-op settings, including Inspector edits.
@export var configuration: Configuration

func resolve(shared: Configuration) -> Configuration:
	return configuration if configuration != null else shared
