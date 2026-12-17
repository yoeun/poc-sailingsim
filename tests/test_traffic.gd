extends GutTest
## Issue #66: the AI traffic. 20 scripted crossings (each AI boat gives way or stands on as the
## rules require; CPA >= 100 m when it gives way), the fleet's routes (deep enough, clear of
## contact shapes), the player's collision warning, contact with an AI boat, the logbook rule
## and save and load.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const STEP: float = 0.1  # crossings: coarse steps (the AI model is kinematic)
const TEST_PROGRESS := "user://test_learn/traffic_learn.json"
const ROUTE_SAMPLE_M: float = 2.0
const SHAPE_CLEAR_M: float = 1.0

var _amp_saved: float = 0.0
var _progress_saved: String = ""
var _mode_saved: StringName = &"cruise"
var _game_saved: float = 0.0
var _msgs: Array[String] = []
var _contacts: Array = []
## The scripted player of the crossings.
var _p := {}


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 0.0
	Waves.tide_m = 0.0
	Seabed.unload()
	ContactWorld.clear()
	_mode_saved = Game.mode
	_game_saved = Clock.game_time
	Game.mode = &"cruise"
	Wind.main = Wind.new(3, 0.0, 10.0 * KN, 0.0)
	_msgs.clear()
	_contacts.clear()
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)
	if not Events.boat_contact.is_connected(_on_boat_contact):
		Events.boat_contact.connect(_on_boat_contact)


func after_each() -> void:
	Game.mode = _mode_saved
	Clock.game_time = _game_saved
	ContactWorld.clear()
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)
	if Events.boat_contact.is_connected(_on_boat_contact):
		Events.boat_contact.disconnect(_on_boat_contact)


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.sea_scale = 1.0
	Wind.main = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()


func _on_message(text: String, _kind: StringName) -> void:
	_msgs.append(text)


func _on_boat_contact(id: StringName, speed: float) -> void:
	_contacts.append([id, speed])


# --- the scripted player ---


func _player(heading_deg: float, kn: float, power: bool, acts: bool = true) -> void:
	var h: float = deg_to_rad(heading_deg)
	_p = {"pos": Vector2.ZERO, "heading": h, "speed": kn * KN, "power": power, "acted": not acts}


func _player_vessel() -> Dictionary:
	var h: float = _p["heading"]
	var wf: float = Wind.main.base_from
	var twa: float = angle_difference(h, wf)
	var power: bool = _p["power"]
	return {
		"pos": _p["pos"],
		"vel": Vector2(sin(h), -cos(h)) * float(_p["speed"]),
		"heading": h,
		"kind": Colregs.Kind.POWER if power else Colregs.Kind.SAIL,
		"tack": 0 if power else (1 if twa >= 0.0 else -1),
		"in_channel": false,
		"length": 9.75,
		"wind_from": wf,
		"twa": twa,
		"id": Traffic.PLAYER_ID,
		"moving": true,
	}


## The player gives way when its role says so (TCPA <= 3 min): 30 deg to starboard under power,
## bears away 30 deg under sail; stand-on holds.
func _player_act(t: Traffic, b: AiBoat) -> void:
	var me: Dictionary = _player_vessel()
	var r: Colregs.Role = Colregs.role(me, b.vessel())
	var c: Vector2 = Colregs.cpa(me["pos"], me["vel"], b.pos, b.vel)
	if bool(_p["acted"]) or c.y > t.cfg.act_tcpa_s:
		return
	if r == Colregs.Role.GIVE_WAY or r == Colregs.Role.BOTH_GIVE_WAY:
		_p["acted"] = true
		var h: float = _p["heading"]
		if bool(_p["power"]):
			_p["heading"] = wrapf(h + deg_to_rad(30.0), 0.0, TAU)
		else:
			var rel: float = Colregs.rel_bearing_deg(me["pos"], h, b.pos)
			_p["heading"] = AutoTraffic.sail_give_way(h, float(me["twa"]), rel, 30.0)


func _traffic() -> Traffic:
	var t := Traffic.new()
	add_child_autofree(t)
	t.player_fn = _player_vessel
	return t


## Runs one encounter: returns { "role_ai", "min_m", "turn_deg" (AI heading change before the
## CPA), "log" }.
func _run(
	kind: StringName, angle: float, player_hdg: float, player_kn: float, power: bool, acts: bool
) -> Dictionary:
	_player(player_hdg, player_kn, power, acts)
	var t: Traffic = _traffic()
	var rel: Dictionary = {"angle_deg": angle}
	if kind == &"overtaking" or kind == &"sail_windward_leeward":
		rel["distance_m"] = 800.0  # slowly converging: start nearer
	var b: AiBoat = t.spawn_encounter(kind, rel)
	assert_not_null(b, "spawned %s" % kind)
	if b == null:
		return {}
	var h0: float = b.heading
	var max_turn: float = 0.0
	var min_d: float = INF
	var steps: int = 0
	while t.encounter_log.is_empty() and steps < 20000:
		_player_act(t, b)
		t.tick(STEP)
		var h: float = _p["heading"]
		_p["pos"] = (_p["pos"] as Vector2) + Vector2(sin(h), -cos(h)) * float(_p["speed"]) * STEP
		if is_instance_valid(b):
			min_d = minf(min_d, b.pos.distance_to(_p["pos"]))
			var c: Vector2 = Colregs.cpa(_p["pos"], _player_vessel()["vel"], b.pos, b.vel)
			if c.y > 0.0:
				max_turn = maxf(max_turn, absf(rad_to_deg(angle_difference(h0, b.heading))))
		steps += 1
	assert_false(t.encounter_log.is_empty(), "%s %.0f: the encounter ended" % [kind, angle])
	if t.encounter_log.is_empty():
		return {}
	var e: Dictionary = t.encounter_log[0]
	var ai_role: int = int(e["role_a"]) if e["a"] != Traffic.PLAYER_ID else int(e["role_b"])
	return {"role_ai": ai_role, "min_m": min_d, "turn_deg": max_turn, "log": e}


func _check(
	kind: StringName,
	angle: float,
	player_hdg: float,
	player_kn: float,
	power: bool,
	want: Colregs.Role
) -> void:
	# The player holds course when the AI must act (head-on: both act; the test shows the AI's
	# own action is enough) and gives way when its role says so.
	var acts: bool = want == Colregs.Role.STAND_ON
	var r: Dictionary = _run(kind, angle, player_hdg, player_kn, power, acts)
	if r.is_empty():
		return
	var tag: String = (
		"%s angle %.0f, player %s heading %.0f"
		% [kind, angle, "power" if power else "sail", player_hdg]
	)
	assert_eq(int(r["role_ai"]), int(want), tag + ": AI role")
	assert_true(bool(r["log"]["ok"]), tag + ": roles agree")
	if want == Colregs.Role.STAND_ON:
		assert_lt(float(r["turn_deg"]), 5.0, tag + ": the stand-on AI held its course")
	else:
		assert_gt(float(r["turn_deg"]), 20.0, tag + ": the AI turned")
		assert_gte(float(r["min_m"]), 100.0, tag + ": CPA at least 100 m")


# --- 20 scripted crossings ---


func test_the_20_scripted_crossings_give_each_ai_boat_its_role() -> void:
	var stand: Colregs.Role = Colregs.Role.STAND_ON
	var give: Colregs.Role = Colregs.Role.GIVE_WAY
	# [kind, AI angles, player headings, player kn, player under power, the AI's role]. Wind from
	# the north. Under sail: the player on a starboard-tack beam reach heading west; on port tack
	# heading 060 (wind over the port bow); on starboard tack heading 290 or 270 with the AI sloop
	# converging from leeward (a sharper convergence puts the AI on a beat; a finer one makes it
	# the overtaker).
	for g: Array in [
		[&"head_on_power", [0.0, -4.0, 4.0], [0.0], 6.0, true, Colregs.Role.BOTH_GIVE_WAY],
		[&"crossing_power_starboard", [0.0, -20.0, 20.0], [0.0], 6.0, true, stand],
		[&"crossing_power_starboard", [180.0, 160.0, 200.0], [0.0], 6.0, true, give],
		[&"crossing_power_starboard", [0.0, 20.0], [270.0], 5.0, false, give],
		[&"overtaking", [0.0, 10.0], [0.0], 7.0, true, stand],
		[&"sail_port_starboard", [0.0, -10.0, 10.0], [60.0], 5.0, false, stand],
		[&"sail_windward_leeward", [0.0], [290.0, 270.0], 5.0, false, stand],
		[&"ship_in_channel", [0.0, 15.0], [270.0], 5.0, false, stand],
	]:
		after_each()  # each group starts fresh, as its own test did
		before_each()
		for a: float in g[1]:
			for hdg: float in g[2]:
				_check(g[0], a, hdg, g[3], g[4], g[5])


# --- routes ---


func test_routes_deep_and_clear_of_contact_shapes() -> void:
	var r: RegionData = RegionLoader.load_region(RegionIndex.default_path())
	assert_not_null(r)
	var fleet := r.traffic as TrafficFleet
	assert_not_null(fleet, "the region names its fleet")
	assert_eq(fleet.boats.size(), 8, "1 freighter, 3 motorboats, 4 sloops")
	var root := Node3D.new()
	add_child_autofree(root)
	RegionLoader.build_islands(root, r)
	var shapes: Array[ContactShape] = ContactWorld.all_shapes()
	assert_gt(shapes.size(), 10, "the islands' contact shapes")
	var counts: Dictionary = {}
	for d: AiBoatData in fleet.boats:
		counts[d.type] = int(counts.get(d.type, 0)) + 1
		assert_false(d.routes.is_empty(), "%s has routes" % d.id)
		for route: PackedVector2Array in d.routes:
			_check_route(d, route, shapes)
	assert_eq(int(counts.get(AiBoat.Type.FREIGHTER, 0)), 1)
	assert_eq(int(counts.get(AiBoat.Type.MOTORBOAT, 0)), 3)
	assert_eq(int(counts.get(AiBoat.Type.SLOOP, 0)), 4)
	RegionLoader.clear()


func _check_route(d: AiBoatData, route: PackedVector2Array, shapes: Array[ContactShape]) -> void:
	var need: float = d.draft_m + 1.0
	var worst_depth: float = INF
	var worst_clear: float = INF
	var at := Vector2.ZERO
	var at_shape: String = ""
	for i: int in route.size() - 1:
		var a: Vector2 = route[i]
		var b: Vector2 = route[i + 1]
		var n: int = maxi(1, ceili(a.distance_to(b) / ROUTE_SAMPLE_M))
		for k: int in n + 1:
			var p: Vector2 = a.lerp(b, float(k) / float(n))
			var dep: float = Seabed.depth_below_lat(p)
			if dep < worst_depth:
				worst_depth = dep
				at = p
			for s: ContactShape in shapes:
				if s.center.distance_to(d.home_pos) < Traffic.HOME_MATCH_M:
					continue  # the static boat (or freighter) this AI boat replaces
				var sd: float = _shape_dist(s, p)
				if sd < worst_clear:
					worst_clear = sd
					at_shape = "%s at %s (shape %s at %s)" % [p, i, s.name, s.center]
	assert_gte(
		worst_depth, need, "%s: %.2f m at %s (draft + 1 m = %.1f)" % [d.id, worst_depth, at, need]
	)
	assert_gte(
		worst_clear,
		SHAPE_CLEAR_M,
		"%s: %.2f m from a contact shape: %s" % [d.id, worst_clear, at_shape]
	)


static func _shape_dist(s: ContactShape, p: Vector2) -> float:
	if s.kind == ContactShape.Kind.CIRCLE:
		return p.distance_to(s.center) - s.radius
	var poly: PackedVector2Array = s.corners()
	if Geometry2D.is_point_in_polygon(p, poly):
		return 0.0
	var best: float = INF
	for i: int in poly.size():
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(
			p, poly[i], poly[(i + 1) % poly.size()]
		)
		best = minf(best, p.distance_to(q))
	return best


# --- the player's warning ---


func test_warning_at_cpa_40_m_names_the_role() -> void:
	# The player heads north at 5 m/s from the origin; a power-driven vessel crosses from
	# starboard heading west at 5 m/s and passes 40 m from it at t = 120 s.
	_player(0.0, 5.0 / KN, true)
	var t: Traffic = _traffic()
	var b: AiBoat = t.spawn_encounter(&"crossing_power_starboard", {})
	var meet := Vector2(0.0, -600.0)
	# Along its track the other is 40 / sqrt(2) m late: the closest approach is 40 m.
	b.start_run(meet + Vector2(600.0 + 40.0 * sqrt(2.0), 0.0), deg_to_rad(270.0), 5.0 / KN, 3000.0)
	var c: Vector2 = Colregs.cpa(Vector2.ZERO, Vector2(0, -5), b.pos, b.vel)
	assert_almost_eq(c.x, 40.0, 0.5)
	assert_almost_eq(c.y, 124.0, 6.0)
	t.tick(t.cfg.rules_every_s)
	assert_true(t.warning.active, "warning on")
	assert_eq(t.warning.role, Colregs.Role.GIVE_WAY)
	assert_string_starts_with(t.warning.text, "Collision course: power-driven vessel ")
	assert_string_contains(t.warning.text, "to starboard")
	assert_eq(t.warning.role_text, "Give way: power-driven vessel on your starboard bow")
	assert_true(_msgs.has(t.warning.text), "shown in the event bar")
	assert_true(_msgs.has(t.warning.role_text), "with its role")
	assert_eq(t.alarm_text(), t.warning.text, "passage alarm text")
	# Re-shown only every 20 s.
	var n: int = t.warning.shown
	for i: int in 40:
		t.tick(t.cfg.rules_every_s)
		_p["pos"] = (_p["pos"] as Vector2) + Vector2(0, -5) * t.cfg.rules_every_s
	assert_eq(t.warning.shown, n, "not again within 10 s")


# --- contact ---


func test_contact_pushes_apart_damages_and_holds() -> void:
	var cfg: BoatConfig = load("res://data/boats/sloop32_physics.tres") as BoatConfig
	var bp := BoatPhysics.new(cfg)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var hc := HullContact.new(bp)
	var t := Traffic.new()
	add_child_autofree(t)
	t.player_fn = func() -> Dictionary:
		return {
			"pos": bp.pos,
			"vel": bp.world_velocity(),
			"heading": bp.heading,
			"kind": Colregs.Kind.SAIL,
			"tack": 1,
			"id": Traffic.PLAYER_ID,
			"moving": false,
		}
	_player(0.0, 0.0, false)
	var b: AiBoat = t.spawn_encounter(&"head_on_power", {})
	# A motorboat 1 m off the player's starboard side, driven into it at 2 m/s.
	b.start_run(Vector2(1.78 + 5.0 + 1.0, 0.0), deg_to_rad(270.0), 2.0 / KN, 500.0)
	var touched_t: float = -1.0
	var time: float = 0.0
	var start_gap: float = b.pos.distance_to(bp.pos)
	while time < 9.0:
		b.avoiding = false  # driven into the player on purpose
		t.tick(DT)
		bp.step(DT)
		time += DT
		if touched_t < 0.0 and b.hold_t > 0.0:
			touched_t = time
	assert_gt(touched_t, 0.0, "they touched")
	assert_eq(_contacts.size(), 1, "boat_contact once for the episode")
	if _contacts.size() > 0:
		assert_eq(_contacts[0][0], b.id)
		assert_almost_eq(float(_contacts[0][1]), 2.0, 0.15, "closing speed")
	assert_almost_eq(bp.hull_damage, 15.0, 1.0, "(2 - 0.5) x 10 %")
	assert_true(_msgs.any(func(m: String) -> bool: return m.begins_with("Collision! Hull damage")))
	assert_gt(b.pos.distance_to(bp.pos), start_gap - 2.0, "pushed apart")
	assert_lt(bp.world_velocity().x, 0.0, "the player pushed to port (west)")
	assert_gt(b.hold_t, 0.0, "the AI boat still holds")
	assert_almost_eq(b.speed, 0.0, 0.05, "stopped")
	while time < touched_t + 10.5:
		b.avoiding = false
		t.tick(DT)
		time += DT
	assert_lte(b.hold_t, 0.0, "the hold is over after 10 s")
	hc.detach()


# --- the logbook rule ---


func test_three_give_way_encounters_tick_the_skill() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	var t: Traffic = _traffic()
	var c := GiveWayChecker.new()
	c.traffic = t
	c.setup(null, {}, &"logbook")
	t.last_resolved = {"by_hand": true}
	t.encounter_resolved.emit(&"a", Colregs.Role.GIVE_WAY, 120.0)
	t.encounter_resolved.emit(&"b", Colregs.Role.STAND_ON, 300.0)  # not a give-way
	t.encounter_resolved.emit(&"c", Colregs.Role.GIVE_WAY, 80.0)  # too close
	t.last_resolved = {"by_hand": false}
	t.encounter_resolved.emit(&"d", Colregs.Role.GIVE_WAY, 200.0)  # auto-sail did it
	t.last_resolved = {"by_hand": true}
	t.encounter_resolved.emit(&"e", Colregs.Role.BOTH_GIVE_WAY, 150.0)
	assert_eq(LearnProgress.session_counter(&"rules_of_road"), 2)
	assert_false(LearnProgress.is_ticked(&"rules_of_road"))
	t.encounter_resolved.emit(&"f", Colregs.Role.GIVE_WAY, 100.0)
	assert_eq(LearnProgress.session_counter(&"rules_of_road"), 3)
	assert_true(LearnProgress.is_ticked(&"rules_of_road"), "3 give-way encounters tick it")


# --- save and load ---


func test_save_and_load_restore_every_boat() -> void:
	var region := load(RegionIndex.default_path()) as RegionData
	var fleet := region.traffic as TrafficFleet
	Game.set_seed("11")  # this seed saves mid-encounter: the locked roles must come back too
	Clock.game_time = 8.0 * 3600.0 - 60.0
	var a: Traffic = _traffic()
	a.player_fn = func() -> Dictionary: return {}
	a.setup(fleet, [] as Array[Island])
	a.spawn_fleet()
	var steps: int = 0
	while steps < 3000:  # the freighter leaves at 08:00 and gets under way
		a.tick(STEP)
		Clock.game_time += STEP * Clock.day_rate
		steps += 1
	var moving: int = 0
	for b: AiBoat in a.boats():
		moving += 1 if b.is_moving() else 0
	assert_gt(moving, 0, "a boat under way")
	var d: Dictionary = JSON.parse_string(JSON.stringify(a.to_dict(), "", true, true))
	var t_save: float = Clock.game_time
	var b2: Traffic = _traffic()
	b2.player_fn = a.player_fn
	b2.setup(fleet, [] as Array[Island])
	b2.spawn_fleet()
	b2.from_dict(d)
	for x: AiBoat in a.boats():
		var y: AiBoat = b2.boat_by_id(x.id)
		assert_not_null(y)
		assert_almost_eq(y.pos.distance_to(x.pos), 0.0, 1e-3, "%s position" % x.id)
		assert_almost_eq(y.heading, x.heading, 1e-6)
		assert_almost_eq(y.speed, x.speed, 1e-6)
		assert_eq(y.state, x.state)
		assert_eq(y.route_index, x.route_index)
		assert_eq(y.wp, x.wp)
		assert_almost_eq(y.next_depart, x.next_depart, 1e-3)
		assert_almost_eq(y.stop_until, x.stop_until, 1e-3)
		assert_almost_eq(y.hold_t, x.hold_t, 1e-6)
	# Both run on the same.
	for i: int in 600:
		Clock.game_time = t_save + i * STEP * Clock.day_rate
		a.tick(STEP)
		b2.tick(STEP)
	for x: AiBoat in a.boats():
		var y: AiBoat = b2.boat_by_id(x.id)
		assert_almost_eq(y.pos.distance_to(x.pos), 0.0, 1e-2, "%s after 60 s" % x.id)


# --- #17: crossing_clear ---


func test_crossing_clear_passes_at_its_miss_distance() -> void:
	for ang: float in [-65.0, -45.0, 40.0, 55.0, 70.0]:
		_player(0.0, 6.0, false, false)
		var t: Traffic = _traffic()
		var miss: float = 250.0
		var rel: Dictionary = {
			"distance_m": 1000.0, "angle_deg": ang, "miss_m": miss, "speed_kn": 8.0, "type": 1
		}
		var b: AiBoat = t.spawn_encounter(&"crossing_clear", rel)
		assert_not_null(b, "spawned at %.0f" % ang)
		if b == null:
			continue
		var min_d: float = INF
		for i: int in roundi(500.0 / STEP):
			t.tick(STEP)
			var h: float = _p["heading"]
			_p["pos"] = (
				(_p["pos"] as Vector2) + Vector2(sin(h), -cos(h)) * float(_p["speed"]) * STEP
			)
			if not is_instance_valid(b):
				break
			min_d = minf(min_d, b.pos.distance_to(_p["pos"]))
		assert_between(min_d, miss * 0.9, miss * 1.1, "angle %.0f: CPA %.0f m" % [ang, min_d])
		assert_false(t.warning.active, "no warning")
		t.queue_free()


func test_run_clear_truth() -> void:
	assert_true(ClearCrossing.run_clear(Vector2.ZERO, 0.0, 2000.0, 1.8), "open sea, no region")
	Seabed.load_region(load(RegionIndex.default_path()) as RegionData)
	var r: RegionData = Seabed.region
	var ashby: IslandData = r.island(&"mount_ashby")
	var south: Vector2 = ashby.position + Vector2(0.0, ashby.radius_m + 900.0)
	assert_false(ClearCrossing.run_clear(south, 0.0, 2000.0, 1.8), "straight over Mount Ashby")
	var e: Dictionary = RouteMarks.dock_entrances(r)
	var a: Vector2 = e[&"port_calder_cargo"][0]
	var b: Vector2 = e[&"saltwind_dock"][0]
	var mid: Vector2 = a.lerp(b, 0.4)
	var h: float = atan2((b - a).x, -(b - a).y)
	assert_true(ClearCrossing.run_clear(mid, h, 400.0, 1.8), "along a main route's open water")
	Seabed.unload()


## Issue #135: with the ground boost an AI boat under way covers 2x the ground and its vel says
## so (the CPA maths compare like with like); in a harbour slow zone it moves as before.
func test_ground_boost_moves_ai_boats_and_spares_the_harbour() -> void:
	_player(0.0, 6.0, true)
	var t: Traffic = _traffic()
	var gb := GroundBoost.new()
	gb.on = true
	t.ground_boost = gb
	var b: AiBoat = t.spawn_encounter(&"head_on_power", {"distance_m": 3000.0})
	var from: Vector2 = b.pos
	t.tick(STEP)
	assert_eq(b.boost, Clock.config.ground_boost, "open water: the full boost")
	assert_almost_eq(b.pos.distance_to(from), 2.0 * b.speed * STEP, 1e-3, "2x the ground")
	assert_almost_eq(b.vel.length(), 2.0 * b.speed, 1e-3, "vel includes the boost")
	t.harbours = PackedVector2Array([b.pos])
	from = b.pos
	t.tick(STEP)
	assert_eq(b.boost, 1.0, "1.0 in the harbour slow zone")
	assert_almost_eq(b.pos.distance_to(from), b.speed * STEP, 1e-3, "as before in the harbour")
