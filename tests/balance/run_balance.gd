extends SceneTree

const Simulation = preload("res://tests/balance/simulation.gd")
const Campaign = preload("res://scripts/core/campaign_data.gd")

# Each suite shares seed ranges across cases for paired comparisons.
const TUNING := {
	"phase2": {"targets": [100, 180, 300], "steps": 10},
	"gentle": {"targets": [150, 300, 500], "steps": 8},
	"middle": {"targets": [180, 360, 650], "steps": 8},
	"firm": {"targets": [220, 470, 850], "steps": 8},
	"stress": {"targets": [220, 850, 1350], "steps": 8},
	"recommended": {
		"targets": [220, 470, 850], "steps": 8, "starting_gold": 7, "clear_gold": 5,
		"opening_relic_selection": true, "pool_upgrade_weights": {"water_bomb": 20.0},
	},
}
const PHASE_TWO := {
	"targets": [100, 180, 300], "steps": 10, "starting_gold": 8,
	"clear_gold": 6, "route_rewards": [2, 3, 4], "refresh_cost": 2,
	"pool_upgrade_prices": {}, "pool_upgrade_weights": {"water_bomb": 30.0}, "relic_prices": {},
	"opening_relic_selection": false,
}
const TIGHT_BUDGET := {"starting_gold": 7, "clear_gold": 5}
const BUILDS := {
	"twin": {"relics": ["twin_stamp"], "upgrades": ["fire_twin"]},
	"bomb": {"relics": ["blast_stamp"], "upgrades": ["water_bomb"]},
	"growth": {"relics": ["wood_root"], "upgrades": ["wood_growth"]},
	"echo": {"relics": ["chain_echo"], "upgrades": []},
	"economy": {"relics": ["gold_seed"], "upgrades": ["metal_gold"]},
}

const EXPEDITION_BUILDS := {
	"legacy-mix": [
		{"relics": ["twin_stamp", "element_aid"], "upgrades": ["fire_twin"]},
		{"relics": ["blast_stamp", "chain_echo"], "upgrades": ["water_bomb"]},
	],
	"relay-growth": [
		{"relics": ["twin_stamp", "paired_oars", "transplanted_palm"], "upgrades": ["fire_twin"]},
		{"relics": ["wood_root", "kiln_for_two", "pegboard_of_two"], "upgrades": ["wood_growth"]},
	],
	"mirror-echo": [
		{"relics": ["blue_glass_eye", "mirror_shard_chime", "indigo_reservoir"]},
		{"relics": ["chain_echo", "brass_tuning_fork", "windtower_handshake"]},
	],
	"blast-obstacle": [
		{"relics": ["blast_stamp", "ash_bellows", "lead_apron"], "upgrades": ["water_bomb"]},
		{"relics": ["shared_miner_lamp", "chip_pouch", "skybreak_screen"]},
	],
	"gold-items": [
		{"relics": ["gold_seed", "gilded_resonator", "gilt_coinscale"], "upgrades": ["metal_gold"]},
		{"relics": ["pocket_ledger", "tideforged_lodestone", "frozen_quay_manifest"], "fixed_items": ["hammer", "prism", "compass"]},
	],
	"element-specialists": [
		{"relics": ["metal_stamp", "ferric_balance", "distillation_wheel"]},
		{"relics": ["salt_furnace_scales", "riverbed_marker", "rain_gauge"], "upgrades": ["water_bomb"]},
	],
	"multiplier-coop": [
		{"relics": ["harmony_weights", "mountain_rain_rope", "campfire_ladle"]},
		{"relics": ["twin_sun", "four_signs", "thunder_net"]},
	],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var suite: String = args[0] if args.size() > 0 else "pilot"
	var first_seed: int = int(args[1]) if args.size() > 1 else 1
	var count: int = int(args[2]) if args.size() > 2 else 24
	var profile: String = args[3] if args.size() > 3 else "middle"
	var prefix: String = args[4] if args.size() > 4 else ""
	var path: String = args[5] if args.size() > 5 else "res://.godot/balance/%s-%s-%d-%s.json" % [suite, profile, first_seed, prefix]
	var configuration_path: String = args[6] if args.size() > 6 else "res://data/game_configuration.tres"
	if not TUNING.has(profile) or count < 1 or first_seed < 1:
		push_error("Usage: -- SUITE FIRST_SEED COUNT PROFILE [CASE_PREFIX] [OUTPUT.json] [GAME_CONFIGURATION.tres]")
		quit(2)
		return
	var scenarios := _scenarios(suite, profile)
	var output := {"suite": suite, "profile": profile, "first_seed": first_seed, "count": count,
		"configuration": configuration_path, "cases": {}}
	var simulator := Simulation.new()
	var errors := 0
	for name: String in scenarios:
		if not name.begins_with(prefix):
			continue
		var options: Dictionary = scenarios[name]
		options.game_configuration = configuration_path
		var samples: Array[Dictionary] = []
		var wins := 0
		var first_wins := 0
		for seed_value in range(first_seed, first_seed + count):
			var sample: Dictionary = simulator.run(self, seed_value, options)
			samples.append(sample)
			wins += int(sample.get("won", false))
			first_wins += int(int(sample.get("completed", 0)) >= 1)
			if not str(sample.get("broken", "")).is_empty():
				errors += 1
				push_error("%s seed %d: %s" % [name, seed_value, sample.broken])
		output.cases[name] = {"options": options, "runs": samples}
		print("%s: both cleared all stages %d/%d, cleared stage 1 %d/%d" % [name, wins, count, first_wins, count])
	if output.cases.is_empty():
		push_error("Unknown suite or no case matching the prefix.")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write " + path)
		quit(2)
		return
	file.store_line(JSON.stringify(output))
	file.close()
	print("Wrote %s" % path)
	quit(int(errors > 0))


func _scenarios(suite: String, profile: String) -> Dictionary:
	var cases := {}
	var config := _configuration(profile)
	match suite:
		"pilot":
			for profile_name: String in ["phase2", "gentle", "middle", "firm"]:
				for strategy: String in ["random", "basic", "private"]:
					cases[profile_name + "-" + strategy] = _options(strategy, "regular", _configuration(profile_name))
		"growth":
			for strategy: String in ["random", "basic", "private"]:
				for treatment: String in ["regular", "starter", "starter-reward", "tight", "no-shop"]:
					var setup := config.duplicate(true)
					if treatment in ["starter", "starter-reward", "tight"]:
						setup.opening_relic_selection = true
					if treatment == "tight":
						setup.merge(TIGHT_BUDGET, true)
					var scenario := _options(strategy, "none" if treatment == "no-shop" else "regular", setup)
					if treatment in ["starter", "tight"]:
						scenario.route_policy = "compatible"
					cases[strategy + "-" + treatment] = scenario
			var high_prices := config.duplicate(true)
			high_prices.opening_relic_selection = true
			high_prices.relic_prices = {"triad": 5, "chain_echo": 6, "wood_root": 5, "gold_seed": 5}
			high_prices.pool_upgrade_prices = {"water_bomb": 6, "fire_twin": 6, "wood_growth": 5, "metal_gold": 5}
			cases["basic-higher-prices"] = _options("basic", "regular", high_prices)
			cases["basic-higher-prices"].route_policy = "compatible"
		"builds":
			cases["control"] = _options("basic", "none", config)
			for build: String in BUILDS:
				var full: Dictionary = BUILDS[build]
				var imprint_only := {"relics": [], "upgrades": full.upgrades}
				cases["solo-" + build] = _options("basic", "fixed", config, [full, {}])
				cases["double-" + build] = _options("basic", "fixed", config, [full, full])
				cases["no-relic-" + build] = _options("basic", "fixed", config, [imprint_only, imprint_only])
			var keys := BUILDS.keys()
			for i in keys.size():
				for j in range(i + 1, keys.size()):
					var first: String = keys[i]
					var second: String = keys[j]
					cases["pair-%s-%s" % [first, second]] = _options("basic", "fixed", config, [BUILDS[first], BUILDS[second]])
		"shop":
			for build: String in BUILDS:
				cases["hunt-" + build] = _options("basic", "hunt", config, [BUILDS[build], BUILDS[build]])
		"final":
			for strategy: String in ["random", "basic", "private"]:
				var scenario := _options(strategy, "regular", config)
				scenario.route_policy = "compatible"
				cases[strategy] = scenario
		"followup":
			var lighter_bomb := config.duplicate(true)
			lighter_bomb.pool_upgrade_weights = {"water_bomb": 20.0}
			cases["bomb-30"] = _options("basic", "fixed", config, [BUILDS.bomb, BUILDS.bomb])
			cases["bomb-20"] = _options("basic", "fixed", lighter_bomb, [BUILDS.bomb, BUILDS.bomb])
			cases["hunt-bomb-20"] = _options("basic", "hunt", lighter_bomb, [BUILDS.bomb, BUILDS.bomb])
			var gold_only := {"relics": [], "upgrades": ["metal_gold"]}
			var economy_cases := {"control": [{}, {}], "imprint": [gold_only, gold_only], "seed": [BUILDS.economy, BUILDS.economy]}
			for treatment: String in economy_cases:
				var economy := _options("basic", "fixed", config, economy_cases[treatment])
				economy.spend_after_fixed = true
				cases["spend-" + treatment] = economy
		"campaign", "campaign-legacy", "campaign-v1":
			for strategy: String in ["random", "basic", "private"]:
				cases["regular-" + strategy] = _campaign_options(strategy, "regular")
			cases["without-items"] = _campaign_options("basic", "regular")
			cases["without-items"].use_items = false
			cases["without-hazards"] = _campaign_options("basic", "regular")
			var quiet := {}
			for n in range(1, Campaign.ENCOUNTERS.size() + 1):
				quiet[n] = {"skills": []}
			cases["without-hazards"].config.campaign_stages = quiet
			cases["without-hazards"].config.campaign_bosses = [""]
			cases["fixed-control"] = _campaign_options("basic", "none")
			for build: String in BUILDS:
				cases["fixed-" + build] = _campaign_options("basic", "fixed")
				cases["fixed-" + build].builds = [BUILDS[build], BUILDS[build]]
			if suite != "campaign":
				for scenario: Dictionary in cases.values():
					scenario.config.enable_expanded_relics = false
					scenario.config.legacy_relic_stock = true
			if suite == "campaign-v1":
				var first_draft := [140, 175, 210, 245, 195, 235, 270, 315, 250, 290, 340, 380,
					300, 340, 400, 445, 355, 400, 460, 505, 410, 455, 505, 575]
				for scenario: Dictionary in cases.values():
					var stages: Dictionary = scenario.config.get("campaign_stages", {})
					for index in first_draft.size():
						var row: Dictionary = stages.get(index + 1, {})
						row.hp = first_draft[index]
						stages[index + 1] = row
					scenario.config.campaign_stages = stages
					scenario.config.gold_tile_reward = 3
		"phase6":
			cases = _phase_six_scenarios()
	return cases


func _phase_six_scenarios() -> Dictionary:
	var cases := {}
	for pool_size: int in [14, 64]:
		for strategy: String in ["basic", "private", "random"]:
			var regular := _phase_six_options(strategy, "regular", pool_size)
			cases["pool%d-regular-%s" % [pool_size, strategy]] = regular
		var hunt := _phase_six_options("basic", "hunt", pool_size)
		hunt.builds = EXPEDITION_BUILDS["legacy-mix"]
		cases["pool%d-hunt-legacy-mix" % pool_size] = hunt
		var pursuit := hunt.duplicate(true)
		pursuit.hunt_growth = true
		cases["pool%d-pursuit-legacy-mix" % pool_size] = pursuit
	for group: String in EXPEDITION_BUILDS:
		var builds: Array = EXPEDITION_BUILDS[group]
		var fixed := _phase_six_options("basic", "fixed", 64)
		fixed.fixed_from_start = true
		fixed.fixed_after_stage = 0
		fixed.config.opening_relic_selection = false
		fixed.builds = builds
		cases["fixed-" + group] = fixed
		if group != "legacy-mix":
			var hunt := _phase_six_options("basic", "hunt", 64)
			hunt.builds = builds
			cases["hunt-" + group] = hunt
			if group in ["relay-growth", "gold-items"]:
				var pursuit := hunt.duplicate(true)
				pursuit.hunt_growth = true
				cases["pursuit-" + group] = pursuit
	return cases


func _phase_six_options(strategy: String, shopping: String, pool_size: int) -> Dictionary:
	var options := _campaign_options(strategy, shopping)
	options.config.enable_expanded_relics = pool_size == 64
	# Compare pool sizes with the same rarity draw procedure on both sides.
	options.replace_relics = false
	return options


func _configuration(profile: String) -> Dictionary:
	var config := PHASE_TWO.duplicate(true)
	config.merge(TUNING[profile], true)
	return config


func _options(strategy: String, shopping: String, config: Dictionary, builds: Array = []) -> Dictionary:
	return {"strategy": strategy, "shopping": shopping, "config": config, "builds": builds}


func _campaign_options(strategy: String, shopping: String) -> Dictionary:
	return {"strategy": strategy, "shopping": shopping, "config": {}, "builds": [],
		"run_mode": "campaign", "route_policy": "compatible"}

