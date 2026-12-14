extends SceneTree

const Main = preload("res://scenes/Main.tscn")
const Relay = preload("res://data/lab/late_relay.tres")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var orphan_start := 0
	var nodes_start := 0
	var begin := Time.get_ticks_msec()
	for cycle in range(1, 121):
		var view = Main.instantiate()
		root.add_child(view)
		await process_frame
		if not view.game.start_lab(Relay.to_runtime()):
			quit(1)
			return
		view.battle.toggle_mode()
		await process_frame
		view.guide.open_book(view.game.game_configuration)
		await process_frame
		view.guide.hide()
		await process_frame
		view.score.silence()
		view.queue_free()
		await process_frame
		await process_frame
		if cycle % 10 != 0:
			continue
		var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var orphan := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		print("cycles=",cycle," elapsed_ms=",Time.get_ticks_msec()-begin," nodes=",nodes," orphan=",orphan,
			" resources=",int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			" objects=",int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			" static_bytes=",OS.get_static_memory_usage()," vram=",int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)))
		if cycle == 10:
			orphan_start = orphan
			nodes_start = nodes
		if cycle == 120:
			quit(int(orphan > orphan_start or nodes > nodes_start))
