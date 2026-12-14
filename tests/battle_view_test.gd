extends SceneTree

const Battle = preload("res://scenes/battle/BattleView.tscn")
const BoardModel = preload("res://scripts/core/board_model.gd")

var failures := 0
var switch_count := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var battle: Control = Battle.instantiate()
	root.add_child(battle)
	var model := BoardModel.new(10, 617)
	model.generate()
	for board: PanelContainer in battle.boards:
		board.show_board(model.snapshot(), 10, false)
	battle.focus_changed.connect(func(_side: int) -> void: switch_count += 1)
	for window: Vector2i in [Vector2i(1216, 760), Vector2i(1360, 850), Vector2i(1920, 1080), Vector2i(1000, 700)]:
		root.size = window
		await process_frame
		await process_frame
		_check_geometry(battle, window)
	battle.update_viewer(-1, false)
	_check(battle.boards[0].visible and not battle.boards[1].visible, "local battle starts with board A in the main frame")
	battle.partner.switch_requested.emit()
	_check(battle.focused_player == 1 and battle.boards[1].visible and not battle.boards[0].visible
		and switch_count == 1, "partner control swaps the single displayed local board")
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	root.push_input(key, true)
	_check(battle.focused_player == 0 and switch_count == 2, "Tab selects the other visible local board")
	battle.update_viewer(1, false)
	_check(battle.focused_player == 1 and not battle.focus_player(0) and switch_count == 2,
		"a private guest view can never present the other board")
	battle.update_viewer(1, true)
	_check(battle.focus_player(0) and battle.boards[0].visible and switch_count == 3, "explicit observation allows partner focus")
	battle.update_viewer(1, false)
	_check(battle.focused_player == 1 and not battle.boards[0].visible, "removing observer permission restores the local board")
	battle.queue_free()
	await process_frame
	print("BATTLE VIEW %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(int(failures > 0))


func _check_geometry(battle: Control, window: Vector2i) -> void:
	var board: Rect2 = battle.boards[0].get_global_rect()
	var enemy: Rect2 = battle.enemy.get_global_rect()
	var left: Rect2 = battle.left_rail.get_global_rect()
	var right: Rect2 = battle.right_rail.get_global_rect()
	var partner: Rect2 = battle.partner.get_global_rect()
	var last_tile: Control = battle.boards[0].tiles.back()
	_check(is_equal_approx(board.size.x, board.size.y)
		and is_equal_approx(board.get_center().x, battle.get_global_rect().get_center().x),
		"%s central board remains square and aligned" % str(window))
	_check(board.encloses(last_tile.get_global_rect()), "%s all ten rows and columns fit inside the frame" % str(window))
	_check(enemy.end.y <= board.position.y and left.end.x <= board.position.x
		and right.position.x >= board.end.x and partner.position.x > board.get_center().x,
		"%s enemy and independent rails remain outside the central board" % str(window))


func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error(detail)
