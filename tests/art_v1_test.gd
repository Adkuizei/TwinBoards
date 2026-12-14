extends SceneTree

const SOURCE := "res://art_source/twinboard-art-v1/"
const LIBRARY := "res://assets/art_v1/art_library.tres"
const Art = preload(LIBRARY)
const Configuration = preload("res://data/game_configuration.tres")
const COUNTS := {
	"elements": 5, "enhancements": 8, "obstacles": 6, "enemies": 5, "bosses": 6,
	"backgrounds": 6, "relics": 64, "consumables": 8, "ui": 10, "attacks": 6,
	"enhancement_fx": 8, "obstacle_fx": 6,
}

var assertions := 0
var failures := 0


func _initialize() -> void:
	for category: String in COUNTS:
		var textures: Dictionary = Art.get(category)
		_check(textures.size() == COUNTS[category], category + " coverage")
		for key: Variant in textures:
			var texture: Texture2D = Art.find_texture(StringName(category), key)
			_check(texture != null and texture.get_width() > 0 and texture.get_height() > 0,
				category + "/" + str(key) + " loads in Godot")
	for id: String in Configuration.to_runtime("campaign").relic_catalog:
		_check(Art.relics.has(id), "actual relic ID " + id)
	var config: Dictionary = Configuration.to_runtime("campaign")
	_check(Art.missing_mappings(config).is_empty(), "Inspector finds all required art mappings")
	var sample = Art.duplicate()
	var empty_relics: Dictionary[String, Texture2D] = {}
	sample.relics = empty_relics
	_check(sample.missing_mappings(config).size() == config.relic_catalog.size(), "Inspector lists actual missing relic IDs")
	for path: String in ResourceLoader.get_dependencies(LIBRARY):
		_check(not path.contains("battle_concept") and not path.contains("art_source"),
			"dependency comes from runtime directory")
	_check(Art.consumables.seed == Art.enhancements.growth, "element seed reuses the growth icon")
	_check(Art.consumables.twin_dice == Art.consumables.chaos_dice, "both dice share the supplied die icon")
	for id: String in Art.elements:
		var pixels := Art.elements[id].get_image()
		var visible := pixels.get_used_rect()
		_check(visible.position.x >= 4 and visible.position.y >= 4
			and visible.end.x <= pixels.get_width() - 4 and visible.end.y <= pixels.get_height() - 4,
			id + " has a transparent guard band")
	_verify_obstacles()
	_verify_blast()
	print("ART_V1_RESOURCE_%s %d checks (%d failures)" % ["PASS" if failures == 0 else "FAIL", assertions, failures])
	quit(int(failures > 0))


func _verify_obstacles() -> void:
	var sheet := Image.load_from_file(SOURCE + "art/obstacle_overlays.png")
	var ids := ["freeze", "rock", "vine", "curse", "seal", "fog"]
	for index in ids.size():
		var id: String = ids[index]
		var coords := Vector2i(index % 3, int(index / 3.0)) * 512
		var original := sheet.get_region(Rect2i(coords, Vector2i(512, 512)))
		var actual := Art.obstacles[id].get_image()
		_check(actual.get_size() == original.get_size(), id + " preserves its full canvas")
		var source_bytes := _rgba_bytes(original)
		var actual_bytes := _rgba_bytes(actual)
		var unchanged := source_bytes.size() == actual_bytes.size()
		var fractional := false
		if unchanged:
			for index_alpha in range(3, source_bytes.size(), 4):
				fractional = fractional or (source_bytes[index_alpha] > 0 and source_bytes[index_alpha] < 255)
				if source_bytes[index_alpha] != actual_bytes[index_alpha]:
					unchanged = false
					break
		_check(unchanged, id + " preserves every source alpha byte")
		if id in ["freeze", "curse", "seal"]:
			_check(fractional, id + " contains partial alpha")


func _verify_blast() -> void:
	var frames: SpriteFrames = Art.blast_frames
	_check(frames.get_frame_count(&"blast") == 8, "eight blast frames")
	_check(is_equal_approx(frames.get_animation_speed(&"blast"), 24.0), "blast runs at 24 FPS")
	_check(not frames.get_animation_loop(&"blast"), "blast is non-looping")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SOURCE + "ASSET_MANIFEST.json"))
	var record: Dictionary = manifest.sheets.filter(func(sheet: Dictionary): return sheet.category == "animation")[0]
	var source := Image.load_from_file(SOURCE + record.file)
	for index in min(8, frames.get_frame_count(&"blast")):
		var entry: Dictionary = record.entries[index]
		var pixels := frames.get_frame_texture(&"blast", index).get_image()
		_check(pixels.get_size() == Vector2i(444, 444), "uniform frame %d" % index)
		var r: Array = entry.region_px
		var crop := source.get_region(Rect2i(r[0], r[1], r[2], r[3]))
		var expectation := _alpha_center(crop) + Vector2(Vector2i(444, 444) - crop.get_size()) * 0.5
		var delta := _alpha_center(pixels).distance_to(expectation)
		_check(delta < 0.16, "blast frame %d center error %.3f px" % [index, delta])


func _alpha_center(image: Image) -> Vector2:
	var bytes := _rgba_bytes(image)
	var center := Vector2.ZERO
	var total := 0.0
	for y in image.get_height():
		for x in image.get_width():
			var alpha := float(bytes[(y * image.get_width() + x) * 4 + 3])
			center += Vector2(x, y) * alpha
			total += alpha
	return center / maxf(1.0, total)


func _rgba_bytes(image: Image) -> PackedByteArray:
	image.convert(Image.FORMAT_RGBA8)
	return image.get_data()


func _check(ok: bool, message: String) -> void:
	assertions += 1
	if not ok:
		failures += 1
		push_error(message)
