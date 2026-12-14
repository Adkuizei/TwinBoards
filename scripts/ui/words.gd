extends RefCounted

# Chinese is the source locale. Translate only presentation data, never network IDs.
const English = preload("res://data/i18n/en.json")
static var language := "zh_CN"
static var native: Translation
static var patterns: Array = []
static var memo := {}

static func use(code: String) -> void:
	if native == null:
		native = Translation.new()
		native.locale = "en"
		for key: String in English.data:
			native.add_message(key, English.data[key])
			if "%" in key:
				var regex := RegEx.new()
				var format := RegEx.create_from_string("%[+.0-9]*[sdf]")
				var literal := format.sub(key, "\\E(.+?)\\Q", true)
				if regex.compile("^\\Q" + literal + "\\E$") == OK:
					patterns.append([regex, format.sub(English.data[key], "%s", true)])
	if language == "en":
		TranslationServer.remove_translation(native)
	language = "en" if code == "en" else "zh_CN"
	if language == "en":
		TranslationServer.add_translation(native)
	TranslationServer.set_locale(language)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title(t("双生棋盘"))

static func t(source: String) -> String:
	if language != "en":
		return source
	return English.data.get(source, source)

# Session messages and boss descriptions arrive already formatted in host language.
static func formatted(source: String) -> String:
	if language != "en" or source.is_empty():
		return source
	if English.data.has(source):
		return English.data[source]
	if source.begins_with("本步伤害") and source.count(" · ")>2:
		var chunks := source.split(" · ")
		var combined := formatted(" · ".join(chunks.slice(0,3)))
		for extra in chunks.slice(3):
			combined += t(" · "+extra)
		return combined
	if memo.has(source):
		return memo[source]
	if memo.size() > 512:
		memo.clear()
	for pair in patterns:
		var found: RegExMatch = pair[0].search(source)
		if found:
			var args := []
			for i in range(1, found.get_group_count()+1):
				args.append(t(found.get_string(i)))
			memo[source] = pair[1] % args
			return memo[source]
	return source

static func localize(value: Variant) -> void:
	if language != "en":
		return
	if value is Array:
		for row in value:
			localize(row)
	elif value is Dictionary:
		for key in value:
			var entry = value[key]
			if entry is String and key in ["name","description","monster_name","symbol","recent"]:
				value[key] = formatted(entry)
			elif key == "tags" and entry is Array:
				for i in entry.size():
					entry[i] = t(entry[i])
			elif key not in ["board","wave","before","boards","after_drop","lab_metrics","pool","build"]:
				localize(entry)
