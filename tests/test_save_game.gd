extends GutTest
## Issue #57: the save format. A World in the default region (seed "1234", Rain, a squall on its way) saved
## after 5 min of auto-sail toward Palm Cay continues exactly the same in a fresh World loaded
## from the save; a file round trip loses nothing; economy, docked and anchored states come back;
## old, new and damaged files are refused; enums are saved as names.

const WORLD_SCENE: String = "res://world/world.tscn"
const PALM: StringName = &"palm_cay_dock"
const PAST_PALM := Vector2(3000.0, -2400.0)  # open sea past Palm Cay (_sailing_world)
const FIXTURES: String = "res://tests/fixtures/saves/"
const TMP_DIR: String = "user://test_saves/"
const ROW_TICKS: int = 6  # a telemetry row every 0.1 s

var _worlds: Array[Node] = []
var _mode: StringName
var _seed: String
var _clock: Dictionary


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	Game.pending_load = {}
	# Statics other tests leave behind (test_marine_life sets them) are saved too, and a pow()-made
	# double comes back one ulp off from a JSON file: start from the exact defaults.
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)


func after_each() -> void:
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


## A World in the default region; with a save, the save is loaded into it (Game.pending_load).
func _world(save: Dictionary = {}, varied: bool = false) -> Node:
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
	w.set("varied_wind", varied)
	add_child(w)
	w.set_physics_process(false)
	_worlds.append(w)
	return w


func _drop(w: Node) -> void:
	_worlds.erase(w)
	w.free()


func _boat(w: Node) -> PlayerBoat:
	return w.call("boat")


## Rain (gusty, squalls), a squall cell upwind, auto-sail toward the open sea past Palm Cay
## (#114: Palm Cay's dock is now close enough to reach, and dock at, inside the run).


func _sailing_world() -> Node:
	var w: Node = _world()
	var wx: Weather = w.get("weather")
	wx.set_kind_now(&"rain")
	(w.get("squalls") as Squalls).spawn_now(1500.0, 200.0)
	var ap: Autopilot = _boat(w).autopilot
	if not ap.enabled:
		ap.toggle()
	ap.set_destination(PAST_PALM, &"point")
	return w


## Every 0.1 s: position, wind at the boat, weather kind, squall cells.
func _record(w: Node, seconds: float) -> Array[String]:
	var rows: Array[String] = []
	var runner := SimRunner.new(w)
	var wx: Weather = w.get("weather")
	var sq: Squalls = w.get("squalls")
	var bp: BoatPhysics = _boat(w).physics
	var n: int = roundi(seconds / SimRunner.DT / ROW_TICKS)
	for i in n:
		runner.run_for(SimRunner.DT * ROW_TICKS)
		var sf: Vector2 = Wind.main.speed_from_at(bp.pos)
		var cells: Array = sq.cells.map(func(c: SquallCell) -> Dictionary: return c.to_dict())
		rows.append(
			var_to_str([Clock.sim_time, bp.pos, bp.heading, sf, String(wx.target.id), cells])
		)
	return rows


## JSON text of a capture without the wall-clock field (to compare two captures).
static func _norm(d: Dictionary) -> String:
	var c: Dictionary = d.duplicate(true)
	c.erase("saved_at_unix")
	return JSON.stringify(JSON.parse_string(JSON.stringify(c, "", false, true)), "", false, true)


func test_exact_continuation() -> void:
	var w1: Node = _sailing_world()
	SimRunner.new(w1).run_for(300.0)
	var save: Dictionary = SaveGame.capture(w1)
	assert_gt((w1.get("squalls") as Squalls).cells.size(), 0, "a squall cell is about")
	var a: Array[String] = _record(w1, 600.0)
	var end_a: Vector2 = _boat(w1).physics.pos
	_drop(w1)
	var w2: Node = _world(save)
	var b: Array[String] = _record(w2, 600.0)
	var end_b: Vector2 = _boat(w2).physics.pos
	assert_eq(b.size(), a.size())
	var first: int = -1
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			first = i
			break
	assert_eq(first, -1, "every 0.1 s row equal (first difference shown)")
	if first >= 0:
		gut.p("A: " + a[first])
		gut.p("B: " + b[first])
	assert_lt(end_a.distance_to(end_b), 0.01, "ends within 1 cm")
	gut.p("moved %.0f m in 10 min" % end_a.distance_to(_pos_at(a, 0)))


static func _pos_at(rows: Array[String], i: int) -> Vector2:
	return (str_to_var(rows[i]) as Array)[1]


func test_round_trip_through_a_file() -> void:
	var w1: Node = _sailing_world()
	SimRunner.new(w1).run_for(120.0)
	var save: Dictionary = SaveGame.capture(w1)
	var path: String = TMP_DIR + "round_trip.json"
	assert_eq(SaveGame.write(path, save), OK)
	_drop(w1)
	var from_file: Dictionary = SaveGame.read(path)
	assert_false(from_file.has("error"), "reads back")
	var w2: Node = _world(save)
	assert_eq(_norm(SaveGame.capture(w2)), _norm(save), "in-memory load captures the same")
	SimRunner.new(w2).run_for(60.0)
	var mem: BoatPhysics = _boat(w2).physics
	var mem_pos: Vector2 = mem.pos
	var mem_heading: float = mem.heading
	_drop(w2)
	var w3: Node = _world(from_file)
	assert_eq(_norm(SaveGame.capture(w3)), _norm(save), "file load captures the same")
	SimRunner.new(w3).run_for(60.0)
	var bp: BoatPhysics = _boat(w3).physics
	assert_eq(bp.pos, mem_pos, "same position as the in-memory load")
	assert_eq(bp.heading, mem_heading)


func test_economy_restored() -> void:
	var w1: Node = _world()
	var econ: Economy = w1.get("economy")
	var seq: DockingSequence = w1.get("docking")
	var d: DockData = seq.dock_by_id(PALM)
	seq.dock_now(d, seq.best_berth(d))
	econ.money = 1234.5
	var offers: Array = econ.offers_at(PALM)
	assert_gt(offers.size(), 0, "Palm Cay has offers")
	var why: String = econ.accept(offers[0])
	assert_eq(why, "", "contract accepted")
	for g: Good in econ.goods.values():
		if g.spoil_game_h > 0.0 and not g.contract_only:
			econ.add_lot(g.id, 2)  # perishable: a spoil timer
			break
	SimRunner.new(w1).run_for(30.0)
	var before: Dictionary = econ.to_dict()
	var before_mass: float = _boat(w1).physics.cargo_mass_kg
	var save: Dictionary = SaveGame.capture(w1)
	_drop(w1)
	var w2: Node = _world(save)
	var e2: Economy = w2.get("economy")
	assert_eq(_norm(e2.to_dict()), _norm(before), "money, lots, contracts and markets equal")
	assert_almost_eq(e2.money, before["money"], 1e-9)
	assert_eq(e2.active.size(), 1, "the contract")
	assert_gt(e2.cargo.size(), 0, "the cargo lots")
	assert_eq(_boat(w2).physics.cargo_mass_kg, float(before_mass), "cargo mass")


func test_docked_loads_docked() -> void:
	var w1: Node = _world()
	var seq: DockingSequence = w1.get("docking")
	var d: DockData = seq.dock_by_id(PALM)
	var berth: int = seq.best_berth(d)
	seq.dock_now(d, berth)
	SimRunner.new(w1).run_for(60.0)  # the crew stows the sails
	var pos: Vector2 = _boat(w1).physics.pos
	var save: Dictionary = SaveGame.capture(w1)
	_drop(w1)
	var w2: Node = _world(save)
	var s2: DockingSequence = w2.get("docking")
	assert_eq(s2.state, DockingSequence.State.DOCKED)
	assert_eq(s2.dock_id, PALM)
	assert_eq(s2.berth_index, berth)
	assert_true(_boat(w2).physics.sleeping, "physics asleep")
	assert_eq(_boat(w2).physics.pos, pos)
	SimRunner.new(w2).run_for(5.0)
	assert_eq(_boat(w2).physics.pos, pos, "stays at the berth")
	assert_eq(SaveRules.can_save(w2), "", "docked: saving allowed")


func test_anchored_loads_anchored() -> void:
	var w1: Node = _world()
	var bp: BoatPhysics = _boat(w1).physics
	var a: Anchor = _boat(w1).anchor
	var spot: Vector2 = bp.pos + Vector2(0.0, -25.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return 6.0
	(
		a
		. from_dict(
			{
				"state": Anchor.State.SET,
				"anchor_x": spot.x,
				"anchor_z": spot.y,
				"rode_out": 30.0,
				"rode_target": 30.0,
				"depth": 6.0,
			}
		)
	)
	SimRunner.new(w1).run_for(20.0)
	var save: Dictionary = SaveGame.capture(w1)
	var rode: float = a.rode_out
	_drop(w1)
	var w2: Node = _world(save)
	var a2: Anchor = _boat(w2).anchor
	Seabed.depth_override = Callable()
	assert_eq(a2.state, Anchor.State.SET)
	assert_eq(a2.anchor_pos, spot)
	assert_eq(a2.rode_out, rode, "same rode out")
	assert_eq((save["systems"]["anchor"] as Dictionary)["state"], "SET", "saved as a name")


func test_versions() -> void:
	var w: Node = _world()
	var save: Dictionary = SaveGame.capture(w)
	assert_eq(SaveGame.check_version(save), "")
	var old: Dictionary = save.duplicate(true)
	old["save_version"] = 0
	SaveGame.write(TMP_DIR + "v0.json", old)
	assert_eq(SaveGame.read(TMP_DIR + "v0.json").get("error"), "older")
	var new: Dictionary = save.duplicate(true)
	new["save_version"] = SaveGame.SAVE_VERSION + 1
	SaveGame.write(TMP_DIR + "newer.json", new)
	assert_eq(SaveGame.read(TMP_DIR + "newer.json").get("error"), "newer")
	var f := FileAccess.open(TMP_DIR + "garbage.json", FileAccess.WRITE)
	f.store_string("{ this is not a save ]")
	f.close()
	assert_eq(SaveGame.read(TMP_DIR + "garbage.json").get("error"), "corrupt")
	assert_eq(SaveGame.read(TMP_DIR + "nothing_here.json").get("error"), "missing")
	assert_eq(SaveGame.error_text("older"), "Made with an older build")
	assert_eq(SaveGame.error_text("newer"), "Made with a newer build")


## The committed fixtures load (written once by this test when missing).
func test_fixtures_load() -> void:
	_ensure_fixtures()
	var docked: Dictionary = SaveGame.read(FIXTURES + "v2_docked.json")
	assert_false(docked.has("error"), "v2_docked.json reads")
	var w1: Node = _world(docked)
	assert_eq((w1.get("docking") as DockingSequence).state, DockingSequence.State.DOCKED)
	_drop(w1)
	var sailing: Dictionary = SaveGame.read(FIXTURES + "v2_sailing.json")
	assert_false(sailing.has("error"), "v2_sailing.json reads")
	var w2: Node = _world(sailing)
	assert_true(_boat(w2).autopilot.enabled, "auto-sail on")
	assert_gt(_boat(w2).physics.stw, 0.5, "under way")
	SimRunner.new(w2).run_for(10.0)
	assert_gt(_boat(w2).physics.stw, 0.5, "still sailing")
	for v: String in ["v4_docked.json", "v4_sailing.json"]:
		var cur: Dictionary = SaveGame.read(FIXTURES + v)
		assert_false(cur.has("error"), v + " reads")
		assert_eq(int(cur.get("layout", 0)), 2, v + " is in layout 2")


func _ensure_fixtures() -> void:
	var dir: String = ProjectSettings.globalize_path(FIXTURES)
	DirAccess.make_dir_recursive_absolute(dir)
	# v2: #110's; v4: #114's (layout 2). The v2 and v3 files were made in layout 1.
	for v: String in ["v2", "v4"]:
		if v == "v2" or SaveGame.SAVE_VERSION == 4:
			_ensure_pair(v)


func _ensure_pair(v: String) -> void:
	if not FileAccess.file_exists(FIXTURES + v + "_docked.json"):
		var w: Node = _world()
		var seq: DockingSequence = w.get("docking")
		var d: DockData = seq.dock_by_id(PALM)
		seq.dock_now(d, seq.best_berth(d))
		SimRunner.new(w).run_for(60.0)
		assert_eq(SaveRules.can_save(w), "", "a save the game allows")
		SaveGame.write(FIXTURES + v + "_docked.json", SaveGame.capture(w))
		_drop(w)
	if not FileAccess.file_exists(FIXTURES + v + "_sailing.json"):
		var w: Node = _sailing_world()
		SimRunner.new(w).run_for(120.0)
		assert_eq(SaveRules.can_save(w), "", "a save the game allows")
		SaveGame.write(FIXTURES + v + "_sailing.json", SaveGame.capture(w))
		_drop(w)


## No system's dict stores an enum as an int: every key that holds one of the system's enum
## variables (also in its "exact" block) is a name.
func test_enums_saved_as_names() -> void:
	var w: Node = _sailing_world()
	SimRunner.new(w).run_for(5.0)
	var save: Dictionary = SaveGame.capture(w)
	var checked: int = 0
	for name: StringName in SaveGame.registered():
		var o: Object = SaveGame.system(name)
		var d: Dictionary = save["systems"][String(name)]
		var props: Dictionary = SaveVars.enum_props(o)
		var blocks: Array[Dictionary] = [d]
		if d.has("exact"):
			blocks.append(d["exact"])
		for block: Dictionary in blocks:
			for key: String in block:
				if props.has(key) or props.has("_" + key):
					checked += 1
					assert_typeof(block[key], TYPE_STRING, "%s.%s is a name" % [name, key])
	assert_gt(checked, 8, "enum fields found")


func test_registry_order() -> void:
	_world()
	var want: Array[StringName] = [
		&"clock",
		&"wind",
		&"waves",
		&"weather",
		&"squalls",
		&"economy",
		&"physics",
		&"controls",
		&"motor",
		&"anchor",
		&"autopilot",
		&"grounding",
		&"hull",
		&"systems",
		&"emergencies",
		&"docking",
		&"track",
		&"plot",
		&"tow",
		&"contact",
		&"ai_boats",
	]
	assert_eq(SaveGame.registered(), want)


## A save made on a mooring loads on the same ball, lying to its pendant (anchor light on).
func test_moored_loads_moored() -> void:
	var w1: Node = _world()
	var seq: DockingSequence = w1.get("docking")
	var ball: MarkData = null
	for b: MarkData in seq.pickup.balls:
		if ball == null:
			ball = b
	assert_not_null(ball, "a mooring ball")
	var bp: BoatPhysics = _boat(w1).physics
	bp.pos = ball.position - DockPath.heading_vec(Wind.main.base_from) * 21.0
	bp.heading = DockPath.bearing(bp.pos, ball.position)
	_boat(w1).controls.cmd_lower_main(50.0)
	_boat(w1).controls.cmd_furl_all()
	bp.jib_furl = 0.0
	seq.start_mooring(ball)
	var moored: bool = SimRunner.new(w1).run_until(
		func() -> bool: return seq.state == DockingSequence.State.MOORED, 120.0
	)
	assert_true(moored, "moored")
	SimRunner.new(w1).run_for(30.0)
	assert_eq(SaveRules.can_save(w1), "", "moored: saving allowed")
	var save: Dictionary = SaveGame.capture(w1)
	var a: Array[String] = _record(w1, 30.0)
	_drop(w1)
	var w2: Node = _world(save)
	var s2: DockingSequence = w2.get("docking")
	assert_eq(s2.state, DockingSequence.State.MOORED)
	assert_eq(s2.dock_id, ball.id)
	assert_true(_boat(w2).nav_lights.moored, "anchor light")
	var b: Array[String] = _record(w2, 30.0)
	assert_eq(b, a, "lies to the pendant exactly as before")


func _step_wind(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		Wind.main.step(1.0 / 60.0)


func _wind_samples() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in 5:
		out.append(Wind.main.velocity_at(Vector2(700.0 * i - 1400.0, 450.0 - 300.0 * i)))
	return out


## #120: a save from before the varied wind (v4) gets a pattern of the weather's kind and swirls
## in the saved wind. Saved again mid-fade (Rain to Cloudy, 2 minutes in) and loaded, the wind
## then blows the same at five points 10 minutes on. The World runs about a second; the wind alone
## is stepped after that (the same wind, a fraction of the cost).
func test_varied_wind_loads_the_same() -> void:
	var old: Dictionary = SaveGame.read(FIXTURES + "v4_sailing.json")
	assert_eq(int(old["save_version"]), SaveGame.SAVE_VERSION, "v4 reads through the migrations")
	assert_false((old["systems"]["wind"] as Dictionary).has("pattern"), "an old save")
	var w1: Node = _world(old, true)
	var wx: Weather = w1.get("weather")
	assert_not_null(Wind.main.pattern)
	assert_eq(Wind.main.pattern.kind(), wx.target.id, "the weather's kind decides")
	var flow: IslandFlow = w1.get("island_flow")
	assert_eq(flow.swirl_from(), Wind.main.base_from, "the swirls start in the saved wind")
	wx.locked = true
	wx.set_kind_now(&"rain")
	SimRunner.new(w1).run_for(1.0)
	_step_wind(30.0)
	wx.set_kind(&"cloudy")
	_step_wind(120.0)
	assert_true(Wind.main.pattern.fading(), "saved mid-fade")
	var save: Dictionary = SaveGame.capture(w1)
	save = JSON.parse_string(JSON.stringify(save, "", false, true))  # through a file's text
	_step_wind(600.0)
	var a: Array[Vector2] = _wind_samples()
	_drop(w1)
	_world(save, true)
	_step_wind(600.0)
	assert_eq(_wind_samples(), a, "the wind at five points is the same after 10 more minutes")
