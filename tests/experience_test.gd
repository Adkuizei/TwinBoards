extends "res://tests/solo_flow_test.gd"

const Words = preload("res://scripts/ui/words.gd")
var language := ""
var compact := false
var sizes := [Vector2i(1360,850),Vector2i(1920,1080),Vector2i(1216,760),Vector2i(1280,720)]

func _photos(key: String, inspect: Control = null, all_sizes := false) -> void:
	for dims in sizes if all_sizes and not compact else [sizes[0]]:
		root.size = dims
		await _settle_layout()
		var label := "eleven-%s-%s-%d" % [language,key,dims.x]
		await _shot(label)
		if inspect and not root.get_visible_rect().grow(1).encloses(inspect.get_global_rect()):
			_check(false,"outside "+label+" "+str(inspect.get_global_rect()))
		if root.get_texture().get_image().get_size()!=dims:
			_check(false,"unexpected resolution "+label)
	root.size = sizes[0]
	await _settle_layout()

func _run() -> void:
	compact = "--sample" in OS.get_cmdline_user_args()
	capture = true
	root.size = sizes[0]
	main = MainScene.instantiate()
	root.add_child(main)
	session=main.game
	session.swap_time=0
	session.wave_time=0
	var book = main.guide
	for code in ["en","zh"]:
		language=code
		main.options.set_language(int(code=="en"))
		main._menu_section("root")
		await _photos("home",main.menu.get_node("Stack"),true)
		main._menu_section("coop")
		await _photos("coop")
		main.choices.get_node("Lan").pressed.emit()
		await _photos("lan")
		main._home()
		main._menu_section("root")
		main.options.popup_centered()
		await _photos("settings")
		main.options.hide()
		book.credits()
		await _photos("credits",book.get_node("Page"))
		book.hide()
		book.open_book(session.game_configuration)
		_check(book.matches.size()==64,"64 relics")
		var config: Dictionary = book.config
		var missing := []
		for catalog in [config.relic_catalog,config.special_catalog,config.item_catalog,config.boss_catalog,config.skill_catalog,config.imprint_catalog]:
			for id in catalog:
				var row: Dictionary = catalog[id]
				for field in ["name","description"]:
					if not Words.English.data.has(row[field]):
						missing.append(row[field])
		_check(missing.is_empty(),"bilingual data "+str(missing))
		for i in 3:
			book.filters.get_child(0).select(i)
			book.refresh()
			await _photos(["relics","enhancements","items"][i],book.get_node("Page"),i==0)
			var art_count := 0
			for c in book.list.get_children():
				art_count += int(c.get_child(0).get_child(0) is TextureRect)
			_check(art_count == [64,8,8][i],"all official icons "+str(art_count))
		book.filters.get_child(0).select(0)
		for i in range(1,4):
			var picker: OptionButton = book.filters.get_child(i)
			for ix in range(1,picker.item_count):
				picker.select(ix)
				book.refresh()
				_check(book.matches.size()>0 and book.matches.size()<64,"filter %d/%d %d relics" % [i,ix,book.matches.size()])
			picker.select(0)
		book.hide()
		main.open_developer_lab()
		await _photos("lab")
		main._home()
		main.start_solo("campaign",6201)
		_draft()
		await _photos("routes",main.routes.get_node("Stack"),true)
		main._confirm_routes()
		_check(main.score.track=="battle","ordinary score")
		await _photos("battle",main.battle,true)
		_check(not main.get_node("BuildButton").get_global_rect().intersects(main.dual.packs[0].get_node("Wallet").get_global_rect()),"wallet and build action separated")
		_check(main.battle.paired,"paired")
		main._toggle_build()
		for side in 2:
			var details = book.last_build[side]
			for row in details.elements:
				var model = session.boards[side].distribution(row.element)
				_check(model.chance==row.chance and model.base_damage==row.base_damage and model.probabilities==row.probabilities,"exact odds %s/%s" % [side,row.element])
		await _photos("build",book.get_node("Page"),true)
		book.hide()
		main.battle.toggle_mode()
		await _photos("focus",main.battle,true)
		main.battle.toggle_mode()
		for i in 8:
			if session.phase != "playing": break
			var pair := _pick(false)
			session.submit(0,"swap",{"from":pair[0],"to":pair[1]})
		_check(session.phase=="shop" and main.score.track=="shop","shop score")
		var shop = main.market.get_node("Stack/Shops/P0")
		shop._select_offer(0)
		main.market.get_node("Stack/Shops/P1")._select_offer(4)
		await create_timer(1.0).timeout
		await _photos("shop",main.market.get_node("Stack"),true)
		_buy(shop,0,"upgrade")
		await _photos("bought")
		main._toggle_build()
		_check(book.last_build[0].elements[0].probabilities == session.players[0].pool.elements[0].probabilities and not session.players[0].pool_upgrades.is_empty(),"bought imprint counted")
		_check(main.last_stats.has("factor"),"published last wave factors")
		await _photos("growth")
		book.hide()
		main._home()
		await _photos("continue",main.menu.get_node("Stack"))
		main._new_run()
		await _photos("confirm")
		main.get_node("ConfirmOverwrite").hide()
		main.start_solo("quick",20261202)
		for stage in 3:
			_draft()
			main._confirm_routes()
			for i in 12:
				if session.phase!="playing": break
				var p:=_pick(false)
				session.submit(i%2,"swap",{"from":p[0],"to":p[1]})
			if session.phase=="shop":
				if stage==0:
					await _photos("quickshop")
				for side in 2:
					_buy(main.market.get_node("Stack/Shops/P%d"%side),side,"relic")
				main._confirm_shop()
		if session.phase!="won":
			print("quick end ",session.phase)
		else:
			_check(main.score.track=="victory","victory music")
			await create_timer(.55).timeout
			await _photos("won")
			main.outcome.get_node("Content/Stack/More").button_pressed=true
			await _photos("report")
		main._home()
		session.balance_overrides={"targets":[10000000],"steps":1}
		main.start_solo("quick",113)
		_draft()
		main._confirm_routes()
		var last:=_pick(false)
		session.submit(0,"swap",{"from":last[0],"to":last[1]})
		await _photos("lost")
		main._home()
		session.balance_overrides={}
		main.start_solo("campaign",6201)
		_draft()
		main._confirm_routes()
		main._home()
		_check(session.start_lab({"seed":6201,"steps":8,"sides":[{"enemy":2,"hp":5000,"skills":["freeze"],"boss":"delay"},{"enemy":1,"hp":5000,"skills":["rock"],"boss":"enhanced_ban"}]}),"lab bosses")
		_check(main.score.track=="boss","boss music")
		main.battle.toggle_mode()
		await _photos("boss")
		main._home()
		main._home()
		if compact: break
	_check(main.score.peak<=5,"voice cap")
	print("EXPERIENCE failures ",failures)
	quit(int(failures>0))
