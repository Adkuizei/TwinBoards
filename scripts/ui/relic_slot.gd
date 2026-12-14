extends Button

const Art = preload("res://scripts/ui/game_art.gd")


const Words = preload("res://scripts/ui/words.gd")

func show_relic(id: String, position_number: int, catalog: Dictionary = {}) -> void:
	var relic := Art.relic_info(id, catalog)
	remove_theme_color_override("font_color")
	remove_theme_color_override("icon_normal_color")
	if id.is_empty():
		text = Words.t("空槽 %d") % position_number
		icon = null
		tooltip_text = Words.t("可在商店装备遗物")
		return
	icon = Art.relic_art(id, relic)
	icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text = ""
	if icon == null:
		icon = Art.relic_art(id, relic, true)
		icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		text = str(relic.get("name", id)).left(2)
		clip_text = true
	var color := Art.rarity_color(relic.get("rarity", ""))
	add_theme_color_override("font_color", Art.ink_color(color))
	add_theme_color_override("icon_normal_color", Color.WHITE)
	tooltip_text = Art.relic_tooltip(relic) if not relic.is_empty() else id


