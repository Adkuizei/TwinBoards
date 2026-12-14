extends Node

## F6 then number keys to compare states in the real battle scene.
@export_enum("普通", "满槽", "障碍", "双 Boss", "队友完成", "高额金币") var state_index := 1
@export var dual_board := false
@export var seed_value := 6201
@onready var game = $Game
@onready var session = $Game/GameSession


func _ready() -> void:
	if OS.is_debug_build():
		show_case(state_index)


func _unhandled_key_input(event: InputEvent) -> void:
	if OS.is_debug_build() and event.is_pressed() and not event.is_echo() and event.keycode in range(KEY_1, KEY_6 + 1):
		show_case(event.keycode - KEY_1)


func show_case(index: int) -> void:
	var first := {"enemy": 2, "hp": 5000, "skills": ["freeze"]}
	var other := {"enemy": 1, "hp": 5000, "skills": ["curse"]}
	if index != 0:
		first.relics = ["indigo_reservoir", "pocket_ledger", "element_aid", "gold_seed", "ash_bellows"]
		first.items = ["chaos_dice", "hammer", "prism"]
	if dual_board and index > 0:
		other.relics = ["blast_stamp", "water_echo", "chain_echo", "counterbeat_ratchet", "blue_glass_eye"]
		other.items = ["dye", "bell", "compass"]
		other.skills = ["rock", "freeze"]
	if index == 3:
		first.boss = "delay"
		other.boss = "enhanced_ban"
	if not session.start_lab({"seed": seed_value, "steps": 2 if index == 5 else 8, "sides": [first, other]}):
		push_error("预览配装无效")
		return
	if index == 2:
		for i in 6:
			session.boards[0].set_overlay(Vector2i(i + 2, i + 2), ["freeze", "rock", "vine", "curse", "seal", "fog"][i])
		session._shown_boards = session._capture_boards()
	if index == 4:
		session.players[1].damage = session.players[1].max_hp
	if index == 5:
		session.players[0].gold = 1234567
	if index > 0:
		session.players[0].damage = 1580
		session.players[1].damage = maxi(3150, session.players[1].damage)
	session._publish()
	game.battle.focus_player(0)
	if dual_board and not game.battle.paired:
		game.battle.toggle_mode()
