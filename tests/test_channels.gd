extends GutTest
## Issue #67: the marked channels of the Calder Islands (MarkData.channel_id / channel_order),
## red right returning (Channels), the pass check (ChannelChecker: Cruise warning, logbook tick,
## Learn fail), auto-sail's route through the channels (Channels.route_via, AutoChannel) and the
## chart's mark text (MarkInfo).

const DT: float = 0.25
const SPEED: float = 2.5  # m/s along the test paths
const TEST_PROGRESS := "user://test_learn/channels_learn.json"
const CALDER_CHANNELS: Array[StringName] = [
	&"blue_lagoon_pass",
	&"coral_bay_approach",
	&"isla_verde_approach",
	&"palm_cay_approach",
	&"port_calder_entrance",
	&"saltwind_approach",
	&"turtle_reef_pass",
]

var _r: RegionData
var _cfg: BoatConfig
var _progress_saved: String
var _mode_saved: StringName
var _msgs: Array[String] = []
var _free: Array[Node] = []
var _clock: Dictionary


func before_all() -> void:
	_r = RegionLoader.load_region(RegionIndex.default_path())
	_cfg = load("res://data/boats/sloop32_physics.tres") as BoatConfig
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS


func after_all() -> void:
	Wind.main = null
	RegionLoader.clear()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()


func before_each() -> void:
	_clock = Clock.to_dict()
	InputRouter.reset()
	_mode_saved = Game.mode
	Game.mode = &"cruise"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	_msgs.clear()
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)


func after_each() -> void:
	Game.mode = _mode_saved
	Clock.from_dict(_clock)
	Clock.paused = false
	InputRouter.reset()
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)
	for n: Node in _free:
		n.free()
	_free.clear()


func _on_message(text: String, _kind: StringName) -> void:
	_msgs.append(text)


func _checker(mode: StringName = &"logbook", channel: StringName = &"") -> ChannelChecker:
	var c := ChannelChecker.new()
	c.physics = BoatPhysics.new(_cfg)
	c.channel_id = channel
	c.setup(null, {}, mode)
	return c


## Moves the checker's boat along the polyline at SPEED, heading along each leg.
func _drive(c: ChannelChecker, pts: Array[Vector2]) -> void:
	var p: BoatPhysics = c.physics
	p.pos = pts[0]
	p.u = SPEED
	for i: int in range(1, pts.size()):
		var d: Vector2 = pts[i] - p.pos
		p.heading = atan2(d.x, -d.y)
		var n: int = ceili(d.length() / (SPEED * DT))
		var step: Vector2 = d / maxf(1.0, float(n))
		for k: int in n:
			p.pos += step
			c.tick(null, DT)


func _gate(id: StringName, order: int) -> Dictionary:
	for g: Dictionary in Channels.gates(id):
		if int(g["order"]) == order:
			return g
	return {}


## Seaward of the first gate to inside the last, on the centreline.
func _centreline(id: StringName, out_m: float = 250.0) -> Array[Vector2]:
	var g: Array[Dictionary] = Channels.gates(id)
	var a: Dictionary = g[0]
	var b: Dictionary = g[g.size() - 1]
	return [
		(a["centre"] as Vector2) - (a["inward"] as Vector2) * out_m,
		(b["centre"] as Vector2) + (b["inward"] as Vector2) * out_m,
	]


func _mark(id: StringName) -> MarkData:
	for m: MarkData in _r.marks:
		if m.id == id:
			return m
	return null


# --- data ---


func test_calder_channels_and_orders() -> void:
	assert_eq(Channels.ids(), CALDER_CHANNELS)
	for id: StringName in CALDER_CHANNELS:
		var marks: Array[MarkData] = Channels.channel_marks(id)
		var is_pass: bool = String(id).ends_with("_pass")
		assert_eq(marks.size(), 4 if is_pass else 2, "%s: lateral marks" % id)
		for m: MarkData in marks:
			assert_true(Channels.is_lateral(m))
			var even: bool = int(m.label) % 2 == 0
			assert_eq(even, m.kind == MarkData.Kind.RED_NUN, "%s: red even, green odd" % m.id)
			assert_eq(m.channel_order, (int(m.label) + 1) / 2, "%s: pairs from seaward" % m.id)
	for m: MarkData in _r.marks:
		if m.kind != MarkData.Kind.RED_NUN and m.kind != MarkData.Kind.GREEN_CAN:
			assert_eq(m.channel_id, &"", "%s is not lateral" % m.id)


func test_pass_order_runs_from_sea() -> void:
	for id: StringName in [&"blue_lagoon_pass", &"turtle_reef_pass"]:
		var isl: IslandData = _r.island(StringName(String(id).trim_suffix("_pass")))
		var g: Array[Dictionary] = Channels.gates(id)
		var d1: float = (g[0]["centre"] as Vector2).distance_to(isl.position)
		var d2: float = (g[1]["centre"] as Vector2).distance_to(isl.position)
		assert_gt(d1, d2, "%s: order 1 is the outer pair" % id)
		var toward: Vector2 = isl.position - (g[0]["centre"] as Vector2)
		assert_gt((g[0]["inward"] as Vector2).dot(toward.normalized()), 0.9)


func test_correct_side_truth_table() -> void:
	var red := MarkData.new()
	red.kind = MarkData.Kind.RED_NUN
	var green := MarkData.new()
	green.kind = MarkData.Kind.GREEN_CAN
	var safe := MarkData.new()
	safe.kind = MarkData.Kind.SAFE_WATER
	assert_eq(Channels.correct_side(red, true), 1, "red to starboard returning")
	assert_eq(Channels.correct_side(red, false), -1, "red to port leaving")
	assert_eq(Channels.correct_side(green, true), -1, "green to port returning")
	assert_eq(Channels.correct_side(green, false), 1, "green to starboard leaving")
	assert_eq(Channels.correct_side(safe, true), 0, "safe water is not lateral")


func test_pass_side() -> void:
	# Heading north (0): east (+x) is starboard.
	assert_eq(Channels.pass_side(Vector2(10.0, 0.0), Vector2.ZERO, 0.0), 1)
	assert_eq(Channels.pass_side(Vector2(-10.0, 0.0), Vector2.ZERO, 0.0), -1)
	# Heading east (90°): south (+z) is starboard.
	assert_eq(Channels.pass_side(Vector2(0.0, 10.0), Vector2.ZERO, PI / 2.0), 1)
	assert_eq(Channels.pass_side(Vector2(0.0, -10.0), Vector2.ZERO, PI / 2.0), -1)


# --- the pass check ---


func test_entering_and_leaving_blue_lagoon() -> void:
	var c: ChannelChecker = _checker()
	var heard: Array = []
	c.mark_passed.connect(func(m: MarkData, ok: bool) -> void: heard.append([m, ok]))
	var path: Array[Vector2] = _centreline(&"blue_lagoon_pass")
	_drive(c, path)
	assert_eq(heard.size(), 4, "every lateral mark passed going in")
	for h: Array in heard:
		var m: MarkData = h[0]
		assert_true(bool(h[1]), "%s correct going in" % m.id)
		var side: int = 1 if m.kind == MarkData.Kind.RED_NUN else -1
		var rec: Dictionary = c.passes[heard.find(h)]
		assert_true(bool(rec["returning"]))
		assert_eq(side, Channels.correct_side(m, true))
	heard.clear()
	var back: Array[Vector2] = [path[1], path[0]]
	_drive(c, back)
	assert_eq(heard.size(), 4, "every lateral mark passed going out")
	for i: int in heard.size():
		assert_true(bool(heard[i][1]), "%s correct going out" % (heard[i][0] as MarkData).id)
		assert_false(bool(c.passes[4 + i]["returning"]), "leaving")
	assert_eq(c.wrong, 0)
	assert_eq(_msgs.size(), 0, "no warnings")


func test_red_nun_2_to_port_returning_warns() -> void:
	var c: ChannelChecker = _checker()
	var g: Dictionary = _gate(&"blue_lagoon_pass", 1)
	var red: MarkData = _mark(&"blue_lagoon_red_nun_1")
	assert_eq(red.label, "2")
	var inn: Vector2 = g["inward"]
	var acr: Vector2 = g["across"]  # green to red
	# In past the red nun's far side (15 m outside it): red on the boat's port hand.
	var lane: Vector2 = red.position + acr * 15.0
	var path: Array[Vector2] = [lane - inn * 200.0, lane + inn * 20.0]
	_drive(c, path)
	assert_eq(c.wrong, 1, "one wrong pass")
	var wrong: Array = c.passes.filter(func(p: Dictionary) -> bool: return not bool(p["correct"]))
	assert_eq(StringName(wrong[0]["id"]), red.id)
	assert_true(bool(wrong[0]["returning"]))
	assert_eq(_msgs, ["Wrong side of the red nun 2: keep red to starboard when returning"])


func test_no_warning_under_auto_sail() -> void:
	var c: ChannelChecker = _checker()
	var ap := Autopilot.new()
	_free.append(ap)
	ap.enabled = true
	ap.assist_helm = true
	c.autopilot = ap
	var red: MarkData = _mark(&"blue_lagoon_red_nun_1")
	var g: Dictionary = _gate(&"blue_lagoon_pass", 1)
	var lane: Vector2 = red.position + (g["across"] as Vector2) * 15.0
	_drive(c, [lane - (g["inward"] as Vector2) * 200.0, lane + (g["inward"] as Vector2) * 20.0])
	assert_eq(c.wrong, 1, "the pass still counts")
	assert_eq(_msgs.size(), 0, "auto-sail: nothing shown")


func test_logbook_ticks_after_full_run_by_hand() -> void:
	var c: ChannelChecker = _checker()
	_drive(c, _centreline(&"port_calder_entrance", 200.0))
	assert_eq(c.passes.size(), 2)
	assert_eq(c.runs, [&"port_calder_entrance"] as Array[StringName])
	assert_true(LearnProgress.is_ticked(ChannelChecker.SKILL_ID), "logbook ticked")
	assert_eq(c.result, SkillChecker.Result.RUNNING, "Cruise keeps watching")


func test_partial_run_does_not_tick() -> void:
	var c: ChannelChecker = _checker()
	var g: Dictionary = _gate(&"blue_lagoon_pass", 1)
	var inn: Vector2 = g["inward"]
	var c1: Vector2 = g["centre"]
	_drive(c, [c1 - inn * 200.0, c1 + inn * 10.0])  # in past the outer pair, then stop
	assert_eq(c.passes.size(), 2, "the outer pair only")
	assert_eq(c.runs.size(), 0)
	assert_false(LearnProgress.is_ticked(ChannelChecker.SKILL_ID))


func test_no_tick_under_auto_sail() -> void:
	var c: ChannelChecker = _checker()
	var ap := Autopilot.new()
	_free.append(ap)
	ap.enabled = true
	ap.assist_helm = true
	c.autopilot = ap
	_drive(c, _centreline(&"port_calder_entrance", 200.0))
	assert_eq(c.passes.size(), 2)
	assert_eq(c.wrong, 0)
	assert_eq(c.runs.size(), 0)
	assert_false(LearnProgress.is_ticked(ChannelChecker.SKILL_ID))


func test_learn_fails_on_first_wrong_side_and_passes_a_clean_run() -> void:
	Game.mode = &"learn"
	var c: ChannelChecker = _checker(&"learn", &"blue_lagoon_pass")
	assert_eq(
		c.step_text(c.channel_step), "Run the Blue Lagoon pass with every mark on its correct side"
	)
	var red: MarkData = _mark(&"blue_lagoon_red_nun_1")
	var g: Dictionary = _gate(&"blue_lagoon_pass", 1)
	var lane: Vector2 = red.position + (g["across"] as Vector2) * 15.0
	_drive(c, [lane - (g["inward"] as Vector2) * 200.0, lane + (g["inward"] as Vector2) * 20.0])
	assert_eq(c.result, SkillChecker.Result.FAILED)
	assert_eq(c.fail_reason, "SKILL_CHANNEL_FAIL")
	assert_eq(c.fail_args, ["red nun 2", "keep red to starboard when returning"])
	var ok: ChannelChecker = _checker(&"learn", &"blue_lagoon_pass")
	_drive(ok, _centreline(&"blue_lagoon_pass"))
	assert_eq(ok.result, SkillChecker.Result.PASSED)
	assert_false(
		LearnProgress.is_ticked(ChannelChecker.SKILL_ID), "Learn does not tick the logbook"
	)


# --- auto-sail's routes ---


## From well off to one side outside, through the channel, to well inside (and back out): the
## route (Channels.route_via) passes every mark of the channel on its correct side.
func test_auto_sail_routes_pass_marks_correctly() -> void:
	for id: StringName in [&"blue_lagoon_pass", &"turtle_reef_pass", &"port_calder_entrance"]:
		var g: Array[Dictionary] = Channels.gates(id)
		var a: Dictionary = g[0]
		var b: Dictionary = g[g.size() - 1]
		var inn: Vector2 = a["inward"]
		var acr: Vector2 = a["across"]
		# 300 m out and 120 m off the axis (the straight leg would cut past a mark).
		var outside: Vector2 = (a["centre"] as Vector2) - inn * 300.0 + acr * 120.0
		var inside: Vector2 = (b["centre"] as Vector2) + (b["inward"] as Vector2) * 140.0
		if id == &"port_calder_entrance":
			inside = FullChart.dock_target(&"port_calder_cargo", Vector2.ZERO)
		for leg: Array in [[outside, inside], [inside, outside]]:
			var from: Vector2 = leg[0]
			var to: Vector2 = leg[1]
			var via: Array[Vector2] = Channels.route_via(from, to)
			assert_gt(via.size(), 0, "%s: the leg goes through the channel" % id)
			var path: Array[Vector2] = [from]
			path.append_array(via)
			path.append(to)
			var c: ChannelChecker = _checker()
			_drive(c, path)
			var ids: Dictionary = {}
			for p: Dictionary in c.passes:
				assert_true(bool(p["correct"]), "%s: %s on its correct side" % [id, p["id"]])
				ids[p["id"]] = true
			for m: MarkData in Channels.channel_marks(id):
				assert_true(ids.has(m.id), "%s: %s passed" % [id, m.id])


func test_route_via_leaves_other_legs_alone() -> void:
	# Open water far from any channel, and a leg along the outside of the reef.
	assert_eq(Channels.route_via(Vector2(-3000.0, -3000.0), Vector2(-2000.0, -3500.0)).size(), 0)
	var g: Dictionary = _gate(&"blue_lagoon_pass", 1)
	var p: Vector2 = (g["centre"] as Vector2) - (g["inward"] as Vector2) * 300.0
	var a: Vector2 = g["across"]
	assert_eq(Channels.route_via(p - a * 400.0, p + a * 400.0).size(), 0, "passing outside")


func test_autopilot_steers_the_channel_and_saves_it() -> void:
	var ap := Autopilot.new()
	_free.append(ap)
	ap.physics = BoatPhysics.new(_cfg)
	var line: Array[Vector2] = _centreline(&"blue_lagoon_pass", 300.0)
	var g: Dictionary = _gate(&"blue_lagoon_pass", 1)
	ap.physics.pos = line[0] + (g["across"] as Vector2) * 120.0
	ap.set_destination(line[1], &"point")
	assert_eq(ap.via.points.size(), 4, "lead-in, two gates, lead-out")
	var lead_in: Vector2 = ap.via.points[0]
	assert_almost_eq(ap.course, AutoNav.bearing(ap.physics.pos, lead_in), 1e-6)
	var d: Dictionary = ap.to_dict()
	var ap2 := Autopilot.new()
	_free.append(ap2)
	ap2.physics = ap.physics
	ap2.from_dict(d)
	assert_eq(ap2.via.points, ap.via.points)
	# Past the lead-in point (across the line through it): steer at the first gate.
	ap.physics.pos = lead_in + (g["inward"] as Vector2) * 1.0
	ap.call(&"_update_destination")
	assert_eq(ap.via.points.size(), 3)
	assert_almost_eq(ap.course, AutoNav.bearing(ap.physics.pos, g["centre"]), 1e-6)
	ap.clear_destination()
	assert_false(ap.via.active())


# --- chart text ---


func test_mark_info_text() -> void:
	var red: MarkData = _mark(&"blue_lagoon_red_nun_1")
	assert_eq(
		MarkInfo.text(red),
		"Red nun 2 · Fl R 4s: flashes red every 4 seconds · Keep to starboard when returning from sea"
	)
	var green: MarkData = _mark(&"blue_lagoon_green_can_1")
	assert_eq(
		MarkInfo.text(green),
		"Green can 1 · Fl G 4s: flashes green every 4 seconds · Keep to port when returning from sea"
	)
	var safe: MarkData = _mark(&"blue_lagoon_safe_water_1")
	assert_string_contains(
		MarkInfo.text(safe), "Safe water: open water all round; often marks the start of a channel"
	)
	var danger: MarkData = _mark(&"turtle_reef_isolated_danger_1")
	assert_string_contains(MarkInfo.text(danger), "Isolated danger: a hazard here; pass well clear")
	assert_string_contains(MarkInfo.text(danger), "Fl(2) W 5s: two white flashes every 5 seconds")
	var lh: MarkData = _mark(&"blue_lagoon_lighthouse_1")
	assert_eq(MarkInfo.text(lh), "Lighthouse · Fl W 10s · range 12 nm")
	assert_eq(MarkInfo.light_words("Mo(A) W 8s"), "Morse A (short, long) in white every 8 seconds")


func test_northern_sound_channels() -> void:
	var r: RegionData = RegionLoader.load_region(RegionIndex.path_for(&"northwest"))
	var ids: Array[StringName] = Channels.ids()
	for id: StringName in [
		&"cedar_approach",
		&"glacier_approach",
		&"harlow_entrance",
		&"inlet_narrows",
		&"otter_approach",
	]:
		assert_has(ids, id)
		assert_eq(Channels.channel_marks(id).size(), 2, "%s: one pair" % id)
	assert_not_null(r)
	_r = RegionLoader.load_region(RegionIndex.default_path())


## Sailed for real (World, auto-sail, 12 kn): up a pass and into the marina against the wind
## (motored up the centreline) and out of a pass on a run (no gybes across it): every mark of
## the channel on its correct side, no grounding, the destination reached.
func test_auto_sail_sails_through_channels() -> void:
	var cases: Array = [
		[&"blue_lagoon_pass", 75.0, false],
		[&"turtle_reef_pass", 220.0, true],
		[&"port_calder_entrance", 75.0, true],
	]
	for cs: Array in cases:
		_sail_channel(StringName(cs[0]), float(cs[1]), bool(cs[2]))


func _sail_channel(id: StringName, wind_from_deg: float, inbound: bool) -> void:
	Clock.paused = false
	Clock.set_start(1, 10.0)
	var w: Node = (load("res://world/world.tscn") as PackedScene).instantiate()
	w.set("region_path", RegionIndex.default_path())
	add_child(w)
	w.set_physics_process(false)
	var b: PlayerBoat = w.call("boat")
	Wind.main.set_now(deg_to_rad(wind_from_deg), 12.0 * 0.514444, 0.0)
	var g: Array[Dictionary] = Channels.gates(id)
	var a: Dictionary = g[0]
	var z: Dictionary = g[g.size() - 1]
	var outside: Vector2 = (
		(a["centre"] as Vector2)
		- (a["inward"] as Vector2) * 400.0
		+ (a["across"] as Vector2) * 100.0
	)
	var inside: Vector2 = (z["centre"] as Vector2) + (z["inward"] as Vector2) * 200.0
	if id == &"port_calder_entrance":
		inside = FullChart.dock_target(&"port_calder_cargo", Vector2.ZERO)
	var from: Vector2 = outside if inbound else inside
	var to: Vector2 = inside if inbound else outside
	b.physics.pos = from
	b.physics.heading = AutoNav.bearing(from, to)
	b.physics.u = 2.0
	b.snap_visual()
	var grounds: Array[int] = [0]
	var on_ground := func(_s: Variant = null) -> void: grounds[0] += 1
	Events.grounded.connect(on_ground)
	b.autopilot.toggle()
	b.autopilot.set_destination(to, &"point", &"test")
	var t: float = 0.0
	while t < 900.0 and b.autopilot.destination_kind != &"":
		w.call("sim_step", 1.0 / 60.0)
		t += 1.0 / 60.0
	Events.grounded.disconnect(on_ground)
	var ch := (w.get("logbook") as Logbook).checker(&"channel") as ChannelChecker
	var label: String = "%s, wind from %d, %s" % [id, wind_from_deg, "in" if inbound else "out"]
	assert_eq(b.autopilot.destination_kind, &"", "%s: arrived" % label)
	assert_eq(grounds[0], 0, "%s: no grounding" % label)
	assert_eq(ch.wrong, 0, "%s: every mark on its correct side" % label)
	var seen: Dictionary = {}
	for p: Dictionary in ch.passes:
		seen[p["id"]] = true
	assert_eq(seen.size(), Channels.channel_marks(id).size(), "%s: every mark passed" % label)
	var warned: Array = _msgs.filter(func(m: String) -> bool: return m.begins_with("Wrong side"))
	assert_eq(warned.size(), 0, "%s: no warnings under auto-sail" % label)
	w.free()
