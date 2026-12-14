extends VBoxContainer

const SLOT_COUNT := 5
const Art = preload("res://scripts/ui/game_art.gd")

@export_category("Steps")
@export var step_color := Color("#54351f")
@export var final_step_color := Color("#a24429")
@export_range(0, 5, 1) var low_step_threshold := 2
@export_category("Relics")
@export var relic_slot_size := Vector2(72, 75)
@export var empty_relic_color := Color("#d8b889")
@export var relic_flash := Color(1.42, 1.17, 0.84, 1)
@export_range(0.08, 0.5, 0.01) var relic_flash_duration := 0.20
@export_range(1.02, 1.28, 0.01) var relic_flash_scale := 1.15
@export var counter_skin: StyleBox = preload("res://scenes/battle/Counter.tres")
@export var relic_panel_skin: StyleBox = preload("res://scenes/battle/Tray.tres")
@export var relic_slot_skin: StyleBox
## Optional battle-only portrait overrides keyed by relic ID.
@export var relic_icons: Dictionary[String, Texture2D] = {}

var _relic_ids: Array = []
var _feedback: Dictionary = {}
var _previous_steps := -1
var _gold := -1
var _roll: Tween
var _bounce: Tween
var _toast: Tween
var reduced_motion := false
@export var coin_time := 0.36
@export var reminder_time := 0.32

@onready var count: Label = $StepPlate/StepValue/Count
@onready var bonus: Label = $StepPlate/StepValue/Bonus
@onready var coins: Label = $Wallet/Row/Coins
@onready var relic_slots: HFlowContainer = $RelicPanel/Content/Relics


const Words = preload("res://scripts/ui/words.gd")

func _ready() -> void:
	var counter := counter_skin if counter_skin != null else Art.panel_skin("counter", 24, Vector4(14, 6, 14, 7))
	var legend := relic_panel_skin if relic_panel_skin != null else Art.panel_skin("relic_panel", 29, Vector4(13, 23, 13, 23))
	var slot_skin: StyleBox = relic_slot_skin if relic_slot_skin != null else StyleBoxEmpty.new()
	if counter != null:
		$StepPlate.add_theme_stylebox_override("panel", counter)
		$Wallet.add_theme_stylebox_override("panel", counter)
	if legend != null:
		$RelicPanel.add_theme_stylebox_override("panel", legend)
	for slot: Button in relic_slots.get_children():
		slot.custom_minimum_size = relic_slot_size
		if slot_skin != null:
			for style_name in ["normal", "hover", "pressed"]:
				slot.add_theme_stylebox_override(style_name, slot_skin)


func update_player(info: Dictionary, base_steps: int, bonus_steps: int, catalog: Dictionary = {},
		campaign: bool = true) -> void:
	var equipped: Array = info.get("relics", [])
	if _relic_ids != equipped:
		cancel_feedback()
		_relic_ids = equipped.duplicate()
	count.text = str(base_steps)
	var total := base_steps + bonus_steps
	if total < _previous_steps and not reduced_motion:
		if _bounce:
			_bounce.kill()
		count.pivot_offset = count.size * 0.5
		count.scale = Vector2.ONE * (1.29 if total <= low_step_threshold else 1.16)
		_bounce = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_bounce.tween_property(count, "scale", Vector2.ONE, reminder_time)
	_previous_steps = total
	count.add_theme_color_override("font_color", final_step_color if base_steps + bonus_steps <= low_step_threshold else step_color)
	bonus.visible = bonus_steps > 0
	bonus.text = "+%d" % bonus_steps
	var step_hint := Words.t("剩余共享步数 %d") % (base_steps + bonus_steps)
	if campaign:
		step_hint = Words.t("基础 %d 步，追加 %d 步。只有剩余基础步数计入奖励。") % [base_steps, bonus_steps]
	$StepPlate.tooltip_text = step_hint
	count.tooltip_text = step_hint
	bonus.tooltip_text = step_hint

	var amount := int(info.get("gold", 0))
	if amount != _gold:
		if _roll:
			_roll.kill()
		coins.add_theme_font_size_override("font_size", clampi(floori(185.0 / maxi(3, str(amount).length())), 16, 41))
		if amount > _gold and _gold >= 0 and not reduced_motion:
			_roll = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_roll.tween_method(func(value: float): coins.text = str(roundi(value)), float(coins.text), float(amount), coin_time)
		else:
			coins.text = str(amount)
		_gold = amount
	var wallet_hint := Words.t("金币 %d") % amount
	if campaign:
		wallet_hint += Words.t(" · 预计利息 +%d") % int(info.get("interest", 0))
	var upgrades: Array = info.get("pool_upgrades", [])
	if not upgrades.is_empty():
		wallet_hint += "\n" + Art.upgrade_summary(upgrades)
	$Wallet.tooltip_text = wallet_hint
	coins.tooltip_text = wallet_hint

	for index in mini(SLOT_COUNT, relic_slots.get_child_count()):
		var slot: Button = relic_slots.get_child(index)
		var id := str(equipped[index]) if index < equipped.size() else ""
		slot.show_relic(id, index + 1, catalog)
		if id.is_empty():
			slot.text = "◇"
			slot.add_theme_font_size_override("font_size", 37)
			slot.add_theme_color_override("font_color", empty_relic_color)
			slot.add_theme_color_override("font_hover_color", empty_relic_color)
		else:
			slot.remove_theme_color_override("font_hover_color")
			slot.add_theme_color_override("icon_hover_color", Color.WHITE)
			if relic_icons.has(id):
				slot.icon = relic_icons[id]


func coin_center() -> Vector2:
	return $Wallet/Row/Coin.get_global_rect().get_center()


func play_relics(ids: Array, speed: float = 1.0) -> void:
	for index in mini(_relic_ids.size(), relic_slots.get_child_count()):
		if str(_relic_ids[index]).is_empty() or _relic_ids[index] not in ids:
			continue
		var slot: Button = relic_slots.get_child(index)
		if _toast:
			_toast.kill()
		$Proc.text = slot.tooltip_text.get_slice("\n", 0)
		$Proc.show()
		$Proc.modulate.a = 1.0
		_toast = create_tween()
		_toast.tween_property($Proc, "modulate:a", 0.0, 0.25).set_delay(0.72)
		_toast.tween_callback($Proc.hide)
		if reduced_motion:
			continue
		var last: Tween = _feedback.get(index)
		if last:
			last.kill()
		slot.pivot_offset = slot.size / 2.0
		slot.scale = Vector2.ONE * relic_flash_scale
		slot.modulate = relic_flash
		var rebound := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rebound.tween_property(slot, "scale", Vector2.ONE, relic_flash_duration / maxf(0.25, speed))
		rebound.tween_property(slot, "modulate", Color.WHITE, relic_flash_duration / maxf(0.25, speed))
		_feedback[index] = rebound


func cancel_feedback() -> void:
	for anim in [_bounce, _roll, _toast]:
		if anim:
			anim.kill()
	$Proc.hide()
	count.scale = Vector2.ONE
	_previous_steps = -1
	if _gold >= 0:
		coins.text = str(_gold)
	_gold = -1
	for tween: Tween in _feedback.values():
		tween.kill()
	_feedback.clear()
	for slot: Button in relic_slots.get_children():
		slot.scale = Vector2.ONE
		slot.modulate = Color.WHITE
