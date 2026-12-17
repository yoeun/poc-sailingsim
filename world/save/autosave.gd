class_name Autosave
extends Node
## Autosave (#78, spec section 20 and I25), always to the `auto` slot, only in a Cruise
## game (never in Learn or the main menu's attract World). Triggers: docking (Events.docked),
## the anchor becoming SET, every INTERVAL_S of real play time (pause not counted; #16: once a
## frame, so time warp and passage mode do not shorten it), quitting to
## the main menu or the desktop, and the window losing focus (Deck suspend). A trigger only marks
## a save as due; it is written between sim steps (poll, from _process), when SaveRules allows
## it, retried every RETRY_S real seconds until then (a newer trigger just keeps it due). Quitting
## saves at once if allowed and never waits. A small "Saving…" spinner shows bottom-right for
## SPINNER_S; no message. The thumbnail is the next frame without the HUD.

signal saved(reason: StringName)

const INTERVAL_S: float = 900.0  # 15 min of play
const RETRY_S: float = 1.0
const SPINNER_S: float = 1.0
const SPINNER_LAYER: int = 12  # above the HUD and the frame counter, below the pause menu

var world: Node
## Changes the scene after a desktop quit (tests record the call instead).
var quit_game: Callable = Callable()
var due: bool = false
var reason: StringName = &""
var saves: int = 0  # autosaves written (tests)
var since_s: float = 0.0  # play time since the last timed autosave
var writing: bool = false  # a save is between capture and write (thumbnail frame)

var _retry_s: float = 0.0
var _spinner: AutosaveSpinner
var _spinner_s: float = 0.0


## True when this World autosaves at all: the player's Cruise game (World.is_game_world: not
## the attract scene, not a test or quality World).
static func applies(w: Node) -> bool:
	if w == null or Game.mode == &"learn" or w.get("attract") == true:
		return false
	return not w.has_method("is_game_world") or bool(w.call("is_game_world"))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Events.docked.connect(_on_docked)
	Events.anchor_state_changed.connect(_on_anchor)
	get_tree().set_auto_accept_quit(false)
	var layer := CanvasLayer.new()
	layer.name = "AutosaveLayer"
	layer.layer = SPINNER_LAYER
	add_child(layer)
	_spinner = AutosaveSpinner.new()
	_spinner.visible = false
	layer.add_child(_spinner)


func _exit_tree() -> void:
	if Events.docked.is_connected(_on_docked):
		Events.docked.disconnect(_on_docked)
	if Events.anchor_state_changed.is_connected(_on_anchor):
		Events.anchor_state_changed.disconnect(_on_anchor)
	if is_inside_tree():
		get_tree().set_auto_accept_quit(true)


## World.sim_step, once a frame: real play time toward the timed autosave (not while paused).
func tick(dt: float) -> void:
	since_s += dt
	if since_s >= INTERVAL_S:
		since_s = 0.0
		trigger(&"timer")


## Marks an autosave as due (written by the next poll that SaveRules allows).
func trigger(why: StringName) -> void:
	if not applies(world):
		return
	due = true
	reason = why
	_retry_s = 0.0


func _process(delta: float) -> void:
	poll(delta)
	if _spinner_s > 0.0:
		_spinner_s -= delta
		_spinner.visible = _spinner_s > 0.0


## Writes a due autosave when allowed; else waits RETRY_S real seconds before asking again.
func poll(real_dt: float) -> void:
	if not due or writing:
		return
	_retry_s -= real_dt
	if _retry_s > 0.0:
		return
	if SaveRules.can_save(world) != "":
		_retry_s = RETRY_S
		return
	due = false
	_write(reason, SaveSlots.can_render())


## Saves now if SaveRules allows (quit, focus loss); returns whether it saved. Without a
## thumbnail it is synchronous.
func save_now(why: StringName, thumbnail: bool = false) -> bool:
	if not applies(world) or SaveRules.can_save(world) != "":
		return false
	due = false
	if thumbnail and SaveSlots.can_render():
		await _write(why, true)
	else:
		_write(why, false)
	return true


func _write(why: StringName, thumbnail: bool) -> void:
	var d: Dictionary = SaveGame.capture(world)
	var thumb: Image = null
	if thumbnail:
		writing = true
		thumb = await SaveSlots.grab_thumbnail(get_viewport())
		writing = false
	if SaveSlots.save(SaveSlots.AUTO, d, thumb) != OK:
		push_warning("Autosave failed")
		return
	saves += 1
	_spinner_s = SPINNER_S
	if _spinner != null:
		_spinner.visible = true
	saved.emit(why)


## Replaces the auto slot's thumbnail with the next frame's (best effort, after a save).
func _refresh_thumb() -> void:
	if not SaveSlots.can_render():
		DirAccess.remove_absolute(SaveSlots.thumb_path(SaveSlots.AUTO))  # never a stale picture
		return
	var thumb: Image = await SaveSlots.grab_thumbnail(get_viewport())
	if thumb != null:
		var tmp: String = SaveSlots.thumb_path(SaveSlots.AUTO) + ".tmp.png"
		if thumb.save_png(tmp) == OK:
			SaveGame.replace_file(tmp, SaveSlots.thumb_path(SaveSlots.AUTO))


## Saves at once without a thumbnail if SaveRules allows; returns whether it saved.
func try_save(why: StringName) -> bool:
	if not applies(world) or SaveRules.can_save(world) != "":
		return false
	due = false
	_write(why, false)
	return true


## Pause menu > Quit to main menu (PauseMenu.before_quit).
func before_quit() -> void:
	await save_now(&"quit", true)


func _on_docked(_id: StringName) -> void:
	trigger(&"docked")


func _on_anchor(state: int) -> void:
	if state == Anchor.State.SET:
		trigger(&"anchor")


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if applies(world) and is_inside_tree() and try_save(&"focus"):
				_refresh_thumb()  # the save is on disk first: a suspend may stop the frames
		NOTIFICATION_WM_CLOSE_REQUEST:
			_quit_to_desktop()


## Window close (Cmd-Q, the close button): autosave, then quit.
func _quit_to_desktop() -> void:
	await save_now(&"quit", true)
	if quit_game.is_valid():
		quit_game.call()
	elif is_inside_tree():
		get_tree().quit()
