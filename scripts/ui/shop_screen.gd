extends Control
signal action_requested(action:String,payload:Dictionary)
signal changed_side(side:int)
signal depart
const Art=preload("res://scripts/ui/game_art.gd")
const Words=preload("res://scripts/ui/words.gd")
const Trade=preload("res://scripts/ui/market_trade.gd")
const Slot=preload("res://scenes/ui/MarketSlot.tscn")
@export var spring_time:=.23
@export var float_scale:=1.13
var animate_ui:=true
var catalog:Dictionary
var current:Dictionary
var allowed:=false
var selected
var spots:Array=[]
var pending:=""
var quote:int
var serial:=-1
var flying:Tween
var before:Dictionary
var previous_stage:=-1
var intel:=""
var solo:=false
var latch:=0
@onready var bag=$Satchel/BagScroll/Row

func _ready():
	for i in 2:
		get_node("Side%d"%i).pressed.connect(func():changed_side.emit(i))
	$Intel.pressed.connect(_routes)
	$Finish.pressed.connect(func():
		if pending!="" or not allowed:return
		cancel()
		if solo:depart.emit()
		else:_send("ready",{}))
	for parent in [self,$Satchel]:
		for c in parent.get_children():
			if c.has_signal("picked"):_bind(c)
	visibility_changed.connect(cancel)

func _bind(c):
	spots.append(c)
	c.picked.connect(pick)
	c.pulled.connect(_drag)
	c.dropped.connect(_drop)
	c.inspect.connect(_inspect)

func _routes():
	cancel()
	$Hero.texture=Art.element_art(current.next_routes[0].element,catalog) if current.get("next_routes",[]).size()>0 else null
	$Name.text=$Intel.text
	$Price.text=""
	$Detail.text=intel
	$Detail.scroll_to_line(0)

func update_shop(side:int,info:Dictionary,viewer:int,stage:int,cost:int,book:Dictionary,both:bool,boss:Dictionary):
	var mine:=viewer<0 or viewer==side
	if not mine:
		cancel()
		current={}
		pending=""
		return
	var revision:int=info.get("trade_serial",0)
	var completed=pending if revision!=serial and previous_stage==stage else ""
	if previous_stage!=stage or revision!=serial or info.ready or (current.get("ready",false) and not info.ready):
		pending=""
		cancel()
	solo=both
	previous_stage=stage
	serial=revision
	current=info
	catalog=book
	allowed=not info.ready
	quote=int(info.get("refresh_price",cost))
	for i in 2:
		var tab=get_node("Side%d"%i)
		tab.visible=viewer<0 or i==viewer
		tab.theme_type_variation="Primary" if i==side else ""
	$Gold.text=str(info.gold)
	$Coin.tooltip_text=Art.reward_details(info.get("reward",{}))
	$Pack.text=("A" if side==0 else "B")+"	·	"+Words.t("随身行囊")
	$Finish.text=Words.t("已就绪 · 等待队友" if info.ready else ("双方继续冒险" if solo else "结束购物"))
	$Finish.disabled=not allowed
	$Bell.display({},Art.consumable_art("bell"),Words.t("摇铃换货"),quote)
	$Sell.display({},Art.asset(&"enhancements","gold"),Words.t("拖至此处出售"))
	$Satchel/Seal.display({},Art.asset(&"enhancements","twin"),Art.upgrade_summary(info.pool_upgrades))
	$Satchel/Count.text=Words.t("累计 × %d")%info.pool_upgrades.size()
	$Satchel/Count.mouse_filter=MOUSE_FILTER_IGNORE
	intel=$Coin.tooltip_text+"\n\n"
	for route in info.get("next_routes",[]):
		intel+=Words.t("%s · %s　生命 %d　路线 +%d 金币")%[Art.monster_name(route.element,catalog,route.get("name","")),Art.element_name(route.element,catalog),route.max_hp,route.gold]+"\n"+Art.skill_details(route.skills)+"\n"
	intel+=str(boss.get("name",""))+" "+str(boss.get("description",""))
	if completed=="refresh" and animate_ui:
		for i in 7:
			var old=get_node("Stock%d"%i)
			if not old.visible:continue
			var echo=TextureRect.new()
			echo.texture=old.get_node("Art").texture
			echo.mouse_filter=MOUSE_FILTER_IGNORE
			echo.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
			echo.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			add_child(echo)
			echo.position=old.position
			echo.size=old.get_node("Art").size
			var fade=create_tween()
			fade.tween_property(echo,"position:y",echo.position.y-25,.14)
			fade.parallel().tween_property(echo,"modulate:a",0,.14)
			fade.tween_callback(echo.queue_free)
	var offsets={"relic":0,"upgrade":4,"item":5}
	for i in 7:get_node("Stock%d"%i).hide()
	for i in info.offers.size():
		var offer=info.offers[i].duplicate(true)
		offer.offer_index=i
		var id:int=offsets[offer.kind]
		offsets[offer.kind]+=1
		var cell=get_node("Stock%d"%id)
		_put(cell,offer,offer.price)
		if completed=="refresh" and animate_ui:
			cell.modulate.a=0
			var t=create_tween()
			t.tween_interval(.13+id*.026)
			t.tween_property(cell,"modulate:a",1.0,.17)
	for i in 5:_put($Satchel.get_node("Equip%d"%i),_owned(info.relics[i]))
	for i in 3:
		var item=info.consumables[i] if i<info.consumables.size() else {}
		_put($Satchel.get_node("Item%d"%i),item.merged({"kind":"item"}) if not item.is_empty() else {})
	var stored=info.inventory.filter(func(id):return id not in info.relics)
	while bag.get_child_count()<maxi(5,stored.size()+1):
		var c=Slot.instantiate()
		c.custom_minimum_size=Vector2(77,68)
		c.zone="bag"
		bag.add_child(c)
		_bind(c)
	for i in bag.get_child_count():
		var c=bag.get_child(i)
		_put(c,_owned(stored[i]) if i<stored.size() else {})
		c.visible=i<maxi(5,stored.size()+1)
	$Satchel/BagLabel.text=Words.t("遗物背包")+"   ·   "+str(stored.size())
	for c in spots:c.animated=animate_ui
	if not selected:
		if not completed.is_empty():
			if not before.is_empty():_details(before)
			$Help.text=Words.t("已入账") if completed=="sell" else Words.t("货架已更新" if completed=="refresh" else "已放入行囊")
			if completed=="refresh":_first()
		else:
			$Help.text=Words.t("拖动物品，或选中后点击目标位置")
			_first()

func _first():
	if current.offers.is_empty():_routes()
	else:_select_offer(0)

func _owned(id:String)->Dictionary:
	return {} if id=="" else {"id":id,"kind":"relic"}.merged(current.relic_sales.get(id,{}))

func _art(row):
	match row.get("kind"):
		"item":return Art.consumable_art(row.id)
		"upgrade":return Art.element_art(row.element,catalog)
		"relic":return Art.relic_art(row.id,row,true)
	return null

func _put(cell,row,price:=-1):
	cell.show()
	if row.is_empty():
		cell.display({},null,"")
		return
	var d=_offer_details(row).merged(row,true)
	var tip=d.name+"  "+_cost(d)+"\n"+d.get("description","")
	cell.display(d,_art(d),tip,price)

func _cost(d):
	var grade=Art.rarity_label(d.get("rarity","")) if d.kind=="relic" else ""
	if d.has("refund"):return grade+"   "+Words.t("回收 +%d")%d.refund
	return grade+"   "+Words.t("%d 枚金币")%d.get("price",0)

func _details(d):
	$Hero.texture=_art(d)
	$Name.text=d.name
	$Name.add_theme_font_size_override("font_size",17 if d.name.length()>22 else 22)
	$Price.text=_cost(d)
	$Detail.text=(_upgrade_detail(d).split("\n",true,1)[-1] if d.kind=="upgrade" else d.description)+"\n\n"+synergy(d)
	$Detail.scroll_to_line(0)

func _select_offer(i):
	for c in spots:
		if c.visible and c.zone=="stock" and c.data.get("offer_index")==i:
			_details(c.data)
			return c

func _inspect(c):
	if selected==null and not c.data.is_empty():_details(c.data)

func _select(c):
	if not allowed or pending!="" or c.data.is_empty():return false
	_details(c.data)
	if c.zone=="stock":
		if current.gold<c.data.price:
			reject(Words.t("金币不足。"))
			return false
		if c.data.kind=="item" and current.consumables.find({})<0:
			reject(Words.t("消耗品背包已满。"))
			return false
	selected=c
	$Help.text=Words.t("选择发光位置放下物品 · Esc 取消")
	if c.data.has("refund"):$SellLabel.text=Words.t("回收 +%d")%c.data.refund
	for p in spots:
		p.reaction=2 if c==p else (-1 if Trade.request(c,p).is_empty() else 1)
		p._pose()
	return true

func pick(c):
	if pending!="" or not allowed:return
	if selected:
		if selected==c:cancel()
		else:_place(c)
	elif c==$Bell:
		if current.gold<quote:reject(Words.t("金币不足。"))
		elif Time.get_ticks_msec()>=latch:
			latch=Time.get_ticks_msec()+330
			before={}
			_send("refresh",{"expected_price":quote})
	elif c==$Satchel/Seal:
		_routes()
		$Name.text=Words.t("强化印")
		$Detail.text=Art.upgrade_summary(current.pool_upgrades)
	else:_select(c)

func _drag(c,point):
	if selected!=c:
		if selected:cancel()
		if not _select(c):return
	$Ghost.texture=c.get_node("Art").texture
	$Ghost.show()
	$Ghost.scale=Vector2.ONE*float_scale
	$Ghost.global_position=point-$Ghost.size*float_scale*.5
	c.get_node("Art").modulate.a=.32

func _drop(c,point):
	if selected!=c:return
	for p in spots:
		if p.is_visible_in_tree() and p.get_global_rect().has_point(point):
			if p.zone=="bag" and not $Satchel/BagScroll.get_global_rect().has_point(point):continue
			_place(p)
			return
	var tray=_tray_at(point)
	if tray: _place(tray)
	else: cancel(true)

func _tray_at(point):
	if $SellPlate.get_global_rect().has_point(point):return $Sell
	if $Satchel/SealTray.get_global_rect().has_point(point):return $Satchel/Seal
	if $Satchel/BagTray.get_global_rect().has_point(point):return bag.get_child(0)
	return null

func _gui_input(e):
	if not selected or not (e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT):return
	var tray=_tray_at(e.global_position)
	if tray:
		_place(tray)
		accept_event()

func _place(c):
	var order=Trade.request(selected,c)
	if order.is_empty():
		reject(Words.t("此处无法放置"))
		return
	before=selected.data.duplicate(true)
	cancel()
	_send(order[0],order[1])

func _send(action,payload):
	pending=action
	payload.serial=serial
	action_requested.emit(action,payload)

func reject(reason):
	pending=""
	cancel(true)
	$Help.text=reason

func cancel(back:=false):
	if not is_node_ready():return
	if flying and flying.is_valid():flying.kill()
	if selected and back and $Ghost.visible and animate_ui:
		flying=create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		flying.tween_property($Ghost,"global_position",selected.global_position,spring_time)
		flying.parallel().tween_property($Ghost,"scale",Vector2.ONE*.6,spring_time)
		flying.tween_callback($Ghost.hide)
	else:$Ghost.hide()
	selected=null
	for c in spots:c.reset()
	$SellLabel.text=Words.t("收购托盘")
	$Help.text=Words.t("拖动物品，或选中后点击目标位置")

func _input(e):
	if not is_visible_in_tree():return
	if selected and (e.is_action_pressed("ui_cancel") or (e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_RIGHT)):
		cancel(true)
		get_viewport().set_input_as_handled()

func _offer_details(offer: Dictionary) -> Dictionary:
	if offer.get("kind") == "item":
		return Art.item_details(offer, catalog)
	if offer.get("kind") == "upgrade":
		return offer
	return Art.relic_info(offer.get("id", ""), catalog).merged(offer, true) if not offer.get("id", "").is_empty() else {}


func _upgrade_detail(offer: Dictionary) -> String:
	var preview: Dictionary = offer.get("preview", {})
	var element := Art.element_name(offer.element, catalog)
	var property := Art.special_name(offer.property, catalog)
	var heading := Words.t("%s · %d 金币 · 本局永久强化") % [offer.name, offer.price]
	if preview.is_empty():
		return heading + "\n" + offer.description
	return Words.t("%s\n%s·%s 权重 %s → %s（+%s）\n%s方块中的%s %s → %s\n全部补位中的%s·%s %s → %s") % [
		heading, element, property, _weight(preview.old_weight), _weight(preview.new_weight), _weight(offer.amount),
		element, property, _percent(preview.old_conditional), _percent(preview.new_conditional),
		element, property, _percent(preview.old_overall), _percent(preview.new_overall),
	]


func _weight(value: float) -> String:
	return String.num(value, 4)


func _percent(value: float) -> String:
	return String.num(value * 100.0, 4) + "%"


func synergy(offer: Dictionary) -> String:
	for id in current.get("relics",[]):
		var definition := Art.relic_info(id,catalog)
		for link in definition.get("links",[]):
			var item: bool = offer.get("kind")=="item" and link.get("item") in ["*",offer.get("id")]
			var stamp: bool = offer.get("kind")=="upgrade" and link.get("property")==offer.get("property") and link.get("element",-1) in [-1,offer.get("element")]
			if item or stamp:
				return Words.t("触发条件")+" · "+definition.name+"  ↔  "+offer.name+"\n"+definition.description
	return ""

