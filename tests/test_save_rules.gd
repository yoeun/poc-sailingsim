extends GutTest
## Ticket 25: SaveRules.can_save refuses docking, sail handling, passage mode, a Learn lesson,
## auto-anchoring and GROUNDED, each with its text; allows docked, anchored and sailing. The
## pause menu's Save item follows it.

const WORLD_SCENE: String = "res://world/world.tscn"
const PALM: StringName = &"palm_cay_dock"


class FakePassage:
	var active: bool = true


var _world: Node
var _boat: PlayerBoat
var _mode: StringName
var _clock: Dictionary


func before_each() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_boat = _world.call("boat")


func after_each() -> void:
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func _run(s: float) -> void:
	SimRunner.new(_world).run_for(s)


func test_sailing_allowed() -> void:
	_run(1.0)
	assert_eq(SaveRules.can_save(_world), "")


func test_refused_in_a_lesson() -> void:
	Game.mode = &"learn"
	assert_eq(SaveRules.can_save(_world), "No saving during a lesson")


func test_refused_during_a_passage() -> void:
	_world.set("passage", FakePassage.new())
	assert_eq(SaveRules.can_save(_world), "Not during a passage")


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


func test_refused_while_auto_anchoring() -> void:
	var ap: Autopilot = _boat.autopilot
	if not ap.enabled:
		ap.toggle()
	ap.phase = Autopilot.Phase.ANCHORING
	assert_eq(SaveRules.can_save(_world), "Not while anchoring")


func test_refused_while_the_anchor_goes_down() -> void:
	_boat.anchor.state = Anchor.State.DROPPING
	assert_eq(SaveRules.can_save(_world), "Not while anchoring")


func test_allowed_anchored() -> void:
	_boat.anchor.state = Anchor.State.SET
	assert_eq(SaveRules.can_save(_world), "")


func test_refused_aground() -> void:
	var g: Grounding = _world.get("grounding")
	g.state = Grounding.State.GROUNDED
	assert_eq(SaveRules.can_save(_world), "Not while aground")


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


## Save writes the quick slot, Load reads it back into a new World scene.
func test_quick_save_writes_the_file() -> void:
	var qs: QuickSave = _world.get("quick_save")
	qs.path = "user://test_saves/quick.json"
	if FileAccess.file_exists(qs.path):
		DirAccess.remove_absolute(qs.path)
	assert_eq(qs.load_error(), "missing")
	assert_eq(qs.save_now(), OK)
	assert_eq(qs.load_error(), "")
	var region: RegionData = _world.get("region")
	assert_eq(str(SaveGame.read(qs.path)["region"]), String(region.id))
