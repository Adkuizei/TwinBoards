extends SceneTree

const BoardScene = preload("res://scenes/MatchBoard.tscn")
const BoardModel = preload("res://scripts/core/board_model.gd")
const FormalArt = preload("res://assets/art_v1/art_library.tres")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1216, 760)
	var board: PanelContainer = BoardScene.instantiate()
	root.add_child(board)
	board.set_board_span(460.0)
	board.position = Vector2(372, 135)
	var model := BoardModel.new(10, 108)
	model.generate()
	var initial := model.snapshot()
	board.show_board(initial, 10, true)
	await process_frame
	await process_frame
	var a := Vector2i(0, 0)
	var b := Vector2i(1, 0)
	var tile: Button = board.tiles[0]
	var fixed := tile.get_global_rect()
	var duration: float = board.animate_swap(a, b, 1.0, false)
	tile._pose_tween.pause()
	tile._pose_tween.custom_step(duration * 0.25)
	_expect(tile.motion.position.length() > 1.0 and tile.get_global_rect() == fixed,
		"invalid preview moves only its layer, offset %s and hitbox %s vs %s" % [
			str(tile.motion.position), str(tile.get_global_rect()), str(fixed)])
	tile._pose_tween.play()
	await create_timer(duration).timeout
	_expect(tile.motion.position.is_zero_approx() and board.rendered_cells == initial,
		"invalid rebound restores the pose without moving any authority IDs")

	board.animate_swap(a, b)
	await create_timer(0.13).timeout
	_expect(tile.motion.position.x > 0.0 and tile.get_global_rect() == fixed, "valid arc reaches the paired cell with fixed hitbox")
	model.swap(a, b)
	board.show_board(model.snapshot(), 10, false)
	_expect(tile.tile_id == initial[1].id and tile.motion.position.is_zero_approx(),
		"authoritative swap replaces the tile ID and returns the destination pose")
	board.animate_clear([a])
	await create_timer(0.17).timeout
	_expect(is_zero_approx(tile.visual.modulate.a) and tile.get_global_rect() == fixed,
		"clear shrinks and fades the old art while retaining its slot")
	board.reset_motion()

	var frozen := Vector2i(2, 3)
	var fog := Vector2i(3, 3)
	model.set_overlay(frozen, "freeze", 2)
	model.set_overlay(fog, "fog", 1)
	var before := model.snapshot()
	board.show_board(before, 10, false, [frozen])
	var frozen_view: Button = board.tiles[model.index_of(frozen)]
	var fog_view: Button = board.tiles[model.index_of(fog)]
	_expect(frozen_view.artwork.texture != null and frozen_view._overlay_icons.freeze.texture == FormalArt.obstacles.freeze,
		"the sourced transparent ice layer retains the tile artwork")
	_expect(fog_view.artwork.texture == null and fog_view._overlay_icons.fog.texture == FormalArt.obstacles.fog,
		"fog uses its official mask and hides both element and enhancement")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var path := "res://.godot/ui-check/phase8-board-overlays.png"
		_expect(root.get_texture().get_image().save_png(path) == OK, "native obstacle screenshot")
	var drops := model.drop({Vector2i(2, 5): true, Vector2i(2, 8): true})
	var refill: Dictionary = drops.filter(func(drop: Dictionary) -> bool: return drop.has("entry_y")).front()
	var expected_payload := drops.duplicate(true)
	var after := model.snapshot()
	board.show_board(after, 10, false, [frozen])
	var settle: float = board.show_drops(drops, 1.0)
	var generated: Button = board.tiles[model.index_of(refill.to)]
	var segment: Vector2i = Vector2i(refill.to.x, refill.entry_y)
	var clip_origin: float = board.cell_center(segment).y - board.cell_center(refill.to).y
	_expect(settle > 0.0 and generated.clip.clip_contents and is_equal_approx(generated.clip.offset_top, clip_origin),
		"refills originate at the real segmented entrance and clip under its blocker")
	_expect(drops == expected_payload and board.rendered_cells == after and board.rendered_cells != before,
		"motion keeps the drop payload immutable and all rendered IDs match authority")
	await create_timer(settle + 0.03).timeout
	_expect(not generated.clip.clip_contents and generated.motion.position.is_zero_approx() and generated.visual.scale == Vector2.ONE,
		"landing restores the final slot and unclamps its motion layer")
	model.damage_overlay(frozen, 1)
	board.show_board(model.snapshot(), 10, false, [frozen], false, {}, 1.0)
	_expect(frozen_view._overlay_icons.has("freeze") and board.rendered_cells[model.index_of(frozen)].overlays.freeze.health == 1,
		"partial damage retains the remaining ice as an authority-backed layer")
	model.damage_overlay(frozen, 1)
	board.show_board(model.snapshot(), 10, false, [], false, {}, 1.0)
	_expect(not frozen_view._overlay_icons.has("freeze") and frozen_view._retired_overlays.size() == 1,
		"full break retires the layer with a short fade")
	board.animate_swap(a, b, 1.0, true)
	board.hide()
	_expect(tile.motion.position.is_zero_approx() and tile.visual.modulate == Color.WHITE,
		"changing board focus cancels outgoing tweens and leaves no translucent residue")
	board.queue_free()
	await process_frame
	print("BOARD PRESENTATION %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
