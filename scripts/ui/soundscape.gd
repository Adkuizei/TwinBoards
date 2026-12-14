extends Node

const ROOT := "res://assets/score/"
var track := ""
var gain := 0.55
var effects := 0.62
var music := AudioStreamPlayer.new()
var tail := AudioStreamPlayer.new()
var fade: Tween
var sounds := {}
var voices := []
var last := {}
var played := {}
var peak := 0

func _ready() -> void:
	add_child(music)
	add_child(tail)
	for i in 5:
		var player := AudioStreamPlayer.new()
		voices.append(player)
		add_child(player)
	for id in ["land","strike","coin","swap","relic","relay","growth","mirror","twin","gold","infection","sharp","echo","bomb"]:
		sounds[id] = load(ROOT+id+".wav")

func configure(opts) -> void:
	gain = opts.music
	effects = opts.volume
	if fade:
		fade.kill()
		tail.stop()
	music.volume_db = level()
	if effects == 0:
		for player in voices:
			player.stop()

func level() -> float:
	return linear_to_db(maxf(0.00001,gain))-7.0

func follow(snapshot: Dictionary) -> void:
	var scene := "menu"
	match snapshot.phase:
		"playing":
			scene = "boss" if not snapshot.boss.is_empty() or snapshot.get("lab_bosses",[]).any(func(b):return not b.is_empty()) else "battle"
		"shop": scene = "shop"
		"won": scene = "victory"
	if track == scene:
		return
	track = scene
	if DisplayServer.get_name()=="headless":
		return
	if fade:
		fade.kill()
	var temp := tail
	tail = music
	music = temp
	music.stop()
	var stream: AudioStreamWAV = load(ROOT+track+".wav").duplicate()
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
	music.stream = stream
	music.volume_db = -60
	music.play()
	fade = create_tween().set_parallel()
	fade.tween_property(music,"volume_db",level(),0.48)
	fade.tween_property(tail,"volume_db",-60,0.34)
	fade.chain().tween_callback(tail.stop)

func cue(key: String, pitch: float = 1.0, db: float = -13) -> void:
	if effects <= 0 or not sounds.has(key):
		return
	var now := Time.get_ticks_msec()
	if now - last.get(key,-1000) < 135:
		return
	var playing := 0
	for player in voices:
		playing += int(player.playing)
	if playing >= voices.size():
		return
	for player in voices:
		if player.playing:
			continue
		player.stream = sounds[key]
		player.pitch_scale = clampf(pitch,0.78,1.35)
		player.volume_db = linear_to_db(effects)+db-1.5*playing
		player.play()
		played[key] = played.get(key,0)+1
		peak = maxi(playing+1,peak)
		last[key] = now
		break

func proc(events: Array, speed: float) -> void:
	var selected := ""
	var relic := false
	var stamp := 9223372036854775807
	for event in events:
		var key: String = event.get("special","")
		if key.is_empty():
			key = event.get("kind","")
		if sounds.has(key) and last.get(key,-1)<stamp:
			selected = key
			stamp = last.get(key,-1)
		relic = relic or not str(event.get("relic","")).is_empty()
	if selected != "":
		cue(selected,1.0+0.06*(speed-1))
	if relic:
		cue("relic",1.0,-17)

func silence() -> void:
	if fade:
		fade.kill()
	for player in voices + [music,tail]:
		player.stop()
		player.stream = null
