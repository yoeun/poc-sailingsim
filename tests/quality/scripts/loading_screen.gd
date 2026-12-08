extends QualityScript
## loading_screen (ticket 53): the loading screen as a load reaches the islands: its background
## is the main menu's attract scene rendered once (here into a scratch file, as the menu does
## into user://loading_bg.png), the region name, a tip and the bar at 45% "Building the islands".
## The attract World keeps running under it (the runner needs one); the screen covers it.

const MENU_SCENE: String = "res://ui/menus/main_menu.tscn"
const BG: String = "user://quality/loading_bg.png"
const GRAB_AT_S: float = 6.0
const SHOW_AT_S: float = 9.0
const TIP: String = "TIP_01"

var menu: MainMenu
var screen: LoadingScreen
var _grabbed: bool = false


func setup(parent: Node) -> void:
	Settings.cfg.set_value("progress", "first_launch_done", true)
	InputRouter.reset()
	DirAccess.make_dir_recursive_absolute(BG.get_base_dir())
	SaveSlots.dir = "user://quality/no_saves/"
	menu = (load(MENU_SCENE) as PackedScene).instantiate() as MainMenu
	menu.capture_loading_bg = false
	menu.change_scene = func(_p: String) -> void: pass
	menu.quit_game = func() -> void: pass
	parent.add_child(menu)
	world = menu.background.world
	boat = world.call("boat")
	mark("menu")


func tick(t: float) -> void:
	Clock.game_time = MenuBackground.START_H * 3600.0
	if t >= GRAB_AT_S and not _grabbed:
		_grabbed = true
		_grab()
	if t >= SHOW_AT_S and not has_mark("loading"):
		Game.new_game_options = {"region": RegionIndex.default_id()}
		screen = (load(LoadingScreen.SCENE_PATH) as PackedScene).instantiate() as LoadingScreen
		screen.auto_start = false
		screen.bg_path = BG
		menu.add_child(screen)
		Game.new_game_options = {}
		screen.show_tip(TranslationServer.translate(TIP))
		screen.show_progress(0.45, TranslationServer.translate("LOADING_ISLANDS"))
		mark("loading")


func _grab() -> void:
	var img: Image = await SaveSlots.grab_view(menu.get_viewport())
	if img != null:
		img.convert(Image.FORMAT_RGB8)
		img.save_png(BG)
