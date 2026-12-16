extends Node
## Player settings stored in user://settings.cfg; every change is saved at once and announced
## with `changed` (#77). DEFAULTS holds every key the settings screen shows. At start the
## file is loaded (a corrupt or missing file is replaced by defaults) and the display, frame
## cap, audio volumes and the root viewport's graphics are applied before the first scene shows.

signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"
const PRESETS: Array[StringName] = [&"low", &"medium", &"high", &"deck"]
const CUSTOM: StringName = &"custom"
## Graphics preset columns (spec section 20). msaa: 0 off, 2 = 2x, 4 = 4x. max_3d_pixels (#117):
## the most pixels the 3D view is drawn at (0 = the window's own); render_scale is relative to it.
const PRESET_VALUES: Dictionary = {
	&"low":
	{
		"render_scale": 0.75,
		"max_3d_pixels": 1280 * 800,
		"msaa": 0,
		"shadow_size": 0,
		"ocean_grid": 100,
		"clouds": 20,
		"rain_drops": 2000,
		"ssao": false,
	},
	&"medium":
	{
		"render_scale": 0.85,
		"max_3d_pixels": 1920 * 1200,
		"msaa": 2,
		"shadow_size": 512,
		"ocean_grid": 150,
		"clouds": 30,
		"rain_drops": 4000,
		"ssao": false,
	},
	&"high":
	{
		"render_scale": 1.0,
		"max_3d_pixels": 1920 * 1200,
		"msaa": 4,
		"shadow_size": 2048,
		"ocean_grid": 200,
		"clouds": 40,
		"rain_drops": 6000,
		"ssao": true,
	},
	&"deck":
	{
		"render_scale": 0.85,
		"max_3d_pixels": 1920 * 1200,
		"msaa": 0,
		"shadow_size": 1024,
		"ocean_grid": 150,
		"clouds": 30,
		"rain_drops": 3000,
		"ssao": false,
	},
}
const DEFAULTS: Dictionary = {
	"graphics":
	{
		"preset": "high",
		"render_scale": 1.0,
		"max_3d_pixels": 1920 * 1200,
		"msaa": 4,
		"shadow_size": 2048,
		"ocean_grid": 200,
		"clouds": 40,
		"rain_drops": 6000,
		"ssao": true,
	},
	"display":
	{
		"frame_cap": 60,
		"window_mode": "windowed",
		"resolution": "1280x800",
	},
	"audio":
	{
		"master": 80,
		"music": 60,
		"effects": 80,
		"ambience": 70,
	},
	"camera":
	{
		"sensitivity": 1.0,
		"invert_x": false,
		"invert_y": false,
		"first_person_roll": 0.5,
	},
	"hud":
	{
		"depth_chart": true,
		"wind_rose": true,
		"compass_tape": true,
		"event_messages": true,
		"gust_warning": true,
		"trim_bands": true,
		"show_fps": true,
		"text_scale": 1.0,
		"shallow_alarm_m": 3.0,  # shown under Gameplay; #52 reads it here
	},
	"controls": {},
	"accessibility":
	{
		"colour_blind_marks": false,
		"reduced_shake": false,
		"hold_to_toggle": false,
		"captions": true,
		"reduced_flashes": false,
	},
	"gameplay":
	{
		"auto_mode_allowed": true,
		"tutorial_hints": true,
		"breakdowns": "off",
	},
}
## Volume setting -> the buses it drives (spec I33). Alarms follow Master only.
const AUDIO_BUSES: Dictionary = {
	"master": ["Master"],
	"music": ["Music"],
	"effects": ["Boat", "UI"],
	"ambience": ["Ambience"],
}

## The file this instance reads and writes (tests point a second instance elsewhere).
var path: String = PATH
var cfg: ConfigFile
## Apply display, audio and the root viewport at _ready (a test instance turns this off).
var apply_on_ready: bool = true


func _ready() -> void:
	load_file()
	if apply_on_ready:
		apply_startup()


## (Re)reads `path`; a missing or corrupt file is replaced by an empty one (all defaults).
func load_file() -> void:
	cfg = ConfigFile.new()
	var err: Error = cfg.load(path)
	if err != OK:
		cfg = ConfigFile.new()
		cfg.save(path)


func get_value(section: String, key: String, default: Variant) -> Variant:
	return cfg.get_value(section, key, default)


## The stored value, or DEFAULTS' value when the key is missing (null if it has no default). A
## graphics key missing from a file with a stored preset (a key newer than the file, #117) reads as
## that preset's value, so the preset does not turn Custom.
func get_or_default(section: String, key: String) -> Variant:
	if cfg.has_section_key(section, key):
		return cfg.get_value(section, key)
	if section == "graphics" and cfg.has_section_key("graphics", "preset"):
		var vals: Dictionary = PRESET_VALUES.get(current_preset(), {})
		if vals.has(key):
			return vals[key]
	return (DEFAULTS.get(section, {}) as Dictionary).get(key, null)


## Stores, saves and announces a value. A graphics key changed by hand away from the preset's
## value makes the preset Custom.
func set_value(section: String, key: String, value: Variant) -> void:
	cfg.set_value(section, key, value)
	cfg.save(path)
	changed.emit(section, key, value)
	if section != "graphics" or key == "preset":
		return
	var p: StringName = current_preset()
	if p != CUSTOM and not matches_preset(p):
		cfg.set_value("graphics", "preset", String(CUSTOM))
		cfg.save(path)
		changed.emit("graphics", "preset", String(CUSTOM))


## Writes every graphics key of a preset (&"low", &"medium", &"high", &"deck") and the preset.
func apply_preset(preset: StringName) -> void:
	if not PRESET_VALUES.has(preset):
		return
	var vals: Dictionary = PRESET_VALUES[preset]
	cfg.set_value("graphics", "preset", String(preset))
	for k: String in vals:
		cfg.set_value("graphics", k, vals[k])
	cfg.save(path)
	changed.emit("graphics", "preset", String(preset))


## Puts a section back to DEFAULTS (controls: removes every rebinding).
func reset_section(section: String) -> void:
	if cfg.has_section(section):
		cfg.erase_section(section)
	cfg.save(path)
	changed.emit(section, "", null)


## Removes one key, so it reads as its default again.
func erase_value(section: String, key: String) -> void:
	if not cfg.has_section_key(section, key):
		return
	cfg.erase_section_key(section, key)
	cfg.save(path)
	changed.emit(section, key, get_or_default(section, key))


## Removes every key of a section that starts with prefix (one save, one `changed`).
func erase_prefix(section: String, prefix: String) -> void:
	if not cfg.has_section(section):
		return
	for k: String in cfg.get_section_keys(section):
		if k.begins_with(prefix):
			cfg.erase_section_key(section, k)
	cfg.save(path)
	changed.emit(section, prefix, null)


## The stored preset name (&"low", &"medium", &"high", &"deck" or &"custom").
func current_preset() -> StringName:
	return StringName(str(get_or_default("graphics", "preset")))


## Does every graphics key hold this preset's value?
func matches_preset(preset: StringName) -> bool:
	if not PRESET_VALUES.has(preset):
		return false
	var vals: Dictionary = PRESET_VALUES[preset]
	for k: String in vals:
		var v: Variant = get_or_default("graphics", k)
		if typeof(vals[k]) == TYPE_FLOAT:
			if not is_equal_approx(float(v), float(vals[k])):
				return false
		elif v != vals[k]:
			return false
	return true


## Display, frame cap, audio volumes and the root viewport's scale and MSAA.
func apply_startup() -> void:
	apply_audio()
	GraphicsApplier.apply_display(self)
	if is_inside_tree():
		GraphicsApplier.apply_viewport(get_tree().root, self)
	if not changed.is_connected(_on_changed):
		changed.connect(_on_changed)


func _on_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "audio":
		apply_audio()
	elif section == "controls":
		InputSetup.apply_all()


## Bus faders from the audio section: linear_to_db(v / 100) (0 = silent).
func apply_audio() -> void:
	for k: String in AUDIO_BUSES:
		var v: float = clampf(float(get_or_default("audio", k)), 0.0, 100.0) / 100.0
		var db: float = linear_to_db(v) if v > 0.0 else -80.0
		for bus: String in AUDIO_BUSES[k]:
			var i: int = AudioServer.get_bus_index(bus)
			if i >= 0:
				AudioServer.set_bus_volume_db(i, db)
