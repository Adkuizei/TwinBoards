extends "res://tests/balance/simulation.gd"

var mixed:=false
var wallet := 0
var item_in_progress := false

func _begin_stage() -> void:
	super._begin_stage()
	wallet = _game.players[0].gold + _game.players[1].gold
	_stage.merge({"tile_gold":0,"item_gold":0,"first":[0,0],"bought":0,"paid":0,"refreshes":0,"refresh_cost":0,"refund":0,"empty":0,"afford":0,"shop":false})
	
func _observe_turn(t:Dictionary) -> void:
	super._observe_turn(t)
	if _stage.steps_used == 1 and not item_in_progress:
		_stage.first = t.damage.duplicate()
	for w in t.waves:
		for e in w.effects:
			if e.kind=="gold" and e.get("special","")=="gold":
				_stage.tile_gold+=int(e.amount)
	if item_in_progress:
		_stage.item_gold+=t.gold[0]+t.gold[1]

func _use_campaign_item(options:Dictionary) -> bool:
	item_in_progress=true
	var used:=super._use_campaign_item(options)
	item_in_progress=false
	return used

func _record_stage() -> void:
	super._record_stage()
	for key in ["base","route","steps","interest"]:
		_stage[key]=0
		if _stage.won:
			for p in _game.players:
				_stage[key]+=p.reward[key]
	_ledger()

func _ledger():
	_stage.end=_game.players[0].gold+_game.players[1].gold
	_stage.income=_stage.end-wallet+_stage.paid+_stage.refresh_cost-_stage.refund
	_stage.relic_gold=_stage.income-_stage.base-_stage.steps-_stage.interest-_stage.route-_stage.tile_gold
	_stage.trade=_stage.end-_stage.left_gold[0]-_stage.left_gold[1]

func _shop(options:Dictionary) -> void:
	_stage.shop=true
	mixed=options.get("mix",false)
	var old:int=_result.gold.refreshes[0]+_result.gold.refreshes[1]
	for p in _game.players:
		var cost:=0
		for offer in p.offers:
			cost+=int(offer.price)
		_stage.afford+=int(p.gold>=cost)
	super._shop(options)
	for x in _result.purchases:
		if x.stage==_stage.stage:
			_stage.bought+=1
			_stage.paid+=int(x.price)
	_stage.refreshes=_result.gold.refreshes[0]+_result.gold.refreshes[1]-old
	_ledger()

func _shop_side(side:int, mode:String, profile:Dictionary, refresh_limit:int, grow:bool) -> void:
	if mixed:
		# Equal refresh budget (none). Reserve the first pick for a matching imprint or relic.
		if not _buy_for(side,profile,"upgrade",true,true):
			if not _buy_for(side,profile,"relic",true):
				_buy_for(side,profile,"upgrade")
		if "" in _game.players[side].relics:
			_buy_for(side,profile,"relic")
		return
	if profile.get("clear",false):
		for k in ["upgrade","relic","item"]:
			for i in 7:
				if not _buy_for(side,profile,k):break
		return
	if mode=="regular" and profile.get("save",false):
		if _game.players[side].gold>10:
			_buy_for(side,profile,"upgrade")
		return
	super._shop_side(side,mode,profile,refresh_limit,grow)
