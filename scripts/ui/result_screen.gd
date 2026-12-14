extends PanelContainer

signal restart_requested
signal home_requested

const Art = preload("res://scripts/ui/game_art.gd")


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	$Stack/Again.pressed.connect(func(): restart_requested.emit())
	$Stack/More.toggled.connect(func(open: bool) -> void:
		$Stack/Details.visible = open
		$Stack/Rewards.visible = open and campaign_rewards
		$Stack/More.text = Words.t("收起战报") if open else Words.t("展开战报")
	)
	$Stack/Home.pressed.connect(func(): home_requested.emit())


func update_result(state: Dictionary, may_restart: bool) -> void:
	$Stack/Details.show()
	$Stack/More.hide()
	$Stack/Highlights.hide()
	$Stack/More.set_pressed_no_signal(false)
	$Stack/More.text = Words.t("展开战报")
	var phase: String = state.get("phase", "")
	var campaign: bool = state.get("run_mode", "quick") == "campaign"
	var title: Label = $Stack/Heading
	$Stack/Again.visible = may_restart
	$Stack/Rewards.visible = false
	if phase == "disconnected":
		title.text = Words.t("联机已断开")
		title.add_theme_color_override("font_color", Color("#805026"))
		$Stack/Details.text = Words.t("%s\n返回主菜单即可重新创建或加入房间。") % state.get("recent", Words.t("连接中断。"))
		return
	var won := phase == "won"
	title.text = Words.t("远征完成") if won else Words.t("远征结束" if campaign else "挑战结束")
	title.add_theme_color_override("font_color", Color("#345d3e") if won else Color("#9c4d33"))
	var players: Array = state.get("players", [{}, {}])
	var first: Dictionary = players[0]
	var second: Dictionary = players[1]
	var progression := Words.t("远征 %s · 第 %d / %d 场") % [Art.encounter_code(state), state.get("stage", 1), state.get("stage_count", 24)] if campaign else Words.t("第 %d / %d 关") % [state.get("stage", 1), state.get("stage_count", 3)]
	$Stack/Details.text = Words.t("%s\n%s\n敌方剩余生命   A  %d / %d     B  %d / %d\n造成伤害   A  %d     B  %d") % [
		Words.t("双方已击败所有守关者") if won else Words.t("共享步数耗尽"),
		progression,
		first.get("remaining_hp", first.get("remaining", 0)), first.get("max_hp", first.get("target", 0)),
		second.get("remaining_hp", second.get("remaining", 0)), second.get("max_hp", second.get("target", 0)),
		first.get("damage", first.get("score", 0)), second.get("damage", second.get("score", 0)),
	]
	if campaign and won:
		$Stack/Rewards.visible = true
		$Stack/Rewards/A.text = Words.t("玩家 A · 末战结算\n") + Art.reward_details(first.get("reward", {}))
		$Stack/Rewards/B.text = Words.t("玩家 B · 末战结算\n") + Art.reward_details(second.get("reward", {}))
	if not may_restart:
		$Stack/Details.text += Words.t("\n可返回主菜单")



var campaign_rewards := false

func show_highlights(people: Array, catalog: Dictionary, peaks: Array, longest: int, shared: int, animate: bool) -> void:
	campaign_rewards = $Stack/Rewards.visible
	$Stack/Details.hide()
	$Stack/Rewards.hide()
	$Stack/More.show()
	$Stack/Highlights.show()
	$Stack/Highlights/Record.text = Words.t("最长连锁  %d 波     ·     双盘共鸣  %d 波") % [longest, shared]
	for side in 2:
		var panel := $Stack/Highlights/Teams.get_child(side)
		var player: Dictionary = people[side]
		var peak: Label = panel.get_node("Peak")
		peak.text = Words.t("%s   ·   单步最高伤害 %d") % [Art.player_name(side), peaks[side]]
		peak.add_theme_color_override("font_color", Art.PLAYER_COLORS[side])
		var icons := panel.get_node("Icons")
		for child in icons.get_children():
			icons.remove_child(child)
			child.queue_free()
		for id: String in player.get("relics", []):
			if id.is_empty():
				continue
			var icon := TextureRect.new()
			var relic := Art.relic_info(id, catalog)
			icon.texture = Art.relic_art(id, relic, true)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.custom_minimum_size = Vector2(68, 68)
			icon.tooltip_text = Art.relic_tooltip(relic)
			icons.add_child(icon)
		panel.get_node("Tally").present(player.get("reward", {}) if campaign_rewards else {}, animate)
