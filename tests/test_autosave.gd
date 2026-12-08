extends GutTest
## Ticket 53: autosave to the `auto` slot. Docking and anchor SET trigger one each; 15 min of sim
## time triggers one; a trigger while SaveRules refuses (docking) is retried every second and
## lands once the boat is docked; none in Learn or the attract scene; quitting writes one.

const WORLD_SCENE: String = "res://world/world.tscn"
const DIR: String = "user://test_saves/autosave/"

var _old_dir: String
var _clock: Dictionary
var _mode: StringName
var _world: Node
var _auto: Autosave


func before_all() -> void:
	_old_dir = SaveSlots.dir
	SaveSlots.dir = DIR


func after_all() -> void:
	_clear()
	SaveSlots.dir = _old_dir


func before_each() -> void:
	_clear()
	_clock = Clock.to_dict()
	_mode = Game.mode
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	_world.set("force_game_start", true)  # the player's game: it autosaves
	add_child(_world)
	_world.set_physics_process(false)
	_auto = _world.get("autosave")


func after_each() -> void:
	if is_instance_valid(_world):
		_world.free()
	Clock.from_dict(_clock)
	Game.mode = _mode
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false


func _clear() -> void:
	for ext: String in [".json", ".json.bak", ".json.tmp", ".png"]:
		DirAccess.remove_absolute(DIR + "auto" + ext)


func test_world_has_an_autosave() -> void:
	assert_not_null(_auto)
	assert_false(get_tree().is_auto_accept_quit(), "the quit waits for the autosave")


func test_docking_triggers_one_autosave() -> void:
	Events.docked.emit(&"palm_cay_dock")
	_auto.poll(0.0)
	assert_eq(_auto.saves, 1)
	_auto.poll(5.0)
	assert_eq(_auto.saves, 1, "once")
	assert_true(FileAccess.file_exists(DIR + "auto.json"))
	assert_false(SaveSlots.load_dict(&"auto").has("error"))


func test_anchor_set_triggers_one() -> void:
	Events.anchor_state_changed.emit(Anchor.State.DROPPING)
	_auto.poll(0.0)
	assert_eq(_auto.saves, 0, "dropping: not yet")
	Events.anchor_state_changed.emit(Anchor.State.SET)
	_auto.poll(0.0)
	assert_eq(_auto.saves, 1)


func test_fifteen_minutes_of_play_triggers_one() -> void:
	for i: int in 14:
		_auto.tick(60.0)
	_auto.poll(0.0)
	assert_eq(_auto.saves, 0, "14 min: none")
	_auto.tick(60.0)
	_auto.poll(0.0)
	assert_eq(_auto.saves, 1, "15 min")
	assert_eq(_auto.reason, &"timer")


func test_sim_steps_count_toward_the_timer_but_not_while_paused() -> void:
	Clock.paused = true
	(_world as Node).call("sim_step", 1.0)
	assert_eq(_auto.since_s, 0.0, "paused: no play time")
	Clock.paused = false
	(_world as Node).call("sim_step", 1.0 / 60.0)
	assert_almost_eq(_auto.since_s, 1.0 / 60.0, 1e-9)


func test_busy_trigger_is_retried_and_lands_when_docked() -> void:
	var docking: DockingSequence = _world.get("docking")
	docking.state = DockingSequence.State.APPROACHING
	Events.docked.emit(&"palm_cay_dock")
	_auto.poll(0.0)
	assert_eq(_auto.saves, 0, "refused while docking")
	assert_true(_auto.due)
	docking.state = DockingSequence.State.DOCKED
	_auto.poll(0.5)
	assert_eq(_auto.saves, 0, "retries every 1 s")
	_auto.poll(0.5)
	assert_eq(_auto.saves, 1, "lands once docked")
	assert_false(_auto.due)
	docking.state = DockingSequence.State.NONE


func test_none_in_learn_or_attract() -> void:
	Game.mode = &"learn"
	Events.docked.emit(&"palm_cay_dock")
	_auto.poll(0.0)
	assert_eq(_auto.saves, 0, "Learn: none")
	Game.mode = &"cruise"
	_world.set("attract", true)
	Events.anchor_state_changed.emit(Anchor.State.SET)
	_auto.poll(0.0)
	assert_eq(_auto.saves, 0, "attract: none")
	_world.set("attract", false)
	assert_false(Autosave.applies(null))


func test_quitting_writes_one() -> void:
	await _auto.before_quit()
	assert_eq(_auto.saves, 1, "quit to the main menu")
	var quits: Array[int] = []
	_auto.quit_game = func() -> void: quits.append(1)
	await _auto._quit_to_desktop()
	assert_eq(_auto.saves, 2, "quit to the desktop")
	assert_eq(quits.size(), 1)
	var pm: PauseMenu = _world.call("pause_menu")
	assert_true(pm.before_quit.is_valid(), "Quit to main menu awaits the autosave")


func test_focus_loss_saves() -> void:
	_auto.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_eq(_auto.saves, 1, "focus loss (Deck suspend) saves at once")
