class_name GraphicsApplier
extends Node
## Applies the graphics and display settings live (ticket 52): the viewport's 3D scale (FSR 1.0
## below 1) and MSAA, the directional shadow atlas size and the sun's shadows, SSAO in the
## World's Environment, the frame cap, the window mode and size. One sits in the World and one
## in the main menu; the Settings autoload applies the static parts once at start. The ocean
## grid, the clouds and the rain apply their own keys (they listen to Settings.changed).

const RESOLUTIONS: Array[String] = ["1280x800", "1600x1000", "1920x1200", "2560x1600"]
const WINDOW_MODES: Array[String] = ["windowed", "fullscreen", "borderless"]
const FRAME_CAPS: Array[int] = [30, 40, 60, 0]

## The World's Environment (SSAO) and sun and moon (shadows); null = Celestial.main, or skipped.
var environment: Environment
var celestial: Celestial


func _ready() -> void:
	if not Settings.changed.is_connected(_on_changed):
		Settings.changed.connect(_on_changed)
	apply()


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_changed):
		Settings.changed.disconnect(_on_changed)


func _on_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "graphics":
		apply()
	elif section == "display":
		apply_display(Settings)


## Everything this node owns, now.
func apply() -> void:
	if is_inside_tree():
		apply_viewport(get_viewport(), Settings)
	var shadow: int = int(Settings.get_or_default("graphics", "shadow_size"))
	var c: Celestial = celestial
	if c == null and Celestial.main != null and is_instance_valid(Celestial.main):
		c = Celestial.main
	if c != null:
		c.shadows_allowed = shadow > 0
		if shadow <= 0:
			c.sun.shadow_enabled = false
	if environment != null:
		environment.ssao_enabled = bool(Settings.get_or_default("graphics", "ssao"))


## The viewport's 3D scale and MSAA and the shadow atlas size from the graphics section.
static func apply_viewport(vp: Viewport, s: Node) -> void:
	if vp == null:
		return
	var scale: float = clampf(
		float(s.call(&"get_or_default", "graphics", "render_scale")), 0.5, 1.0
	)
	vp.scaling_3d_mode = (
		Viewport.SCALING_3D_MODE_FSR if scale < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
	)
	vp.scaling_3d_scale = scale
	vp.msaa_3d = msaa_mode(int(s.call(&"get_or_default", "graphics", "msaa")))
	var shadow: int = int(s.call(&"get_or_default", "graphics", "shadow_size"))
	if shadow > 0:
		RenderingServer.directional_shadow_atlas_set_size(shadow, true)


static func msaa_mode(samples: int) -> Viewport.MSAA:
	if samples >= 8:
		return Viewport.MSAA_8X
	if samples >= 4:
		return Viewport.MSAA_4X
	if samples >= 2:
		return Viewport.MSAA_2X
	return Viewport.MSAA_DISABLED


## Frame cap and V-sync; on the Mac the window mode and size (only once the player has set
## them, so command-line sizes and the Deck's own screen are left alone). Skipped headless.
static func apply_display(s: Node) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Engine.max_fps = maxi(int(s.call(&"get_or_default", "display", "frame_cap")), 0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	if FirstLaunchCard.is_deck():
		return
	var cfg: ConfigFile = s.get(&"cfg")
	if cfg == null:
		return
	if cfg.has_section_key("display", "window_mode"):
		match str(cfg.get_value("display", "window_mode", "windowed")):
			"fullscreen":
				DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			"borderless":
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			_:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	var windowed: bool = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED
	if windowed and cfg.has_section_key("display", "resolution"):
		var wh: Vector2i = parse_resolution(str(cfg.get_value("display", "resolution", "")))
		if wh != Vector2i.ZERO and DisplayServer.window_get_size() != wh:
			DisplayServer.window_set_size(wh)


## "1600x1000" -> Vector2i(1600, 1000); ZERO if malformed.
static func parse_resolution(text: String) -> Vector2i:
	var parts: PackedStringArray = text.split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i.ZERO
	return Vector2i(int(parts[0]), int(parts[1]))
