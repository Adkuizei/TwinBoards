extends Resource

@export_group("Wave pacing")
@export var tier_starts: Array[int] = [3, 6, 10]
@export var tier_speeds: Array[float] = [1.0, 1.25, 1.6, 2.35]
@export var tier_names: Array[String] = ["连锁", "强化连锁", "爆发连锁", "超限连锁"]
@export_range(0.02, 0.30, 0.01) var clear_prepare := 0.06
@export_range(0.02, 0.30, 0.01) var clear_shrink := 0.09
@export_range(0.08, 0.50, 0.01) var attack_time := 0.22
@export_range(0.0, 0.05, 0.005) var heavy_hit_pause := 0.025
@export_group("Texture and particle budget")
@export_range(1, 64, 1) var max_particles_per_wave := 20
@export_range(6, 128, 1) var max_live_nodes := 44
@export_range(1, 32, 1) var max_effect_marks := 9
@export_range(16, 180, 1) var attack_size := 58.0
@export_range(12, 180, 1) var mark_size := 49.0
@export var element_colors: Array[Color] = [Color("#ffcc5a"), Color("#8fce55"), Color("#57c5e0"), Color("#ff7952"), Color("#c59766")]

@export_group("Board motion")
@export_range(0.02, 0.3, 0.01) var tile_hover_time := 0.08
@export_range(1.0, 1.25, 0.01) var tile_hover_scale := 1.06
@export_range(0.04, 0.3, 0.01) var tile_swap_time := 0.11
@export_range(0.04, 0.3, 0.01) var tile_reject_time := 0.12
@export_range(0.0, 0.5, 0.01) var tile_swap_arc := 0.18
@export_range(0.0, 22.0, 0.5) var tile_swap_tilt := 7.0
@export_range(1.0, 1.30, 0.01) var tile_clear_scale := 1.10
@export_range(0.0, 0.8, 0.01) var tile_shrink_scale := 0.20
@export_range(0.02, 0.25, 0.01) var tile_drop_min := 0.08
@export_range(0.05, 0.5, 0.01) var tile_drop_max := 0.24
@export_range(0.005, 0.08, 0.001) var tile_drop_per_row := 0.025
@export_range(0.03, 0.3, 0.01) var tile_land_time := 0.09
@export var tile_fall_scale := Vector2(0.90, 1.12)
@export var tile_land_scale := Vector2(1.13, 0.84)
@export_range(0.04, 0.4, 0.01) var tile_change_time := 0.14


func tier(wave: int) -> int:
	var index := 0
	for start: int in tier_starts:
		if wave >= start:
			index += 1
	return index


func speed(wave: int) -> float:
	return maxf(0.5, tier_speeds[mini(tier(wave), tier_speeds.size() - 1)]) if not tier_speeds.is_empty() else 1.0


func tier_name(wave: int) -> String:
	return tier_names[mini(tier(wave), tier_names.size() - 1)] if not tier_names.is_empty() else "连锁"
