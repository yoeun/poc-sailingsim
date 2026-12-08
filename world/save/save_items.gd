class_name SaveItems
extends Node
## The pause menu's Save (order 20) and Load (order 21) (ticket 53; replaces ticket 25's quick
## save): each opens the slot screen (SaveLoadScreen) over the menu. Save is greyed with
## SaveRules' reason; Load when no slot can be loaded. Saving captures the game, closes the menu,
## takes the thumbnail from the next frame (no HUD) and writes the slot, then "Saved". Loading
## asks first, then starts the loading screen with the slot's save (Game.pending_load).

const ORDER_SAVE: int = 20
const ORDER_LOAD: int = 21
const SCREEN_SCENE := preload("res://ui/menus/save_load_screen.tscn")

var world: Node
## Changes the scene (tests record the call instead).
var change_scene: Callable = Callable()


func _ready() -> void:
	var cruise := func() -> bool: return Game.mode != &"learn"
	PauseMenu.register_item(
		&"save",
		"PAUSE_SAVE",
		ORDER_SAVE,
		open_save_screen,
		func() -> bool: return SaveRules.can_save(world) == "",
		cruise,
		func() -> String: return SaveRules.can_save(world)
	)
	PauseMenu.register_item(
		&"load",
		"PAUSE_LOAD",
		ORDER_LOAD,
		open_load_screen,
		func() -> bool: return SaveSlots.newest() != &"",
		cruise,
		func() -> String: return tr("MENU_NO_SAVE")
	)


func _exit_tree() -> void:
	PauseMenu.unregister_item(&"save")
	PauseMenu.unregister_item(&"load")


func open_save_screen() -> SaveLoadScreen:
	return _open(SaveLoadScreen.Mode.SAVE)


func open_load_screen() -> SaveLoadScreen:
	return _open(SaveLoadScreen.Mode.LOAD)


func _open(mode: SaveLoadScreen.Mode) -> SaveLoadScreen:
	var pm: PauseMenu = _menu()
	var s := SCREEN_SCENE.instantiate() as SaveLoadScreen
	s.mode = mode
	s.confirm_load = true
	if mode == SaveLoadScreen.Mode.SAVE:
		s.slot_chosen.connect(save_from_menu)
	else:
		s.slot_chosen.connect(load_slot)
	if pm != null:
		s.back_requested.connect(pm.close_overlay.bind(true))
		pm.open_overlay(s)
	return s


## The save screen's choice: capture now, close the menu, thumbnail, write, "Saved".
func save_from_menu(slot: StringName) -> void:
	if SaveRules.can_save(world) != "":
		return
	var d: Dictionary = SaveGame.capture(world)
	_close_menu()
	var thumb: Image = await SaveSlots.grab_thumbnail(get_viewport())
	var e: Error = SaveSlots.save(slot, d, thumb)
	if e == OK:
		Events.message.emit(tr("MSG_GAME_SAVED"), &"info")
	else:
		Events.message.emit(tr("MSG_SAVE_FAILED"), &"warning")


## Writes the slot at once without a thumbnail (tests, tools); SaveRules first.
func save_now(slot: StringName) -> Error:
	if SaveRules.can_save(world) != "":
		return ERR_UNAVAILABLE
	return SaveSlots.save(slot, SaveGame.capture(world), null)


## Restarts the game from the slot through the loading screen.
func load_slot(slot: StringName) -> void:
	var d: Dictionary = SaveSlots.load_dict(slot)
	if d.has("error"):
		return
	_close_menu()
	Game.pending_load = d
	if change_scene.is_valid():
		change_scene.call(LoadingScreen.SCENE_PATH)
	else:
		get_tree().change_scene_to_file(LoadingScreen.SCENE_PATH)


func _menu() -> PauseMenu:
	return world.call("pause_menu") as PauseMenu if world != null else null


func _close_menu() -> void:
	var pm: PauseMenu = _menu()
	if pm != null and pm.is_open():
		pm.close()
