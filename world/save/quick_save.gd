class_name QuickSave
extends Node
## The pause menu's Save (order 20) and Load (order 21) on one file, user://saves/quick.json
## (ticket 25). Save is greyed with SaveRules' reason; Load with the file's problem. Ticket 53
## replaces both with the slot screen.

const ORDER_SAVE: int = 20
const ORDER_LOAD: int = 21
const WORLD_SCENE := "res://world/world.tscn"

var world: Node
var path: String = SaveGame.QUICK_PATH


func _ready() -> void:
	var cruise := func() -> bool: return Game.mode != &"learn"
	PauseMenu.register_item(
		&"save",
		"PAUSE_SAVE",
		ORDER_SAVE,
		save_now,
		func() -> bool: return SaveRules.can_save(world) == "",
		cruise,
		func() -> String: return SaveRules.can_save(world)
	)
	PauseMenu.register_item(
		&"load",
		"PAUSE_LOAD",
		ORDER_LOAD,
		load_now,
		func() -> bool: return load_error() == "",
		cruise,
		func() -> String: return SaveGame.error_text(load_error())
	)


func _exit_tree() -> void:
	PauseMenu.unregister_item(&"save")
	PauseMenu.unregister_item(&"load")


## Writes the quick save when SaveRules allows it, then closes the menu with a message.
func save_now() -> Error:
	if SaveRules.can_save(world) != "":
		return ERR_UNAVAILABLE
	var e: Error = SaveGame.write(path, SaveGame.capture(world))
	_close_menu()
	if e == OK:
		Events.message.emit(tr("MSG_GAME_SAVED"), &"info")
	else:
		Events.message.emit(tr("MSG_SAVE_FAILED"), &"warning")
	return e


## "" when the quick save can be loaded, else SaveGame.read's error.
func load_error() -> String:
	return str(SaveGame.read(path).get("error", ""))


## Restarts the World scene from the quick save (Game.pending_load).
func load_now() -> void:
	var d: Dictionary = SaveGame.read(path)
	if d.has("error"):
		return
	_close_menu()
	Game.pending_load = d
	get_tree().change_scene_to_file(WORLD_SCENE)


func _close_menu() -> void:
	var pm: PauseMenu = world.call("pause_menu") if world != null else null
	if pm != null and pm.is_open():
		pm.close()
