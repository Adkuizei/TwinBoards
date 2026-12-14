extends "res://tests/solo_relay_test.gd"

var ending := false

func _wave_event(snapshot: Dictionary) -> void:
	super._wave_event(snapshot)
	if not ending and snapshot.wave.get("index")==23:
		ending = true
		_release_music()

func _release_music() -> void:
	await create_timer(.32).timeout
	var sound = main.score
	print("SOUND real cues ",sound.played," peak ",sound.peak)
	_check(sound.peak<=5 and sound.played.has_all(["relay","strike","land","swap","relic"]), "live cue mix in relay")
	var fade_out = main.create_tween()
	fade_out.tween_property(sound.music,"volume_db",-60,0.18)
	await fade_out.finished
	sound.silence()
