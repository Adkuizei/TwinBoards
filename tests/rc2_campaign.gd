extends "res://tests/solo_flow_test.gd"
const Sim=preload("res://tests/balance/rc2_sim.gd")
func _run():
	var trace=[]
	root.size=Vector2i(1216,760)
	main=MainScene.instantiate()
	root.add_child(main)
	session=main.game
	session.swap_time=0
	session.wave_time=0
	main.options.skip=true
	var expected=Sim.new().run(self,6401,{"trace":trace,"game_configuration":session.game_configuration,"run_mode":"campaign"})
	print("oracle ",expected.won," commands ",trace.size())
	for solo in [true,false]:
		if not solo:
			main.score.silence()
			main.queue_free()
			await process_frame
			main=MainScene.instantiate()
			root.add_child(main)
			session=main.game
			session.swap_time=0
			session.wave_time=0
			main.options.skip=true
		main.options.set_language(int(solo))
		if solo:main.start_solo("campaign",6401)
		else:session.start(6401,"campaign")
		for row in trace:
			var who:int=row[0]
			var op:String=row[1]
			var p:Dictionary=row[2]
			match op:
				"route","opening_relic":
					if op=="route":main._on_route(p.index,who)
					else:main._on_opening_relic(p.id,who)
					if solo:
						if row[4]=="route":continue
						main._confirm_routes()
				"ready":
					if solo and row[4]=="shop": continue
					main._switch_shop(who)
					main.market.get_node("Stack/Shops/P%d/Finish"%who).pressed.emit()
				"buy":
					main._switch_shop(who)
					var store=main.market.get_node("Stack/Shops/P%d"%who)
					var cell=store._select_offer(p.index)
					var owner=session.players[who]
					store.pick(cell)
					match cell.data.kind:
						"relic":
							var ix=owner.relics.find("")
							store.pick(store.get_node("Satchel/Equip%d"%ix) if ix>=0 else store.bag.get_child(0))
						"upgrade":store.pick(store.get_node("Satchel/Seal"))
						"item":store.pick(store.get_node("Satchel/Item%d"%owner.consumables.find({})))
				_:
					if not main._submit(who,op,p):
						push_error("Rejected "+str(row))
						quit(1)
						return
			var actual=[session.stage,session.phase,session._route_random.state,session._shop_random[0].state,session._shop_random[1].state,session.players[0].gold,session.players[1].gold]
			if actual!=row.slice(3):
				print("DIVERGENCE ",row," actual ",actual)
				quit(1)
				return
			if op=="swap" and session.phase!="playing":
				print("solo=",solo," ",session.stage," ",session.phase," ",session.players[0].gold,"/",session.players[1].gold)
			await process_frame
		_check(session.phase=="won" and session.stage==24,"RC2 24/24 and RNG, phase and both balances match, solo="+str(solo))
		if DisplayServer.get_name()!="headless":
			await _settle_layout()
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.godot/rc2-win-"+str(solo)+".png")
		main._home()
	main.score.silence()
	print("RC2 FLOW ",failures)
	quit(int(failures>0))
