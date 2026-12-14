extends Control

func _ready() -> void:
	if OS.is_debug_build():
		$Main.open_developer_lab()
