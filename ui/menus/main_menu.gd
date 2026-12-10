class_name MainMenu
extends Control
## The main menu (#76, spec section 20), the project's main scene: the title top left, a
## left column of items (Continue, Cruise, Learn, Load, Settings, Credits, Quit; 22 px, a gold
## focus bar) over the sunset attract scene (MenuBackground), the version in the corner. Gamepad
## first (D-pad / stick, A, B); mouse and keyboard work too. The first launch asks "New to
## sailing?" once. New game, the first-launch card and the credits open over the scene.
## Debug: `-- --world` or `-- --region=<id>` skips the menu and starts the World directly (the
## old main scene; `godot --path . res://world/world.tscn` does the same).
## Issue #78: Continue loads the newest slot (SaveSlots.newest), Load opens the slot screen; both
## and a new game go through the loading screen. The attract scene is rendered once into
## LoadingScreen.BG_PATH for the loading screen's background.
## Issue #82: Learn opens the course screen (also after a lesson's Lessons / Quit lesson, through
## LearnProgress.return_course, and from the first launch's "Yes, teach me").
## #29: the soundtrack, "Seaside Evening" (MenuMusic), plays while the menu is open; #32: it
## fades out when the menu changes scene.

const WORLD_SCENE := "res://world/world.tscn"
const NEW_GAME_SCENE := preload("res://ui/menus/new_game.tscn")
const FIRST_LAUNCH_SCENE := preload("res://ui/menus/first_launch.tscn")
const CREDITS_SCENE := preload("res://ui/menus/credits.tscn")
const SETTINGS_SCENE := preload("res://ui/menus/settings_screen.tscn")
const SAVE_LOAD_SCENE := preload("res://ui/menus/save_load_screen.tscn")  # #78
const COURSE_SCENE := preload("res://ui/learn/course_screen.tscn")  # #82
const BG_CAPTURE_S: float = 6.0  # the attract scene has settled (#78)
const VERSION_PATH := "res://data/version.txt"
const HINT_GLYPH_PX: int = 28
const ITEM_IDS: Array[StringName] = [
	&"continue", &"cruise", &"learn", &"load", &"settings", &"credits", &"quit"
]

## Build the attract World behind the menu (tests turn it off for speed).
var background_enabled: bool = true
## Issue #78: render the attract scene into LoadingScreen.BG_PATH once, when it is missing.
var capture_loading_bg: bool = true
## Changes the scene (tests record the call instead).
var change_scene: Callable = Callable()
## Quits the game (tests record the call instead).
var quit_game: Callable = Callable()

var background: MenuBackground
var list: MenuList
var screen: Control  # the open sub-screen (New game, first launch, credits, settings), or null
var graphics: GraphicsApplier  # #77: graphics and display settings, applied live
var music: MenuMusic  # #29

var _return_focus: StringName = &"cruise"

@onready var _title: Label = $Title
@onready var _tagline: Label = $Tagline
@onready var _items: Control = $Items
@onready var _version: Label = $Version
@onready var _screens: Control = $Screens
@onready var _message: Label = $Message


func _ready() -> void:
	if _debug_skip():
		_go_world.call_deferred()
		return
	InputRouter.reset()
	InputRouter.request_context(InputRouter.Context.MENUS, true)
	Clock.paused = false
	Game.new_game_options = {}
	_title.text = tr("MENU_TITLE")
	_tagline.text = tr("MENU_TAGLINE")
	_version.text = version_text()
	_message.text = ""
	graphics = GraphicsApplier.new()
	graphics.name = "GraphicsApplier"
	add_child(graphics)
	_start_music()
	if background_enabled:
		background = MenuBackground.new()
		background.name = "Background"
		add_child(background)
		move_child(background, 0)
	build()
	if background_enabled and capture_loading_bg and SaveSlots.can_render():
		if not FileAccess.file_exists(LoadingScreen.BG_PATH):
			get_tree().create_timer(BG_CAPTURE_S).timeout.connect(_capture_loading_bg)
	var warn: String = LearnProgress.take_warning()
	if warn != "":
		_message.text = tr(warn)
	if not FirstLaunchCard.done():
		FirstLaunchCard.pick_deck_preset(FirstLaunchCard.is_deck())
		open_first_launch()
	elif LearnProgress.return_course != &"":
		var c: StringName = LearnProgress.return_course
		LearnProgress.return_course = &""
		open_learn(c)
	else:
		focus_default.call_deferred()


## #29: the home screen's soundtrack.
func _start_music() -> void:
	music = MenuMusic.new()
	music.name = "MenuMusic"
	add_child(music)


func _exit_tree() -> void:
	InputRouter.request_context(InputRouter.Context.MENUS, false)


## Rebuilds the item column (Continue appears only with a save).
func build() -> void:
	if list != null:
		_items.remove_child(list)
		list.queue_free()
	list = MenuList.new()
	list.name = "List"
	list.item_variation = &"MainMenuItem"
	list.reason_variation = &"MainMenuReason"
	list.item_min_h = 42.0
	list.custom_minimum_size = Vector2(320.0, 0.0)
	var err: String = save_error()
	var has_save: bool = SaveSlots.any_exists()
	if has_save:
		list.add_button(&"continue", tr("MENU_CONTINUE"), continue_game, err == "", _err_text(err))
	list.add_button(&"cruise", tr("MENU_CRUISE"), open_new_game)
	list.add_button(&"learn", tr("MENU_LEARN"), open_learn)
	var load_reason: String = "" if has_save else tr("MENU_NO_SAVE")
	list.add_button(&"load", tr("MENU_LOAD"), open_load, has_save, load_reason)
	list.add_button(&"settings", tr("MENU_SETTINGS"), open_settings)
	list.add_button(&"credits", tr("MENU_CREDITS"), open_credits)
	list.add_button(&"quit", tr("MENU_QUIT"), quit)
	_items.add_child(list)
	list.wire_focus()


## "" when Continue can load a slot, else the newest file's error ("" also when there is no
## file: Continue is hidden then).
func save_error() -> String:
	if not SaveSlots.any_exists() or SaveSlots.newest() != &"":
		return ""
	var best: int = -1
	var err: String = "damaged"
	for s: StringName in SaveSlots.SLOTS:
		var i: Dictionary = SaveSlots.info(s)
		if bool(i["exists"]) and int(i["saved_at_unix"]) > best:
			best = int(i["saved_at_unix"])
			err = str(i["error"])
	return err


func _err_text(err: String) -> String:
	return SaveGame.error_text(err) if err != "" else ""


func focus_default() -> void:
	if list == null or screen != null:
		return
	if list.item(&"continue") != null and not (list.item(&"continue") as Button).disabled:
		list.focus_item(&"continue")
	else:
		list.focus_item(&"cruise")


## Visible item ids, top to bottom.
func item_ids() -> Array[StringName]:
	return list.ids() if list != null else []


# --- actions ---


## Continue: loads the newest slot (SaveSlots.newest) through the loading screen.
func continue_game() -> void:
	var slot: StringName = SaveSlots.newest()
	if slot == &"":
		_message.text = SaveGame.error_text(save_error())
		return
	load_slot(slot)


## Load: the slot screen (all four slots).
func open_load() -> void:
	var s := SAVE_LOAD_SCENE.instantiate() as SaveLoadScreen
	s.mode = SaveLoadScreen.Mode.LOAD
	s.back_requested.connect(close_screen)
	s.slot_chosen.connect(load_slot)
	_open_screen(s, &"load")


## Starts the loading screen with the slot's save.
func load_slot(slot: StringName) -> void:
	var d: Dictionary = SaveSlots.load_dict(slot)
	if d.has("error"):
		_message.text = SaveGame.error_text(str(d["error"]))
		return
	Game.pending_load = d
	_change(LoadingScreen.SCENE_PATH)


func open_new_game() -> void:
	var ng := NEW_GAME_SCENE.instantiate() as NewGameScreen
	ng.back_requested.connect(close_screen)
	ng.start_requested.connect(start_game)
	_open_screen(ng, &"cruise")


func open_credits() -> void:
	var c := CREDITS_SCENE.instantiate() as CreditsScreen
	c.back_requested.connect(close_screen)
	_open_screen(c, &"credits")


## Issue #82: the Learn course screen (course: the tab to show, default Keelboat).
func open_learn(course: StringName = &"keelboat") -> void:
	var c := COURSE_SCENE.instantiate() as CourseScreen
	c.course = course
	c.back_requested.connect(close_screen)
	_open_screen(c, &"learn")


## Issue #77: the settings screen over the menu scene.
func open_settings() -> void:
	var s := SETTINGS_SCENE.instantiate() as SettingsScreen
	s.back_requested.connect(close_screen)
	_open_screen(s, &"settings")


func open_first_launch() -> void:
	var f := FIRST_LAUNCH_SCENE.instantiate() as FirstLaunchCard
	f.chosen.connect(_on_first_launch)
	_open_screen(f, &"cruise")


## Starts a Cruise game with the New game screen's options (World applies them, #76).
func start_game(options: Dictionary) -> void:
	Game.new_game_options = options.duplicate()
	Game.mode = &"cruise"
	Game.set_seed(str(options.get("seed_text", Game.seed_text)))
	Clock.set_start(1, float(options.get("start_hour", Clock.config.start_time_game_h)))
	_change(LoadingScreen.SCENE_PATH)


func quit() -> void:
	if quit_game.is_valid():
		quit_game.call()
	else:
		get_tree().quit()


func close_screen() -> void:
	if screen != null:
		_screens.remove_child(screen)
		screen.queue_free()
		screen = null
	_set_menu_shown(true)
	list.focus_item(_return_focus)


## "Yes, teach me": the Learn course screen (Keelboat), with Cruise's first-time hints on for
## later; "No, let me cruise": the New game screen.
func _on_first_launch(teach: bool) -> void:
	close_screen()
	if not teach:
		open_new_game()
		return
	Settings.set_value(Hints.SETTINGS_SECTION, Hints.SETTINGS_KEY, true)
	open_learn(&"keelboat")


func _open_screen(c: Control, return_to: StringName) -> void:
	if screen != null:
		close_screen()
	_return_focus = return_to
	var f: Control = get_viewport().gui_get_focus_owner()
	if f != null:
		f.release_focus()
	screen = c
	_screens.add_child(c)
	_set_menu_shown(false)


## The item column and title hide under a full screen (New game, credits); the first-launch
## card dims them instead.
func _set_menu_shown(on: bool) -> void:
	var card: bool = screen is FirstLaunchCard
	_items.visible = on or card
	_tagline.visible = on or card
	_message.visible = on
	_title.visible = (
		on or not (screen is SettingsScreen or screen is SaveLoadScreen or screen is CourseScreen)
	)
	if list != null:
		for c: Control in list.items():
			c.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE


func _change(path: String) -> void:
	InputRouter.request_context(InputRouter.Context.MENUS, false)
	if music != null:
		music.fade_out_and_free()  # #32: fades out across the scene change
		music = null
	if change_scene.is_valid():
		change_scene.call(path)
	else:
		get_tree().change_scene_to_file(path)


## The attract scene without the menu, saved once as the loading screen's background.
func _capture_loading_bg() -> void:
	if not is_inside_tree() or FileAccess.file_exists(LoadingScreen.BG_PATH):
		return
	var img: Image = await SaveSlots.grab_view(get_viewport())
	if img != null and not img.is_empty():
		img.convert(Image.FORMAT_RGB8)
		img.save_png(LoadingScreen.BG_PATH)


func _go_world() -> void:
	get_tree().change_scene_to_file(WORLD_SCENE)


static func _debug_skip() -> bool:
	for a: String in OS.get_cmdline_user_args():
		if a == "--world" or a.begins_with("--region="):
			return true
	return false


## "v0.1.33" from data/version.txt (tools/export.sh writes it for an export).
static func version_text() -> String:
	if not FileAccess.file_exists(VERSION_PATH):
		return ""
	var v: String = FileAccess.get_file_as_string(VERSION_PATH).strip_edges()
	return ("v" + v) if v != "" else ""


## Fills a hint line ("A Select · B Back") with the active device's button glyphs.
static func fill_hint(label: RichTextLabel, key: String) -> void:
	label.clear()
	var device: StringName = InputRouter.last_device()
	var parts: PackedStringArray = (
		label
		. tr(key)
		. replace("{cancel}", "\u0001{cancel}\u0001")
		. replace("{accept}", "\u0001{accept}\u0001")
		. split("\u0001")
	)
	for part: String in parts:
		if part == "{accept}" or part == "{cancel}":
			var action: StringName = &"ui_accept" if part == "{accept}" else &"ui_cancel"
			var names: Array[StringName] = Glyphs.names_for_action(action, device)
			if names.is_empty():
				continue
			var tex: Texture2D = Glyphs.texture(names[0])
			if tex != null:
				label.add_image(
					tex, HINT_GLYPH_PX, HINT_GLYPH_PX, Color.WHITE, INLINE_ALIGNMENT_CENTER
				)
			else:
				label.add_text(Glyphs.fallback_text(names[0]))
		elif part != "":
			label.add_text(part)
