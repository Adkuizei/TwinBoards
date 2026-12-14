extends SceneTree
const Sim = preload("res://tests/balance/rc2_sim.gd")
const FIRST = 6401
func _initialize():
	call_deferred("_run")
func _run():
	var a:=OS.get_cmdline_user_args()
	var build:=a[0]
	var policy:=a[1]
	var runs:=int(a[2])
	var limit:=int(a[3])
	var config=load("res://data/phase6/game_configuration.tres" if build=="rc1" else "res://data/rc2/"+build+".tres")
	var f=FileAccess.open(a[4],FileAccess.WRITE)
	var opts={"game_configuration":config,"strategy":policy if policy in ["immediate","private","random"] else "basic","run_mode":"campaign"}
	if policy.begins_with("starter_"): opts.opening_relic=policy.trim_prefix("starter_")
	var pair:=[{"relics":["twin_stamp"],"upgrades":["fire_twin"]},{"relics":["blast_stamp"],"upgrades":["water_bomb"]}]
	if policy in ["gold_mix","power_mix"]:
		var target={"relics":["gold_seed"],"upgrades":["metal_gold"]} if policy=="gold_mix" else {"relics":["twin_stamp"],"upgrades":["fire_twin"]}
		opts.merge({"builds":[target,target],"replace_relics":false,"mix":true})
	if policy=="clear":
		opts.merge({"builds":[{"clear":true},{"clear":true}],"replace_relics":false})
	if policy=="directed":
		opts.merge({"shopping":"hunt","builds":pair,"hunt_growth":true})
	elif policy=="economy":
		var econ={"relics":["gold_seed"],"upgrades":["metal_gold"]}
		opts.merge({"shopping":"hunt","builds":[econ,econ],"hunt_growth":true})
	elif policy=="burst":
		opts.merge({"shopping":"fixed","fixed_from_start":true,"builds":[{"relics":["twin_stamp","paired_oars","element_aid"],"upgrades":["fire_twin","fire_twin"]},{"relics":["blast_stamp","chain_echo","ash_bellows"],"upgrades":["water_bomb","water_bomb"]}]})
	elif policy=="saving":
		opts.merge({"builds":[{"save":true},{"save":true}],"use_items":false,"replace_relics":false})
	for seed_id in range(FIRST,FIRST+runs):
		var sim=Sim.new()
		sim.max_stage=limit
		sim.first_move_only=limit==1
		var r:Dictionary=sim.run(self,seed_id,opts)
		if not r.broken.is_empty():
			push_error(r.broken)
			quit(1)
			return
		var rows:=[]
		for s in r.stages:
			for key in ["damage_by_element","pool_rates","growth_realized","growth_applied","echo_base","cross","skills","route_indices","monsters"]:
				s.erase(key)
			rows.append(s)
		f.store_line(JSON.stringify({"seed":seed_id,"opening":r.opening,"formation":r.formation,"start":r.gold.start,"end":r.gold.left,"cap":r.capped_turns,"won":r.won,"stages":rows}))
		f.flush()
	print(build," ",policy," ",runs)
	f.close()
	quit()
