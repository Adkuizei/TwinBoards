extends RefCounted
# UI maps a source/target pair to one session request. Only GameSession mutates ownership.
static func request(src,dst) -> Array:
	if not src or not dst or src==dst or src.data.is_empty(): return []
	var row:Dictionary=src.data
	var zone:String=dst.zone
	var pos:int=dst.index
	if src.zone=="stock":
		var where:=-2
		match row.kind:
			"relic":
				if zone not in ["equip","bag"]:return []
				where=pos if zone=="equip" else -1
			"item":
				if zone!="item" or not dst.data.is_empty():return []
				where=pos
			"upgrade":
				if zone!="seal":return []
		return ["buy",{"index":row.offer_index,"offer_id":row.id,"stock_token":row.stock_token,"expected_price":row.price,"destination":where}]
	if zone=="sell" and row.has("token"):
		return ["sell",{"kind":row.kind,"slot":src.index,"id":row.id,"token":row.token}]
	if src.zone=="item" and zone=="item":
		return ["move_item",{"slot":src.index,"token":row.token,"to":pos,"target":dst.data.get("token",0)}]
	if src.zone in ["equip","bag"] and zone=="equip":
		return ["equip",{"slot":pos,"id":row.id,"exchange":true}]
	if src.zone=="equip" and zone=="bag":
		return ["unequip",{"slot":src.index}]
	return []
