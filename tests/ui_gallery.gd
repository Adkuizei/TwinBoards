extends SceneTree

const Preview = preload("res://scenes/UIPreview.tscn")
const FOLDER := "res://.godot/ui-check/"

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var prefix := "before" if "--before" in OS.get_cmdline_user_args() else "after"
	var preview := Preview.instantiate()
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.add_child(preview)
	var failed := false
	for resolution in [Vector2i(1920, 1080), Vector2i(1360, 850), Vector2i(1216, 760), Vector2i(1280, 720)]:
		for retry in 5:
			root.mode = Window.MODE_WINDOWED
			root.size = resolution
			await create_timer(0.22).timeout
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().get_size() == resolution:
				break
		for index in 6:
			if "--sample" in OS.get_cmdline_user_args() and (resolution.x != 1360 or index not in [1, 3, 5]):
				continue
			preview.show_case(index)
			_hover(Vector2(5, 5))
			await create_timer(0.45).timeout
			await RenderingServer.frame_post_draw
			var view = preview.game.battle
			var board = view.boards[0]
			var rect: Rect2 = board.get_global_rect()
			var guide: Rect2 = view.get_global_rect()
			var center := rect.get_center().x
			var fit := guide.encloses(rect) and absf(center - guide.get_center().x) < 1.0
			fit = fit and view.left_rail.get_global_rect().end.x <= rect.position.x and view.right_rail.position.x >= rect.end.x
			fit = fit and board.tiles.size() == 100
			for tile in board.tiles:
				fit = fit and rect.encloses(tile.get_global_rect())
				var point: Vector2 = tile.get_global_rect().get_center()
				fit = fit and board.tiles.filter(func(t): return t.get_global_rect().has_point(point)).size() == 1
			fit = fit and guide.encloses(view.left_rail.get_global_rect()) and guide.encloses(view.right_rail.get_global_rect())
			if index == 3 and prefix == "after":
				fit = fit and view.enemy.get_node("Avatar/Pose/Sprite").texture != preview.game.partner.get_node("Body/Portrait/Pose/Sprite").texture
			if index == 1:
				print("GALLERY %s logical %s board %s enemy %s fit %s" % [resolution, guide.size, rect, view.enemy.get_global_rect(), fit])
			if not fit or preview.session.phase != "playing":
				failed = true
			var shot := root.get_texture().get_image()
			if shot.get_size() != resolution or shot.save_png(FOLDER + "ui9-%s-%d-%d.png" % [prefix, resolution.x, index]) != OK:
				failed = true
			if index == 1 and prefix == "after":
				for cell: Button in board.tiles:
					var point := cell.get_global_rect().get_center()
					_hover(point)
					_mouse(point, true)
					if board.held != cell.coordinate:
						print("MISS ", resolution, cell.coordinate)
						failed = true
					_mouse(point, false)
					_mouse(point, true)
					_mouse(point, false)
				if preview.session.stage_moves != 0:
					failed = true
				if resolution.x == 1360:
					view.get_node("Progress/Actions/Journal").pressed.emit()
					await create_timer(0.15).timeout
					await RenderingServer.frame_post_draw
					if not view.get_node("Journal/Page/Pages/History").text.contains("peak_damage"):
						failed = true
					if root.get_texture().get_image().save_png(FOLDER + "ui9-journal.png") != OK:
						failed = true
					view.get_node("Journal/Page/Pages/Close").pressed.emit()
		if prefix == "after" and not "--sample" in OS.get_cmdline_user_args():
			if not await _check_dye(preview, resolution):
				failed = true
	print("UI gallery ", "FAILED" if failed else "PASS")
	quit(int(failed))


func _hover(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event, true)


func _mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(event, true)


func _check_dye(preview: Node, resolution: Vector2i) -> bool:
	preview.session.start_lab({"seed": 6201, "steps": 8, "sides": [
		{"enemy": 2, "hp": 5000, "items": ["dye", "hammer", "prism"]}, {"enemy": 1, "hp": 5000}]})
	await create_timer(0.14).timeout
	var rail: Control = preview.game.right_rail
	var slot: Button = rail.get_node("Items/Slot0")
	var point := slot.get_global_rect().get_center()
	_mouse(point, true)
	_mouse(point, false)
	_hover(Vector2(5, 5))
	await create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var fit: bool = root.get_visible_rect().encloses(rail.get_node("Cancel").get_global_rect()) and rail.get_node("Element").is_visible_in_tree()
	var tiles: Array = preview.game.boards[0].tiles
	var dim := tiles.filter(func(t): return t.modulate.r < 0.8).size()
	print("Dye ", resolution, " controls ", fit, " dimmed ", dim)
	var image := root.get_texture().get_image()
	if image.get_size() != resolution:
		return false
	var saved := image.save_png(FOLDER + "ui9-target-%d.png" % resolution.x)
	rail.get_node("Cancel").pressed.emit()
	return fit and saved == OK and dim > 0 and dim < 100 and tiles.all(func(t): return t.modulate == Color.WHITE)

