extends QualityScript
## main_menu (ticket 51): the main menu over its attract scene (the boat sailing itself round
## Little Cay at sunset, the slow camera orbit), then the New game screen over the same scene.

const MENU_SCENE: String = "res://ui/menus/main_menu.tscn"
const NEW_GAME_AT_S: float = 30.0

var menu: MainMenu


func setup(parent: Node) -> void:
	Settings.cfg.set_value("progress", "first_launch_done", true)  # in memory: no card
	InputRouter.reset()
	menu = (load(MENU_SCENE) as PackedScene).instantiate() as MainMenu
	SaveSlots.dir = "user://quality/no_saves/"  # no Continue: the same menu on every machine
	menu.capture_loading_bg = false
	menu.change_scene = func(_p: String) -> void: pass
	menu.quit_game = func() -> void: pass
	parent.add_child(menu)
	world = menu.background.world
	boat = world.call("boat")
	mark("menu")


func tick(t: float) -> void:
	Clock.game_time = MenuBackground.START_H * 3600.0  # the menu holds the sunset light
	if t >= NEW_GAME_AT_S and not has_mark("new_game"):
		menu.open_new_game()
		mark("new_game")
