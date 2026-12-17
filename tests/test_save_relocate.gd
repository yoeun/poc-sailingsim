extends GutTest
## Issue #114: saves made before the islands moved closer load in the new layout: on their
## berth, on their anchor, at the mapped point, or in safe water nearby with SAVE_RELOCATED; the
## upgrader chain reads every committed fixture; a current save loads unchanged.

const WORLD_SCENE: String = "res://world/world.tscn"
const FIXTURES: String = "res://tests/fixtures/saves/"
const TMP_DIR: String = "user://test_saves_relocate/"

var _worlds: Array[Node] = []
var _mode: StringName
var _seed: String
var _clock: Dictionary
var _messages: Array[String] = []


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	Game.pending_load = {}
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	for w: Node in _worlds:
		if is_instance_valid(w):
			w.free()
	_worlds.clear()
	InputRouter.reset()
	Game.pending_load = {}
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.paused = false


func _on_message(text: String, _kind: StringName = &"info") -> void:
	_messages.append(text)


func _relocated_shown() -> bool:
	return _messages.has(tr("SAVE_RELOCATED"))


## A World with the save loaded (its region comes from the save).
## ai_traffic: the World spawns its AI fleet (a test World is not launched as the game).
func _world(save: Dictionary, ai_traffic: bool = false) -> Node:
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	if save.is_empty():
		Clock.set_start(1, 10.0)
	Game.pending_load = save
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.default_path())
	w.set("ai_traffic", ai_traffic)
	add_child(w)
	w.set_physics_process(false)
	_worlds.append(w)
	return w


func _read(name: String) -> Dictionary:
	var d: Dictionary = SaveGame.read(FIXTURES + name)
	assert_false(d.has("error"), "%s reads: %s" % [name, d.get("error", "")])
	return d


func _boat(w: Node) -> PlayerBoat:
	return w.call("boat")


func _old_pos(d: Dictionary) -> Vector2:
	var ph: Dictionary = d["systems"]["physics"]
	return Vector2(float(ph["x"]), float(ph["z"]))


func _map(w: Node, p: Vector2) -> Vector2:
	return LayoutMap.for_region(w.get("region") as RegionData, 1).map_point(p)


func test_docked_at_palm_cay_loads_on_its_berth() -> void:
	var d: Dictionary = _read("v2_docked.json")
	var w: Node = _world(d)
	var seq: DockingSequence = w.get("docking")
	assert_eq(seq.state, DockingSequence.State.DOCKED)
	assert_eq(seq.dock_id, &"palm_cay_dock")
	var b: Transform3D = seq.dock_by_id(&"palm_cay_dock").berths[seq.berth_index]
	assert_lt(
		_boat(w).physics.pos.distance_to(Vector2(b.origin.x, b.origin.z)), 0.01, "on the berth"
	)
	assert_gt(_old_pos(d).distance_to(_boat(w).physics.pos), 500.0, "Palm Cay moved")
	assert_true(_relocated_shown(), "SAVE_RELOCATED")


func test_anchored_at_palm_cay_lee_keeps_its_anchor() -> void:
	var d: Dictionary = _read("v3_old_anchored.json")
	var w: Node = _world(d)
	var a: Anchor = _boat(w).anchor
	var lee: Vector2 = (w.get("region") as RegionData).anchorage(&"palm_cay_lee").position
	var old_a := Vector2(
		float(d["systems"]["anchor"]["anchor_x"]), float(d["systems"]["anchor"]["anchor_z"])
	)
	assert_eq(a.state, Anchor.State.SET, "still anchored")
	assert_lt(a.anchor_pos.distance_to(_map(w, old_a)), 0.01, "the anchor mapped")
	assert_lt(a.anchor_pos.distance_to(lee), 60.0, "in the new Palm Cay lee")
	SimRunner.new(w).run_for(60.0)
	assert_eq(a.state, Anchor.State.SET, "holding")
	assert_false(a.dragging, "not dragging")
	assert_lt(_boat(w).physics.pos.distance_to(a.anchor_pos), a.rode_out + 10.0, "lying to it")


func test_mid_leg_loads_at_the_mapped_point() -> void:
	var d: Dictionary = _read("v3_old_midleg.json")
	var w: Node = _world(d)
	var want: Vector2 = _map(w, _old_pos(d))
	assert_lt(_boat(w).physics.pos.distance_to(want), 0.01, "the mapped point")
	assert_true(_boat(w).autopilot.enabled, "auto-sail on")
	assert_eq(_boat(w).autopilot.destination_id, &"palm_cay_dock", "same destination")
	assert_gt(_boat(w).physics.stw, 0.5, "under way")


func test_shore_save_moves_to_safe_water() -> void:
	var d: Dictionary = _read("v3_old_ashby_shore.json")
	var w: Node = _world(d)
	var want: Vector2 = _map(w, _old_pos(d))
	var draft: float = _boat(w).physics.cfg.draft_m
	assert_false(SaveRelocate.safe_at(want, draft), "the mapped point is at Mount Ashby's shore")
	var p: Vector2 = _boat(w).physics.pos
	assert_lt(p.distance_to(want), 1000.0, "within 1 km")
	assert_true(SaveRelocate.safe_at(p, draft), "in safe water")
	assert_true(_relocated_shown(), "SAVE_RELOCATED")
	var g: Grounding = SaveGame.system(&"grounding") as Grounding
	var grounded: bool = false
	var runner := SimRunner.new(w)
	for i: int in 60:
		runner.run_for(1.0)
		grounded = grounded or g.is_grounded()
	assert_false(grounded, "no grounding in 60 s")


func test_cedar_pass_save_loads_in_the_pass() -> void:
	var d: Dictionary = _read("v3_old_cedar_pass.json")
	var w: Node = _world(d)
	var r: RegionData = w.get("region") as RegionData
	assert_eq(r.id, &"northwest")
	var jet: Vector2 = r.current_passes[0]["centre"]
	assert_lt(_boat(w).physics.pos.distance_to(jet), 150.0, "in Cedar Pass")
	assert_lt(_boat(w).physics.pos.distance_to(_map(w, _old_pos(d))), 0.01, "the mapped point")


## Every committed fixture reads through the upgrader chain to SAVE_VERSION; an old one carries
## layout 1 and relocates. No chain: "older"; from the future: "newer".
func test_upgrader_chain() -> void:
	var names: PackedStringArray = DirAccess.get_files_at(FIXTURES)
	var n: int = 0
	for f: String in names:
		if not f.ends_with(".json"):
			continue
		var d: Dictionary = _read(f)
		if d.has("error"):
			continue
		n += 1
		assert_eq(int(d["save_version"]), SaveGame.SAVE_VERSION, f)
		assert_true(d.has("layout"), f + " has a layout")
		var r: RegionData = RegionLoader.load_region(SaveGame.region_path(d))
		if f.begins_with("v2_") or f.begins_with("v3_"):
			assert_eq(int(d["layout"]), 1, f + " was made in layout 1")
			assert_true(SaveRelocate.needed(d, r), f + " relocates")
		else:
			assert_false(SaveRelocate.needed(d, r), f + " is current")
	assert_gte(n, 6, "the v2, v3 and v4 fixtures")
	var old: Dictionary = _read("v2_sailing.json").duplicate(true)
	old["save_version"] = SaveGame.MIN_READ_VERSION - 1
	SaveGame.write(TMP_DIR + "v1.json", old)
	assert_eq(SaveGame.read(TMP_DIR + "v1.json").get("error"), "older")
	var newer: Dictionary = old.duplicate(true)
	newer["save_version"] = SaveGame.SAVE_VERSION + 1
	SaveGame.write(TMP_DIR + "newer.json", newer)
	assert_eq(SaveGame.read(TMP_DIR + "newer.json").get("error"), "newer")


## A save of the current layout loads unchanged and says nothing.
func test_current_save_loads_unchanged() -> void:
	var w1: Node = _world({})
	var ap: Autopilot = _boat(w1).autopilot
	if not ap.enabled:
		ap.toggle()
	ap.set_destination(
		FullChart.dock_target(&"palm_cay_dock", Vector2.ZERO), &"dock", &"palm_cay_dock"
	)
	SimRunner.new(w1).run_for(60.0)
	var save: Dictionary = SaveGame.capture(w1)
	assert_eq(int(save["layout"]), 2)
	var path: String = TMP_DIR + "current.json"
	SaveGame.write(path, save)
	var pos: Vector2 = _boat(w1).physics.pos
	w1.free()
	_worlds.clear()
	_messages.clear()
	var w2: Node = _world(SaveGame.read(path))
	assert_eq(_boat(w2).physics.pos, pos, "bit-identical position")
	var again: Dictionary = SaveGame.capture(w2)
	assert_eq(_norm(again), _norm(save), "the same capture")
	assert_false(_relocated_shown(), "no message")


## Saved AI boats from the old layout are ignored: the fleet stands as for a new game.
func test_old_ai_boats_ignored() -> void:
	var d: Dictionary = _read("v3_old_midleg.json").duplicate(true)
	var fake: Dictionary = {"x": 9999.0, "z": 9999.0}
	(d["systems"]["ai_boats"] as Dictionary)["boats"] = {"freighter": fake, "motor_1": fake}
	var w: Node = _world(d, true)
	var t: Traffic = w.get("traffic") as Traffic
	assert_gt(t.boats().size(), 0, "the fleet is there")
	for b: AiBoat in t.boats():
		assert_lt(b.pos.length(), 5000.0, "%s not at the saved position" % b.id)
	SimRunner.new(w).run_for(5.0)
	assert_push_error_count(0, "no errors while it runs")
	assert_engine_error_count(0, "no engine errors while it runs")


static func _norm(d: Dictionary) -> String:
	var c: Dictionary = d.duplicate(true)
	c.erase("saved_at_unix")
	return JSON.stringify(JSON.parse_string(JSON.stringify(c, "", false, true)), "", false, true)
