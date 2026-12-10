extends GutTest
## Issue #3: export presets for the Steam Deck (Linux x86_64) and the Mac (universal).

const PRESETS_PATH := "res://export_presets.cfg"
const DECK := "Steam Deck (Linux x86_64)"
const MAC := "macOS (universal)"
const EXCLUDED: Array[String] = ["poc/", "tests/", "tools/", "plans/", "docs/", "addons/gut/"]

var _cfg: ConfigFile


func before_each() -> void:
	_cfg = ConfigFile.new()
	assert_eq(_cfg.load(PRESETS_PATH), OK, "export_presets.cfg loads")


## The section name ("preset.N") of the preset with this name, or "" if there is none.
func _section(preset_name: String) -> String:
	for s: String in _cfg.get_sections():
		if s.begins_with("preset.") and not s.ends_with(".options"):
			if _cfg.get_value(s, "name", "") == preset_name:
				return s
	return ""


func _option(preset_name: String, key: String) -> Variant:
	return _cfg.get_value(_section(preset_name) + ".options", key, null)


func test_both_presets_exist() -> void:
	assert_ne(_section(DECK), "", "Deck preset exists")
	assert_ne(_section(MAC), "", "Mac preset exists")
	assert_eq(_cfg.get_value(_section(DECK), "platform"), "Linux")
	assert_eq(_cfg.get_value(_section(MAC), "platform"), "macOS")


func test_deck_preset_settings() -> void:
	assert_eq(_option(DECK, "binary_format/architecture"), "x86_64")
	assert_eq(_option(DECK, "binary_format/embed_pck"), true)
	assert_eq(_option(DECK, "texture_format/s3tc_bptc"), true)
	assert_eq(_option(DECK, "texture_format/etc2_astc"), false)
	assert_eq(_option(DECK, "debug/export_console_wrapper"), 0)


func test_mac_preset_settings() -> void:
	assert_eq(_option(MAC, "binary_format/architecture"), "universal")
	assert_eq(_option(MAC, "application/bundle_identifier"), "com.yoeun.sloop32")
	assert_eq(_option(MAC, "codesign/identity"), "", "no signing identity (ad-hoc)")
	assert_eq(_option(MAC, "notarization/notarization"), 0, "not notarised")
	# The app name comes from the feature-tagged project setting below.
	var features: String = _cfg.get_value(_section(MAC), "custom_features", "")
	assert_true(features.split(",").has("sloop32"), "Mac preset has the sloop32 feature")
	var proj := ConfigFile.new()
	assert_eq(proj.load("res://project.godot"), OK)
	assert_eq(proj.get_value("application", "config/name.sloop32", ""), "Sloop 32")


func test_filters_exclude_non_game_folders() -> void:
	for preset_name: String in [DECK, MAC]:
		var s: String = _section(preset_name)
		assert_eq(_cfg.get_value(s, "export_filter"), "all_resources", preset_name)
		var filters: PackedStringArray = String(_cfg.get_value(s, "exclude_filter", "")).split(",")
		var trimmed: Array[String] = []
		for f: String in filters:
			trimmed.append(f.strip_edges())
		for folder: String in EXCLUDED:
			assert_true(trimmed.has(folder + "*"), "%s excludes %s" % [preset_name, folder])
		var include: String = _cfg.get_value(s, "include_filter", "")
		assert_true(include.contains("data/version.txt"), "%s ships version.txt" % preset_name)


func test_no_signing_secrets_in_presets() -> void:
	for s: String in _cfg.get_sections():
		for key: String in ["codesign/certificate_password", "notarization/apple_id_password"]:
			assert_eq(String(_cfg.get_value(s, key, "")), "", "%s %s is empty" % [s, key])


func test_shader_and_pipeline_cache_enabled() -> void:
	assert_true(ProjectSettings.get_setting("rendering/shader_compiler/shader_cache/enabled"))
	assert_true(ProjectSettings.get_setting("rendering/rendering_device/pipeline_cache/enable"))


func test_etc2_astc_import_enabled() -> void:
	# The macOS universal export (arm64) refuses to run without ETC2/ASTC imports.
	assert_true(ProjectSettings.get_setting("rendering/textures/vram_compression/import_etc2_astc"))


func test_version_file() -> void:
	var text: String = FileAccess.get_file_as_string("res://data/version.txt").strip_edges()
	assert_true(text.begins_with("0.1."), "version is 0.1.<commits>: %s" % text)
	assert_true(text.trim_prefix("0.1.").is_valid_int())


func test_export_script_skip_checks_flag() -> void:
	var text: String = FileAccess.get_file_as_string("res://tools/export.sh")
	assert_true(text.contains("--skip-checks"), "export.sh has a --skip-checks option")
	assert_true(text.contains("tools/check.sh"), "export.sh still runs check.sh by default")
	assert_true(text.contains("checks skipped"), "export.sh says when checks were skipped")


func test_deck_launcher() -> void:
	var text: String = FileAccess.get_file_as_string("res://tools/deck/launch.sh")
	assert_true(text.contains("SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD=1"))
	assert_true(text.contains("sloop32.x86_64"))
