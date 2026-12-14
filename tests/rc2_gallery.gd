extends SceneTree
var main
var game
var failures:=0
var movie:=false
var destination:String
var pointer:Polygon2D
var lang:="zh"
var place:Vector2
var store

func _initialize():
	call_deferred("_run")

func wait_frames(n:int):
	for i in n: await process_frame

func verify(ok:bool,key:String):
	if not ok:failures+=1
	print("PASS " if ok else "FAIL ",key)

func photo(key:String,modal=null):
	await wait_frames(3)
	if modal:
		var r=modal.get_node("Page").get_global_rect()
		var box=root.get_visible_rect()
		var closer=modal.find_child("Close",true,false)
		if not closer:closer=modal.find_child("Back",true,false)
		verify(box.encloses(r) and r.size.y<=box.size.y*.8 and r.size.x<=box.size.x*.801 and r.get_center().distance_to(box.get_center())<2 and r.encloses(closer.get_global_rect()),key+str(root.size)+" "+str(r))
	if movie:
		await wait_frames(19)
		return
	await RenderingServer.frame_post_draw
	var pic=root.get_texture().get_image()
	verify(pic.get_size()==root.size and pic.save_png(destination+"/"+lang+"-"+key+"-"+str(root.size.x)+".png")==OK,"capture "+key)

func move(point:Vector2,down:=false):
	var e=InputEventMouseMotion.new()
	e.position=point
	e.global_position=point
	e.relative=point-place
	e.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
	place=point
	root.push_input(e,true)
	if pointer:pointer.position=point

func travel(point:Vector2,down:=false):
	var start=place
	var n=14 if movie else 2
	for i in n:
		move(start.lerp(point,smoothstep(0,1,float(i+1)/n)),down)
		await process_frame

func press(down:bool):
	var e=InputEventMouseButton.new()
	e.position=place
	e.global_position=place
	e.pressed=down
	e.button_index=MOUSE_BUTTON_LEFT
	e.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(e,true)

func click(node):
	await travel(node.get_global_rect().get_center())
	press(true)
	press(false)
	await wait_frames(3)

func drag(src,target,key:=""):
	await travel(src.get_global_rect().get_center())
	press(true)
	await process_frame
	var point=target.get_global_rect().get_center()
	await travel(place.lerp(point,.6),true)
	if key!="":
		verify(store.get_node("Ghost").visible,"drag lifted "+key)
		await photo(key)
	await travel(point,true)
	press(false)
	await wait_frames(12 if movie else 3)

func esc():
	var e=InputEventKey.new()
	e.keycode=KEY_ESCAPE
	e.pressed=true
	root.push_input(e,true)
	e.pressed=false
	root.push_input(e,true)
	await wait_frames(2)

func matrix(key:="shop"):
	for dim in [Vector2i(1216,760),Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1360,850)]:
		root.size=dim
		await wait_frames(6)
		move(Vector2(3,3))
		if game.phase=="menu":
			main.guide.credits()
			await photo("credits",main.guide)
			await esc()
			verify(not main.guide.visible,"escape")
			main.options.popup_centered()
			await photo("settings",main.options)
			main.options.hide()
			main.guide.open_book(game.game_configuration)
			await photo("guide",main.guide)
			main.guide.hide()
		elif game.phase=="playing":
			main._toggle_build()
			await photo("build",main.guide)
			main.guide.hide()
			main.battle._open_journal()
			await photo("journal",main.battle.get_node("Journal"))
			await esc()
		else:
			verify(root.get_visible_rect().encloses(store.get_global_rect()),"shop bounds "+str(store.get_global_rect()))
			await photo(key)

func _run():
	movie="movie" in OS.get_cmdline_user_args()
	destination=OS.get_executable_path().get_base_dir()+"/../qa/screens" if OS.has_feature("release") else ProjectSettings.globalize_path("res://.godot/screens")
	DirAccess.make_dir_recursive_absolute(destination)
	root.size=Vector2i(1360,850)
	main=load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	game=main.game
	game.swap_time=0
	game.wave_time=0
	if movie:
		pointer=Polygon2D.new()
		pointer.z_index=180
		pointer.polygon=PackedVector2Array([Vector2.ZERO,Vector2(2,26),Vector2(8,19),Vector2(14,30),Vector2(19,27),Vector2(13,17),Vector2(23,17)])
		pointer.color=Color("#fff6c9")
		var line=Line2D.new()
		line.points=pointer.polygon
		line.closed=true
		line.width=2.5
		line.default_color=Color("#421f1a")
		pointer.add_child(line)
		root.add_child(pointer)
	for code in (["zh"] if movie else ["zh","en"]):
		lang=code
		main.options.set_language(int(code=="en"))
		await wait_frames(5)
		if not movie:await matrix()
		main.start_solo("campaign",6201)
		if not movie:await photo("routes")
		for i in 2:
			main._on_route(0,i)
			main.routes.get_node("Stack/Choices/P%d/Stack/Opening/Choices/Relic0"%i).pressed.emit()
		main._confirm_routes()
		await wait_frames(4)
		if not movie:
			await photo("battle")
			await matrix()
		var owner=game.players[0]
		owner.gold=47
		for id in ["triad","twin_stamp","metal_stamp","gold_seed","water_echo","blast_stamp","wood_root","four_signs","chain_echo","element_aid","twin_sun","twin_star"]:
			if id not in owner.inventory and owner.inventory.size()<10:
				owner.inventory.append(id)
				game._record_relic_owner(owner,id,4)
				if "" in owner.relics: owner.relics[owner.relics.find("")]=id
		for id in ["prism","bell"]:game._put_item(owner,id,4)
		game._refresh_pool(0)
		game._open_shop()
		game._publish()
		store=main.market.get_node("Stack/Shops/P0")
		await wait_frames(10)
		var shelf=store.get_node("Stock0")
		var pack=store.get_node("Satchel")
		var a=pack.get_node("Equip0")
		var b=pack.get_node("Equip1")
		var item=pack.get_node("Item2")
		var cash=owner.gold
		var saved=shelf.data.duplicate()
		var cost=saved.price
		if movie:await wait_frames(28)
		else:await matrix("stock")
		await drag(shelf,b,"drag")
		verify(owner.gold==cash-cost and owner.relics[1]==saved.id,"purchase to occupied slot")
		var replay={"index":0,"offer_id":saved.id,"expected_price":saved.price,"stock_token":saved.stock_token,"destination":1}
		if not movie: verify(not game.submit(0,"buy",replay) and owner.gold==cash-cost,"replay")
		await photo("replacement")
		await drag(b,a)
		verify(owner.relics[0]==saved.id,"exchange")
		await drag(a,store.bag.get_child(1))
		verify(owner.relics[0]=="","unequip")
		await click(store.bag.get_child(1))
		await click(a)
		verify(owner.relics[0]!="","equip by click")
		await drag(store.get_node("Stock5"),item)
		verify(not owner.consumables[2].is_empty(),"third item")
		if not movie:await matrix()
		var token=item.data.token
		await drag(item,pack.get_node("Item0"))
		verify(owner.consumables[0].token==token,"move item")
		if not movie:
			var denied=store.get_node("Stock6").data
			verify(not game.submit(0,"buy",{"index":denied.offer_index,"destination":2}) and owner.consumables[0].token==token,"host rejects occupied slot")
		await click(store.get_node("Stock6"))
		await photo("full")
		await click(store.get_node("Stock4"))
		await photo("odds")
		await click(pack.get_node("Seal"))
		verify(owner.pool_upgrades.size()==1,"imprint")
		await photo("imprint")
		cash=owner.gold
		var refund=item.data.refund
		await drag(item,store.get_node("Sell"),"sale")
		verify(owner.gold==cash+refund and owner.consumables[2].is_empty(),"sell item")
		cash=owner.gold
		await drag(store.get_node("Stock1"),item)
		await photo("illegal")
		verify(owner.gold==cash,"invalid")
		await drag(store.get_node("Stock1"),store.get_node("Name"))
		verify(owner.gold==cash,"cancel")
		await click(a)
		refund=a.data.refund
		await click(store.get_node("Sell"))
		verify(owner.gold==cash+refund and owner.relics[0]=="","sell relic")
		var old_serial=owner.trade_serial
		cash=owner.gold
		cost=store.quote
		await click(store.get_node("Bell"))
		await wait_frames(17)
		verify(owner.gold==cash-cost and owner.trade_serial==old_serial+1,"refresh")
		if not movie:verify(not game.submit(0,"refresh",{"serial":old_serial,"expected_price":cost}),"reject repeated refresh")
		await click(store.get_node("Stock0"))
		await click(store.get_node("Side1"))
		verify(main.shop_side==1 and store.selected==null and game.players[1].gold==7,"private wallet")
		await photo("sideB")
		if not movie:
			game.players[1].gold=0
			game._publish()
			verify(not game.submit(1,"buy",{"index":0,"destination":-1}),"host rejects low balance")
			await click(main.market.get_node("Stack/Shops/P1/Stock0"))
			await photo("poor")
			verify(game.players[1].gold==0,"no funds")
		await click(main.market.get_node("Stack/Shops/P1/Side0"))
		await click(store.get_node("Finish"))
		verify(game.stage==2 and game.phase=="route","unified")
		await wait_frames(20)
		main._home()
		if not movie:
			main._new_run()
			await photo("confirm")
			main.get_node("ConfirmOverwrite").hide()
	print("MARKET failures ",failures)
	main.score.silence()
	quit(int(failures>0))
