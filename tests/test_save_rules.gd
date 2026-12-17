extends GutTest
## Issue #57: SaveRules.can_save refuses docking, sail handling, passage mode, a Learn lesson,
## auto-anchoring and GROUNDED, each with its text; allows docked, anchored and sailing. The
## pause menu's Save item follows it.

const WORLD_SCENE: String = "res://world/world.tscn"
const PALM: StringName = &"palm_cay_dock"

var _world: Node
var _boat: PlayerBoat
var _fresh: Dictionary  # the World as built: each test starts from it
var _mode: StringName
var _clock: Dictionary


## One World for the file (#130); before_each restores it as built.
func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_set_globals()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_boat = _world.call("boat")
	_fresh = SimSnapshot.capture(_world)


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	_set_globals()
	SimSnapshot.restore(_world, _fresh)


func after_each() -> void:
	InputRouter.reset()
	Game.pending_load = {}


func _set_globals() -> void:
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)


func _run(s: float) -> void:
	SimRunner.new(_world).run_for(s)


func test_sailing_allowed() -> void:
	_run(1.0)
	assert_eq(SaveRules.can_save(_world), "")


## can_save returns the first rule that fails, so each case restores its own state; the
## auto-anchoring case runs last.
func test_can_save_text_for_each_state() -> void:
	Game.mode = &"learn"
	assert_eq(SaveRules.can_save(_world), "No saving during a lesson", "in a lesson")
	Game.mode = &"cruise"
	var p: Passage = _world.get("passage")  # #80: the World's own Passage
	p.active = true
	assert_eq(SaveRules.can_save(_world), "Not during a passage", "during a passage")
	p.active = false
	_boat.anchor.state = Anchor.State.DROPPING
	assert_eq(SaveRules.can_save(_world), "Not while anchoring", "the anchor going down")
	_boat.anchor.state = Anchor.State.SET
	assert_eq(SaveRules.can_save(_world), "", "anchored: allowed")
	_boat.anchor.state = Anchor.State.UP
	var g: Grounding = _world.get("grounding")
	g.state = Grounding.State.GROUNDED
	assert_eq(SaveRules.can_save(_world), "Not while aground", "aground")
	g.state = Grounding.State.AFLOAT
	var ap: Autopilot = _boat.autopilot
	if not ap.enabled:
		ap.toggle()
	ap.phase = Autopilot.Phase.ANCHORING
	assert_eq(SaveRules.can_save(_world), "Not while anchoring", "auto-anchoring")


func test_refused_while_docking_allowed_docked() -> void:
	var seq: DockingSequence = _world.get("docking")
	var d: DockData = seq.dock_by_id(PALM)
	_boat.physics.pos = DockPath.approach_point(d)
	seq.start_docking(d, seq.best_berth(d))
	assert_true(seq.is_busy())
	assert_eq(SaveRules.can_save(_world), "Not while docking")
	seq.dock_now(d, seq.best_berth(d))
	_run(60.0)  # the crew stows the sails
	assert_true(seq.is_docked())
	assert_eq(SaveRules.can_save(_world), "", "docked")


func test_refused_while_reefing() -> void:
	_boat.controls.cmd_reef_in()
	assert_eq(_boat.controls.main_state, BoatControls.MainState.REEFING)
	assert_eq(SaveRules.can_save(_world), "Not while handling sails")


func test_refused_while_furling() -> void:
	_boat.controls.cmd_furl_all()
	_run(0.5)
	assert_eq(SaveRules.can_save(_world), "Not while handling sails")


func test_pause_menu_items() -> void:
	assert_true(PauseMenu.is_registered(&"save"))
	assert_true(PauseMenu.is_registered(&"load"))
	var item: Dictionary = PauseMenu._registry[&"save"]
	assert_eq(int(item["order"]), 20)
	assert_eq(int((PauseMenu._registry[&"load"] as Dictionary)["order"]), 21)
	assert_true((item["enabled"] as Callable).call(), "sailing: Save enabled")
	_boat.controls.cmd_reef_in()
	assert_false((item["enabled"] as Callable).call(), "reefing: greyed")
	assert_eq((item["disabled_reason"] as Callable).call(), "Not while handling sails")


## Issue #78: Save writes a slot (SaveItems, the slot screen's choice), Load reads it back and
## starts the loading screen with it.
func test_save_items_write_and_load_a_slot() -> void:
	var old_dir: String = SaveSlots.dir
	SaveSlots.dir = "user://test_saves/rules_slots/"
	for f: String in ["slot2.json", "slot2.json.bak"]:
		DirAccess.remove_absolute(SaveSlots.dir + f)
	var items: SaveItems = _world.get("save_items")
	var scenes: Array[String] = []
	items.change_scene = func(p: String) -> void: scenes.append(p)
	assert_eq(items.save_now(&"slot2"), OK)
	var region: RegionData = _world.get("region")
	assert_eq(str(SaveSlots.load_dict(&"slot2")["region"]), String(region.id))
	items.load_slot(&"slot2")
	assert_eq(scenes, [LoadingScreen.SCENE_PATH] as Array[String])
	assert_eq(str(Game.pending_load.get("region", "")), String(region.id))
	Game.pending_load = {}
	SaveSlots.dir = old_dir
