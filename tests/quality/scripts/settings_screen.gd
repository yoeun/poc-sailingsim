extends QualityScript
## settings_graphics / settings_controls (ticket 52): the settings screen over the main menu's
## attract scene, on the Graphics tab and the Gamepad controls list, first at 100% text, then at
## 150% (HUD > Text size). The controls list carries one kept clash (reef in on Y with the jib
## furl) so the amber Clash marks and the header count show. Settings live in a scratch file
## for the run, so nothing reaches the player's settings.

const MENU_SCENE: String = "res://ui/menus/main_menu.tscn"
const SCRATCH: String = "user://quality/settings_52.cfg"
const STEPS: Array[Dictionary] = [
	{"t": 12.0, "page": &"graphics", "scale": 1.0, "mark": "graphics_100"},
	{"t": 27.0, "page": &"controls_pad", "scale": 1.0, "mark": "controls_100"},
	{"t": 42.0, "page": &"graphics", "scale": 1.5, "mark": "graphics_150"},
	{"t": 57.0, "page": &"controls_pad", "scale": 1.5, "mark": "controls_150"},
]

var menu: MainMenu


func setup(parent: Node) -> void:
	DirAccess.make_dir_recursive_absolute("user://quality")
	Settings.path = SCRATCH
	Settings.cfg = ConfigFile.new()
	Settings.cfg.set_value("progress", "first_launch_done", true)
	Settings.cfg.set_value("controls", "pad/reef_in", {"type": "joy_button", "index": JOY_BUTTON_Y})
	InputSetup.apply_all()
	InputRouter.reset()
	menu = (load(MENU_SCENE) as PackedScene).instantiate() as MainMenu
	SaveSlots.dir = "user://quality/no_saves/"
	menu.capture_loading_bg = false
	menu.change_scene = func(_p: String) -> void: pass
	menu.quit_game = func() -> void: pass
	parent.add_child(menu)
	world = menu.background.world
	boat = world.call("boat")
	mark("menu")


func tick(t: float) -> void:
	Clock.game_time = MenuBackground.START_H * 3600.0  # the menu holds the sunset light
	for s: Dictionary in STEPS:
		if t >= float(s["t"]) and not has_mark(String(s["mark"])):
			_show(s)


func _show(s: Dictionary) -> void:
	if not menu.screen is SettingsScreen:
		menu.open_settings()
	var scr := menu.screen as SettingsScreen
	var scale: float = float(s["scale"])
	if not is_equal_approx(float(Settings.get_or_default("hud", "text_scale")), scale):
		Settings.set_value("hud", "text_scale", scale)
	scr.open_page(s["page"])
	mark(String(s["mark"]))
