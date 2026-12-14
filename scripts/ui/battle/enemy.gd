extends VBoxContainer

const Art = preload("res://scripts/ui/game_art.gd")

@export_range(1, 100000, 1) var heavy_hit_threshold := 1000

var _previous_side := -1
var _previous_element := -1
var _previous_damage := -1
var _catalog: Dictionary = {}
var _defeated := false
var _boss_chapter := 0
var _speed := 1.0


func sync_next_view() -> void:
	_previous_side = -1
	$Status.sync_next_view()


func show_target(index: int, player: Dictionary, catalog: Dictionary = {}, stage_moves: int = 0,
		counter_multiplier: float = 1.0) -> void:
	var element: int = player.get("element", -1)
	var status: Dictionary = $Status.vitals(player)
	if _previous_side != index:
		$Avatar.reset_motion()
	_catalog = catalog
	_defeated = status.defeated
	$Avatar.show_avatar(element, catalog, _defeated, _boss_chapter)
	$Status.show_target(index, player, catalog, stage_moves, counter_multiplier)
	if _previous_side == index and _previous_element == element and status.damage > _previous_damage:
		play_hit(status.damage - _previous_damage)
	_previous_side = index
	_previous_element = element
	_previous_damage = status.damage


func play_hit(damage: int) -> void:
	if damage > 0:
		$Avatar.play_hit(_speed, damage >= heavy_hit_threshold)


func play_cast(speed: float = 1.0) -> void:
	$Avatar.play_cast(speed)


func show_boss(boss: Dictionary, chapter: int = 1) -> void:
	var next_chapter := Art.guardian_chapter(boss, chapter)
	$Status.show_boss(boss, next_chapter)
	if _boss_chapter != next_chapter:
		_boss_chapter = next_chapter
		$Avatar.show_avatar(_previous_element, _catalog, _defeated, _boss_chapter)


func impact_center() -> Vector2:
	return $Avatar.get_global_rect().get_center()


func set_reduced_motion(enabled: bool) -> void:
	$Avatar.set_reduced_motion(enabled)
	$Status.set_reduced_motion(enabled)


func set_feedback_speed(value: float) -> void:
	_speed = value
	$Status.set_feedback_speed(value)


func set_shake_enabled(enabled: bool) -> void:
	$Avatar.set_shake_enabled(enabled)


func cancel_feedback() -> void:
	$Avatar.reset_motion()
	$Status.finish_meter()
