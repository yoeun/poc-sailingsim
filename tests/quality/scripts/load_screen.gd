extends QualityScript
## load_screen (ticket 53): the main menu's Load opens the slot screen over the attract scene:
## slot 1 docked at Palm Cay and the autosave sailing near Isla Verde, each with a thumbnail of
## the scene taken from two angles; slot 2 empty; slot 3 made with an older build (greyed). The
## slots live in a scratch folder; the saves are the test fixtures with fixed dates.

const MENU_SCENE: String = "res://ui/menus/main_menu.tscn"
const SLOT_DIR: String = "user://quality/load_screen_slots/"
const FIXTURES: String = "res://tests/fixtures/saves/"
const THUMB_AT: Array[float] = [6.0, 13.0]
const OPEN_AT_S: float = 16.0
const SAVED_AT: int = 1796749250  # 2026-12-07

var menu: MainMenu
var _thumbs: int = 0


func setup(parent: Node) -> void:
	Settings.cfg.set_value("progress", "first_launch_done", true)  # in memory: no card
	InputRouter.reset()
	SaveSlots.dir = SLOT_DIR
	DirAccess.make_dir_recursive_absolute(SLOT_DIR)
	for s: StringName in SaveSlots.SLOTS:
		for ext: String in [".json", ".json.bak", ".png"]:
			DirAccess.remove_absolute(SLOT_DIR + String(s) + ext)
	_write(&"slot1", "v2_docked.json", 0, {"kind": "docked", "place": "Palm Cay"}, 1240.0)
	_write(&"auto", "v2_sailing.json", 0, {"kind": "sailing", "place": "Isla Verde"}, 860.0)
	_write(&"slot3", "v2_sailing.json", -1, {"kind": "anchored", "place": "Coral Bay"}, 310.0)
	menu = (load(MENU_SCENE) as PackedScene).instantiate() as MainMenu
	menu.capture_loading_bg = false
	menu.change_scene = func(_p: String) -> void: pass
	menu.quit_game = func() -> void: pass
	parent.add_child(menu)
	world = menu.background.world
	boat = world.call("boat")
	mark("menu")


func _write(
	slot: StringName, fixture: String, version_delta: int, loc: Dictionary, money: float
) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURES + fixture))
	# An older build's save: older than any version this build upgrades (ticket 87).
	var base: int = SaveGame.SAVE_VERSION if version_delta >= 0 else SaveGame.MIN_READ_VERSION
	d["save_version"] = base + version_delta
	d["saved_at_unix"] = SAVED_AT + (3 * 3600 if slot == &"auto" else 0)
	d["location"] = loc
	((d["systems"] as Dictionary)["economy"] as Dictionary)["money"] = money
	SaveGame.write(SaveSlots.path(slot), d)


func tick(t: float) -> void:
	Clock.game_time = MenuBackground.START_H * 3600.0  # the menu holds the sunset light
	if _thumbs < THUMB_AT.size() and t >= THUMB_AT[_thumbs]:
		_grab([&"slot1", &"auto"][_thumbs])
		_thumbs += 1
	if t >= OPEN_AT_S and not has_mark("load_screen"):
		menu.open_load()
		mark("load_screen")


func _grab(slot: StringName) -> void:
	var img: Image = await SaveSlots.grab_thumbnail(menu.get_viewport())
	if img != null:
		img.save_png(SaveSlots.thumb_path(slot))
