extends "res://tests/solo_flow_test.gd"

func _boot() -> void:
	main = MainScene.instantiate()
	root.add_child(main)
	session = main.game
	session.swap_time = 0
	session.wave_time = 0
	await _settle_layout()

func _signature() -> Array:
	var all := [session.stage, session.phase,session.steps,session.players.duplicate(true),
		session._route_random.state,session._shop_random[0].state,session._shop_random[1].state,session._stock_serial,
		session._inventory_serial,session._previous_elements.duplicate(),session._pending_routes.duplicate(true),
		session._boss.duplicate(true),session.stage_moves,session.bonus_steps]
	for board in session.boards:
		all.append([board.rng.state,board.snapshot(),board.pool_snapshot(),board._tile_serial])
	return all

func _restart_at(phase: String) -> bool:
	var old := _signature()
	main.queue_free()
	await process_frame
	await _boot()
	_check(main.save.available and main.choices.get_node("Resume").is_visible_in_tree(),"continue available for "+phase)
	main.choices.get_node("Resume").pressed.emit()
	_check(session.phase == phase and old==_signature(),"exact restoration including RNG and stock "+phase)
	if old != _signature():
		for i in mini(old.size(),_signature().size()):
			if old[i]!=_signature()[i]:
				print("diff index ",i, str(old[i]).left(75)," vs ",str(_signature()[i]).left(75))
		quit(1)
		return false
	await _settle_layout()
	return true

func _run() -> void:
	await _boot()
	main.start_solo("campaign",6201)
	_draft()
	var draft = main._relic_draft.duplicate()
	if not await _restart_at("route"):return
	_check(main._relic_draft==draft and main._routes_ready(),"uncommitted selections survive")
	main._confirm_routes()
	var p := _pick(false)
	var cmd := {"from":p[0],"to":p[1]}
	session.submit(0,"swap",cmd)
	_check(session.phase=="playing","stable post-combat checkpoint")
	if not await _restart_at("playing"):return
	var control = preload("res://scripts/core/game_session.gd").new()
	root.add_child(control)
	control.game_configuration=session.game_configuration
	control.swap_time=0
	control.wave_time=0
	main.save.restore(control)
	var pair := _pick(false)
	var second := {"from":pair[0],"to":pair[1]}
	control.submit(1,"swap",second)
	session.submit(1,"swap",second)
	_check(control.players==session.players and control._shown_boards==session._shown_boards,"immediate post-restore match")
	for turn in 8:
		if session.phase!="playing":break
		pair=_pick(false)
		second={"from":pair[0],"to":pair[1]}
		control.submit(0,"swap",second)
		session.submit(0,"swap",second)
	_check(session.phase=="shop" and control.players==session.players and control._shown_boards==session._shown_boards,"next result including stage payout")
	control.queue_free()
	if not await _restart_at("shop"):return
	var offer: Dictionary = session.players[0].offers[0]
	var buy := {"index":0,"stock_token":offer.stock_token,"offer_id":offer.id,"expected_price":offer.price}
	_check(session.submit(0,"buy",buy),"paid once")
	_buy(main.market.get_node("Stack/Shops/P1"),1,"upgrade")
	_buy(main.market.get_node("Stack/Shops/P1"),1,"item")
	var f := FileAccess.open(main.save.path,FileAccess.WRITE)
	f.store_string("partial")
	f.close()
	if not await _restart_at("shop"):return
	var gold: int = session.players[0].gold
	_check(not session.submit(0,"buy",buy) and session.players[0].gold==gold,"corrupt primary recovered, stale stock rejected")
	main._confirm_shop()
	if not await _restart_at("route"):return
	_check(session.stage==2,"both ready once")
	main._home()
	main._new_run()
	_check(main.get_node("ConfirmOverwrite").visible and session.phase=="menu","overwrite requires confirmation")
	main.get_node("ConfirmOverwrite").hide()
	main.start_solo("quick",45)
	main._home()
	main._resume()
	_check(session.stage==2 and session.run_mode=="campaign","quick run leaves save alone")
	main._home()
	main.game.game_configuration=preload("res://data/phase6/game_configuration.tres")
	main.start_solo("campaign",6201)
	var legacy=main.save.current()
	legacy.erase("rules")
	main.save._commit(legacy)
	if not await _restart_at("route"):return
	_check(session.game_configuration.resource_path=="res://data/phase6/game_configuration.tres","untagged campaign retains old rules")
	main.save._commit({"ended":true})
	_check(main.save.current().is_empty(),"terminal marker invalidates both copies")
	print("SAVE failures ",failures)
	quit(int(failures>0))
