extends RefCounted

const Data = preload("res://scripts/core/game_data.gd")
const Board = preload("res://scripts/core/board_model.gd")
const POOL_KEYS := ["element_weights", "element_values", "special_weights", "normal_weight"]


static func pool_config(config: Dictionary, overrides: Dictionary) -> Dictionary:
	var result := config.duplicate()
	result.merge(overrides, true)
	if overrides.has("special_weights"):
		var rows: Dictionary = config.special_weights.duplicate()
		var edited: Dictionary = overrides.special_weights
		for element in Board.ELEMENT_COUNT:
			var string_index := str(element)
			if edited.has(element) or edited.has(string_index):
				rows.erase(string_index)
				rows[element] = edited.get(element, edited.get(string_index))
		result.special_weights = rows
	return result


static func validation_errors(spec: Dictionary, config: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	if not spec.get("seed") is int:
		errors.append("种子必须是整数。")
	if not _positive_integer(spec.get("steps")):
		errors.append("共享基础步数必须是正整数。")
	var sides: Variant = spec.get("sides")
	if not sides is Array or sides.size() != 2:
		errors.append("实验需要配置双方。")
		return errors
	for index in 2:
		var label := "玩家 A" if index == 0 else "玩家 B"
		var side: Variant = sides[index]
		if not side is Dictionary:
			errors.append("%s缺少实验数据。" % label)
			continue
		if not _positive_integer(side.get("hp")):
			errors.append("%s敌人生命必须是正整数。" % label)
		var enemy: Variant = side.get("enemy")
		if not enemy is int or enemy not in range(config.monsters.size()):
			errors.append("%s敌人属性无效。" % label)
		if side.has("gold") and (not side.gold is int or side.gold < 0):
			errors.append("%s的起始金币必须是非负整数。" % label)
		var boss: Variant = side.get("boss", "")
		if not boss is String or (not boss.is_empty() and not config.boss_catalog.has(boss)):
			errors.append("%s的 Boss 无效。" % label)
		_check_ids(side.get("relics", []), config.relic_catalog, int(config.relic_slots), label + "的遗物", errors, true)
		_check_ids(side.get("imprints", []), config.imprint_catalog, -1, label + "的强化印", errors)
		_check_ids(side.get("items", []), config.item_catalog, int(config.consumable_slots), label + "的消耗品", errors)
		_check_ids(side.get("skills", []), config.skill_catalog, -1, label + "的敌人技能", errors, true)
		_check_pool(side.get("pool", {}), label, Data.specials(config), errors)
	return errors


static func _check_ids(ids: Variant, catalog: Dictionary, maximum: int, label: String, errors: PackedStringArray,
		unique: bool = false) -> void:
	if not ids is Array:
		errors.append("%s需要使用 ID 数组。" % label)
		return
	if maximum >= 0 and ids.size() > maximum:
		errors.append("%s最多 %d 项。" % [label, maximum])
	var seen := {}
	for id: Variant in ids:
		if not id is String or not catalog.has(id):
			errors.append("%s包含未知 ID %s。" % [label, str(id)])
		elif unique and seen.has(id):
			errors.append("%s包含重复 ID %s。" % [label, id])
		else:
			seen[id] = true


static func _check_pool(pool: Variant, label: String, specials: Dictionary, errors: PackedStringArray) -> void:
	if not pool is Dictionary:
		errors.append("%s的生成池需要使用字典。" % label)
		return
	for key: Variant in pool:
		if key not in POOL_KEYS:
			errors.append("%s的生成池包含未知字段 %s。" % [label, str(key)])
	if pool.has("normal_weight") and not _weight(pool.normal_weight):
		errors.append("%s的普通方块权重无效。" % label)
	for key in ["element_weights", "element_values"]:
		if not pool.has(key):
			continue
		var values: Variant = pool[key]
		if not values is Array or values.size() != Board.ELEMENT_COUNT:
			errors.append("%s的 %s 需要五项。" % [label, key])
			continue
		for value: Variant in values:
			if not _weight(value) or (key == "element_values" and not value is int):
				errors.append("%s的 %s 存在无效数值。" % [label, key])
				break
	var weights: Variant = pool.get("special_weights", {})
	if not weights is Dictionary:
		errors.append("%s的强化权重需要按元素填写。" % label)
		return
	for key: Variant in weights:
		var element := str(key)
		if not element.is_valid_int() or int(element) not in range(Board.ELEMENT_COUNT) or not weights[key] is Dictionary:
			errors.append("%s的强化权重元素或格式无效。" % label)
			continue
		for property: Variant in weights[key]:
			if (property != "" and not specials.has(property)) or not _weight(weights[key][property]):
				errors.append("%s的强化权重包含无效项目 %s。" % [label, str(property)])


static func _positive_integer(value: Variant) -> bool:
	return value is int and value > 0


static func _weight(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0
