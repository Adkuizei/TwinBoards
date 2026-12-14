extends "res://tests/continuation_test.gd"

const Words = preload("res://scripts/ui/words.gd")
const Expected := "user://test-restart11-expected"
func _run() -> void:
	if "--restart-test" not in OS.get_cmdline_user_args():
		quit(2)
		return
	await _boot()
	var opts=main.options
	var score=main.score
	await create_timer(.55).timeout
	_check(score.track=="menu" and score.music.playing,"menu audio stream playing")
	if "--write" in OS.get_cmdline_user_args():
		opts.set_language(1)
		opts.stack.get_node("Master").value=.73
		opts.stack.get_node("Music").value=.41
		opts.slider.value=.38
		opts.speed_picker.select(1)
		opts.shake_box.button_pressed=false
		opts.reduced_box.button_pressed=true
		opts.stack.get_node("Resolution").select(1)
		opts.stack.get_node("Mode").select(0)
		opts._display()
		opts._save()
		main.start_solo("campaign",6201)
		_draft()
		main._confirm_routes()
		var first := _pick(false)
		session.submit(0,"swap",{"from":first[0],"to":first[1]})
		_check(session.phase=="playing" and main.save.available,"checkpoint on disk")
		var before := _signature()
		var moves: Array=[]
		main.save.path = "user://test-restart11-reference"
		for step in 8:
			if session.phase!="playing":break
			var move := _pick(false)
			moves.append({"from":move[0],"to":move[1]})
			session.submit(1,"swap",moves.back())
		var ref := FileAccess.open(Expected,FileAccess.WRITE)
		ref.store_var([before,moves,_signature()])
		ref.close()
		_check(session.phase=="shop","uninterrupted reference includes clear and stock roll")
	else:
		_check(Words.language=="en" and opts.rate==1.5 and opts.reduced and not opts.shake,"language and motion restored from a different process")
		_check(is_equal_approx(opts.volume,.38) and is_equal_approx(opts.music,.41) and is_equal_approx(opts.master,.73),"three volumes restored")
		_check(root.mode==Window.MODE_WINDOWED and root.size==Vector2i(1280,720),"window and resolution restored")
		var ref:= FileAccess.open(Expected,FileAccess.READ)
		var expected: Array=ref.get_var()
		ref.close()
		main._resume()
		_check(_signature()==expected[0],"cross-process restore before action")
		if session.phase!="playing":
			quit(1)
			return
		for move in expected[1]:session.submit(1,"swap",move)
		_check(_signature()==expected[2],"restored and uninterrupted settlement, stock and all RNG streams identical")
		_check(not session.snapshot(0,false).players[1].has("build"),"no hidden pool in private snapshot")
		var shop = main.market.get_node("Stack/Shops/P0")
		var equipped=shop.current.relics
		shop.current.relics=["pocket_ledger"]
		_check("Ledger" in shop.synergy({"kind":"item","id":"hammer","name":"Breaker"}) and shop.synergy({"kind":"upgrade","id":"x","property":"twin","name":"Fire Twins"}).is_empty(),"offer checks equipped trigger and rejects non-match")
		shop.current.relics=equipped
		var boss = preload("res://scripts/core/campaign_data.gd").boss("element_wall",0,0)
		_check(not Words.formatted(boss.description).contains("元素"),"localized formatted boss")
		for name in ["battle","shop","boss","victory","menu"]:
			score.follow({"phase":"playing" if name in ["battle","boss"] else ("won" if name=="victory" else name),"boss":{"id":"delay"} if name=="boss" else {}})
			await create_timer(.58).timeout
			_check(score.track==name and score.music.playing and not score.tail.playing and score.music.stream.loop_end>0 and absf(score.music.volume_db-score.level())<0.1,"music transition "+name)
		for key in ["sharp","growth","bomb","twin","mirror","gold","echo","infection"]:
			for i in 14:
				score.proc([{"special":key}],1.0)
			_check(score.played.get(key)==1,"coalesced "+key)
			await create_timer(.19).timeout
		for key in score.sounds:
			score.cue(key)
		_check(score.peak==5,"hard cap on concurrent generated cues")
		opts.stack.get_node("Music").value=0
		opts.slider.value=0
		_check(score.music.volume_db < -70 and score.voices.all(func(v):return not v.playing),"music and effects mute")
		opts.stack.get_node("Master").value=0
		_check(AudioServer.is_bus_mute(0),"master mute")
		opts.stack.get_node("Mode").select(1)
		opts._display()
		await create_timer(.38).timeout
		_check(root.mode==Window.MODE_FULLSCREEN,"fullscreen switch")
		opts.stack.get_node("Mode").select(0)
		opts._display()
		await create_timer(.3).timeout
		_check(root.mode==Window.MODE_WINDOWED,"return windowed")
	print("RESTART AUDIO failures ",failures)
	quit(int(failures>0))
