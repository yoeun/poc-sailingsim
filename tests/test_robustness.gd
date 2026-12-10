extends GutTest
## Issue #78 robustness (spec I25): a 2 s frame hitch advances the simulation by at most 8
## physics steps of at most 0.1 s; a controller disconnect pauses both clocks with the message
## (also over the loading screen and menus), reconnect + A resumes; focus loss pauses; a corrupt
## settings.cfg gives the defaults. WorldLoader: progress in increasing order ending at 1.0, and
## a loaded save is applied before the first sim step.

const WORLD_SCENE: String = "res://world/world.tscn"
const PAUSE_SCENE: String = "res://ui/menus/pause_menu.tscn"
const LOADING_SCENE: String = "res://ui/menus/loading_screen.tscn"
const FIXTURE: String = "res://tests/fixtures/saves/v2_sailing.json"
const PAD: int = 0

var _clock: Dictionary
var _mode: StringName


func before_each() -> void:
	_clock = Clock.to_dict()
	_mode = Game.mode
	Game.pending_load = {}
	Game.new_game_options = {}
	InputRouter.reset()
	Clock.paused = false


func after_each() -> void:
	Clock.from_dict(_clock)
	Game.mode = _mode
	Game.pending_load = {}
	Game.new_game_options = {}
	InputRouter.reset()
	Clock.paused = false


func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _pad_button(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = button
		ev.pressed = pressed
		_send(ev)


func test_frame_hitch_is_clamped() -> void:
	assert_eq(Engine.max_physics_steps_per_frame, 8, "at most 8 physics steps per frame")
	assert_eq(int(ProjectSettings.get_setting("physics/common/max_physics_steps_per_frame")), 8)
	Game.mode = &"cruise"
	Clock.set_start(1, 10.0)
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	add_child_autofree(w)
	w.set_physics_process(false)
	var t0: float = Clock.sim_time
	w.call("_physics_process", 2.0)  # a 2 s frame
	assert_almost_eq(Clock.sim_time - t0, 0.1, 1e-9, "one step never advances more than 0.1 s")
	# The engine calls at most 8 fixed steps for the hitch: 8 x 1/60 s.
	for i: int in Engine.max_physics_steps_per_frame:
		w.call("_physics_process", 1.0 / 60.0)
	assert_lt(Clock.sim_time - t0, 0.1 + 8.0 * 0.1 + 1e-9)


func test_controller_loss_over_the_loading_screen() -> void:
	var ls := (load(LOADING_SCENE) as PackedScene).instantiate() as LoadingScreen
	ls.auto_start = false
	add_child_autofree(ls)
	_pad_button(JOY_BUTTON_B)  # the pad is the active device
	assert_ne(InputRouter.last_device(), &"keyboard")
	var gt: float = Clock.game_time
	var st: float = Clock.sim_time
	InputRouter._on_joy_connection_changed(PAD, false)
	assert_true(InputRouter.controller_lost_shown(), "the message shows over the loading screen")
	assert_true(Clock.paused)
	Clock.advance(1.0)
	assert_eq(Clock.game_time, gt, "game clock paused")
	assert_eq(Clock.sim_time, st, "sim clock paused")
	InputRouter._on_joy_connection_changed(PAD, true)
	assert_true(InputRouter.controller_lost_shown(), "reconnected: waits for A")
	var prompt: RichTextLabel = (
		InputRouter.get_node("ControllerLost/Center/Box/Prompt") as RichTextLabel
	)
	if prompt != null:
		assert_true(prompt.visible, "Press A to continue")
	_pad_button(JOY_BUTTON_A)
	assert_false(InputRouter.controller_lost_shown())
	assert_false(Clock.paused, "resumed")


func test_controller_loss_in_the_main_menu_and_keyboard_dismisses() -> void:
	var m := (load("res://ui/menus/main_menu.tscn") as PackedScene).instantiate() as MainMenu
	m.background_enabled = false
	m.capture_loading_bg = false
	add_child_autofree(m)
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	InputRouter._on_joy_connection_changed(PAD, false)
	assert_true(InputRouter.controller_lost_shown(), "in the menus too")
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.pressed = true
	_send(key)
	assert_false(InputRouter.controller_lost_shown(), "a key dismisses it on the Mac")


func test_focus_loss_pauses() -> void:
	var pm := (load(PAUSE_SCENE) as PackedScene).instantiate() as PauseMenu
	add_child_autofree(pm)
	assert_false(Clock.paused)
	pm.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(pm.is_open(), "the pause menu opens")
	assert_true(Clock.paused)
	pm.close()


func test_corrupt_settings_give_defaults() -> void:
	var path: String = Settings.path
	var text: String = Settings.cfg.encode_to_text()
	var scratch: String = "user://test_saves/corrupt_settings.cfg"
	DirAccess.make_dir_recursive_absolute(scratch.get_base_dir())
	var f := FileAccess.open(scratch, FileAccess.WRITE)
	f.store_string("[graphics\npreset = = \u0000garbage")
	f.close()
	Settings.path = scratch
	Settings.load_file()
	assert_engine_error("ConfigFile parse error", "the parse error is logged")
	assert_eq(Settings.cfg.get_sections().size(), 0, "replaced by an empty file: all defaults")
	assert_eq(
		Settings.get_or_default("graphics", "preset"), Settings.DEFAULTS["graphics"]["preset"]
	)
	Settings.path = path
	Settings.cfg = ConfigFile.new()
	Settings.cfg.parse(text)


func test_loader_progress_and_save_before_first_step() -> void:
	var save: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var loader := WorldLoader.new()
	loader.parent = self
	var fractions: Array[float] = []
	var checks: Array[String] = []
	loader.progress.connect(
		func(f: float, label: String) -> void:
			fractions.append(f)
			if is_equal_approx(f, 0.95):
				var w: Node = loader.world
				if int(w.get("physics_ticks")) != 0 or Clock.sim_time != _save_sim_time(save):
					checks.append("stepped before the save was applied")
				var p: Vector2 = (w.call("boat") as PlayerBoat).physics.pos
				if p.distance_to(_save_pos(save)) > 1e-3:
					checks.append("save not applied at 95%%: %s" % p)
			if label == "":
				checks.append("no label at %.2f" % f)
	)
	loader.load_world({}, save)
	var w: Node = await loader.done
	assert_not_null(w)
	assert_true(w.is_inside_tree())
	assert_eq(fractions.back(), 1.0, "ends at 1.0")
	for i: int in range(1, fractions.size()):
		assert_true(fractions[i] >= fractions[i - 1], "increasing at %d" % i)
	assert_gt(fractions.size(), 6, "several steps (islands one by one)")
	assert_eq(checks, [] as Array[String])
	assert_true((w.get("seabed_mesh") as SeabedMesh).is_built() or w.get("region") == null)
	assert_eq(LoadingScreen.tip_keys().size(), 20, "20 tips")
	assert_ne(LoadingScreen.random_tip(), "")
	assert_eq(LoadingScreen.region_name(save, {}), "Calder Islands")
	w.set_physics_process(false)
	w.queue_free()
	await wait_process_frames(1)


static func _save_sim_time(d: Dictionary) -> float:
	return float(((d["systems"] as Dictionary)["clock"] as Dictionary)["sim_time"])


static func _save_pos(d: Dictionary) -> Vector2:
	var ph: Dictionary = (d["systems"] as Dictionary)["physics"]
	return Vector2(float(ph["x"]), float(ph["z"]))
