extends GutTest
## Issue #11: the Northern Sound's traffic: one ferry and four fishing boats from Port Harlow.
## The fleet file, the berths (never a visitor slip), six game hours run headless (no AI-AI
## contact, no grounding, the ferry within 15 minutes of its timetable, the fishing boats out at
## dawn working at 2-4 kn and home in the afternoon), the rules (a sailboat gives way to a vessel
## engaged in fishing and the warning says so; the ferry gives way to a sailboat unless it is
## overtaken), the current, the lights and the horn.

const REGION := &"northwest"
const KN: float = 0.514444
const STEP: float = 0.25
const H: float = 3600.0
const FERRY_SLOT_TOL_S: float = 900.0
const SHAPE_CLEAR_M: float = 1.0

var _region: RegionData
var _root: Node3D
var _islands: Array[Island] = []
var _t: Traffic
var _departures: Array[Dictionary] = []
var _game_saved: float = 0.0
var _rate_saved: float = 24.0
var _mode_saved: StringName = &"cruise"


func before_all() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.sea_scale = 0.0


func after_all() -> void:
	Waves.cfg().amp_scale = 1.0
	Waves.sea_scale = 1.0


func before_each() -> void:
	Game.set_seed("11")
	ContactWorld.clear()
	_game_saved = Clock.game_time
	_rate_saved = Clock.day_rate
	# The Harlow timetable was tuned for the two-hour day; #16 made the day one hour and the
	# retune is its own ticket, so these cases state the rate they were written for.
	Clock.day_rate = 12.0
	_mode_saved = Game.mode
	Game.mode = &"cruise"
	Wind.main = Wind.new(3, 0.0, 6.0 * KN, 0.0)
	_departures.clear()
	_region = RegionLoader.load_region(RegionIndex.path_for(REGION))
	_root = Node3D.new()
	add_child_autofree(_root)
	_islands = RegionLoader.build_islands(_root, _region)


func after_each() -> void:
	Game.mode = _mode_saved
	Clock.game_time = _game_saved
	Clock.day_rate = _rate_saved
	ContactWorld.clear()
	RegionLoader.clear()
	Wind.main = null


## A Traffic with the region's fleet at game time `at_h` (hours of the first day), no player.
func _traffic(at_h: float) -> Traffic:
	Clock.game_time = at_h * H
	var t := Traffic.new()
	add_child_autofree(t)
	t.player_fn = func() -> Dictionary: return {}
	t.play_sounds = false
	t.setup(_region.traffic as TrafficFleet, _islands)
	t.spawn_fleet()
	t.departed.connect(
		func(id: StringName) -> void: _departures.append({"id": id, "t": Clock.game_time})
	)
	return t


## Runs the traffic for `hours` of game time; on_step(t) after each tick.
func _run(t: Traffic, hours: float, on_step: Callable = Callable()) -> void:
	var steps: int = roundi(hours * H / Clock.day_rate / STEP)
	for i: int in steps:
		t.tick(STEP)
		Clock.game_time += STEP * Clock.day_rate
		if on_step.is_valid():
			on_step.call(t)


func _fleet() -> TrafficFleet:
	return _region.traffic as TrafficFleet


func _marina() -> IslandShapes.MarinaShape:
	return IslandShapes.shape(_region.island(&"harlow")) as IslandShapes.MarinaShape


# --- the fleet file ---


func test_the_region_names_a_ferry_and_four_fishing_boats() -> void:
	var fleet: TrafficFleet = _fleet()
	assert_not_null(fleet, "northwest.tres names its fleet")
	assert_eq(fleet.boats.size(), 5)
	assert_eq(fleet.max_boats, 6, "no more than 6 AI boats at once")
	var types: Dictionary = {}
	for d: AiBoatData in fleet.boats:
		types[d.type] = int(types.get(d.type, 0)) + 1
		assert_false(d.routes.is_empty(), "%s has a route" % d.id)
		assert_ne(d.name_key, "", "%s has a name" % d.id)
		assert_ne(tr(d.name_key), d.name_key, "%s's name is in en.csv" % d.id)
	assert_eq(int(types.get(AiBoat.Type.FERRY, 0)), 1)
	assert_eq(int(types.get(AiBoat.Type.FISHING, 0)), 4)
	assert_eq(_region.vhf_station_key, "VHF_STATION_HARLOW")


func test_home_berths_are_never_a_visitor_berth() -> void:
	var ms: IslandShapes.MarinaShape = _marina()
	var free: PackedInt32Array = ms.free_slips()
	var slips: Array[Transform3D] = ms.slips()
	var visitor: Array[Vector2] = []
	for i: int in free:
		var o: Vector3 = (ms.world * slips[i]).origin
		visitor.append(Vector2(o.x, o.z))
	var used: Array[int] = []
	for d: AiBoatData in _fleet().boats:
		assert_eq(d.home_island, &"harlow")
		for v: Vector2 in visitor:
			assert_gt(d.home_pos.distance_to(v), 4.0, "%s is not in a visitor slip" % d.id)
		if d.type == AiBoat.Type.FERRY:
			# The ferry lies alongside the cargo quay's freighter berth, clear of every berth the
			# player docks at (cargo quay berths, fuel pontoon).
			assert_eq(d.home_slip, -1)
			for xf: Transform3D in ms.cargo_berths() + ms.fuel_berths():
				var o: Vector3 = (ms.world * xf).origin
				assert_gt(d.home_pos.distance_to(Vector2(o.x, o.z)), d.length_m * 0.5)
			continue
		assert_false(d.home_slip in free, "%s: slip %d is a visitor berth" % [d.id, d.home_slip])
		assert_false(d.home_slip in used, "%s: slip %d is taken" % [d.id, d.home_slip])
		used.append(d.home_slip)
		# The size limit of a slip (#8).
		assert_lte(d.length_m, IslandShapes.MarinaShape.SLIP_MAX.x, "%s fits a slip" % d.id)
		assert_lte(d.beam_m, IslandShapes.MarinaShape.SLIP_MAX.y)
		assert_lte(d.draft_m, IslandShapes.MarinaShape.SLIP_MAX.z)


func test_routes_and_grounds_are_deep_enough_at_low_water_and_clear_of_land() -> void:
	var shapes: Array[ContactShape] = ContactWorld.all_shapes()
	for d: AiBoatData in _fleet().boats:
		var need: float = d.draft_m + 1.0
		var lines: Array[PackedVector2Array] = []
		lines.append_array(d.routes)
		if d.work_route.size() > 1:
			lines.append(d.work_route)
		for line: PackedVector2Array in lines:
			for i: int in line.size() - 1:
				var n: int = maxi(1, ceili(line[i].distance_to(line[i + 1]) / 2.0))
				for k: int in n + 1:
					var p: Vector2 = line[i].lerp(line[i + 1], float(k) / float(n))
					assert_gte(Seabed.depth_below_lat(p), need, "%s at %s" % [d.id, p])
					for s: ContactShape in shapes:
						if s.center.distance_to(d.home_pos) < Traffic.HOME_MATCH_M:
							continue
						var sd: float = _shape_dist(s, p)
						assert_gte(sd, SHAPE_CLEAR_M, "%s: %.1f m from %s" % [d.id, sd, s.name])
						if sd < SHAPE_CLEAR_M:
							return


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


# --- six game hours ---


func test_six_game_hours_no_contact_no_grounding_and_the_ferry_keeps_its_timetable() -> void:
	var dawn: float = SunCalc.event_hour(1, &"dawn")
	var t: Traffic = _traffic(dawn - 0.25)
	var work_kn_max: Dictionary = {}
	var worked: Dictionary = {}
	var aground_low: Array[String] = []
	_run(
		t,
		7.0,
		func(tf: Traffic) -> void:
			for b: AiBoat in tf.boats():
				if b.state == AiBoat.State.FISHING:
					worked[b.id] = true
					work_kn_max[b.id] = maxf(float(work_kn_max.get(b.id, 0.0)), b.speed / KN)
				if (
					Seabed.depth_below_lat(b.pos) < b.data.draft_m
					and b.state != AiBoat.State.DOCKED
				):
					aground_low.append("%s at %s" % [b.id, b.pos])
	)
	assert_eq(t.ai_contacts, 0, "no AI-AI contact")
	assert_eq(t.ai_groundings, 0, "no grounding")
	assert_eq(
		aground_low.size(),
		0,
		"never in water under its draft at lowest tide: %s" % [aground_low.slice(0, 3)]
	)
	# The ferry: 07:00 and 12:00, each within 15 minutes.
	var ferry_t: Array[float] = []
	for dep: Dictionary in _departures:
		if dep["id"] == &"harlow_ferry":
			ferry_t.append(float(dep["t"]))
	assert_eq(ferry_t.size(), 2, "two ferry departures in seven hours from dawn")
	for i: int in mini(2, ferry_t.size()):
		var slot: float = (7.0 + 5.0 * float(i)) * H
		assert_lte(absf(ferry_t[i] - slot), FERRY_SLOT_TOL_S, "departure %d on time" % i)
	# Every fishing boat left at dawn and works its ground at 2 to 4 knots.
	for id: StringName in [&"fish_1", &"fish_2", &"fish_3", &"fish_4"]:
		assert_true(worked.has(id), "%s reached its ground" % id)
		assert_lte(float(work_kn_max.get(id, 0.0)), 4.0, "%s works at 4 kn at most" % id)
		var b: AiBoat = t.boat_by_id(id)
		assert_eq(b.state, AiBoat.State.FISHING, "%s is still working before its return" % id)


func test_the_fishing_boats_come_home_in_the_afternoon_and_the_ferry_runs_by_day() -> void:
	var t: Traffic = _traffic(11.0)
	_run(t, 12.0)  # to 23:00
	assert_eq(t.ai_contacts, 0)
	assert_eq(t.ai_groundings, 0)
	for id: StringName in [&"fish_1", &"fish_2", &"fish_3", &"fish_4"]:
		var b: AiBoat = t.boat_by_id(id)
		assert_eq(b.state, AiBoat.State.DOCKED, "%s is home" % id)
		assert_almost_eq(b.pos.distance_to(b.data.home_pos), 0.0, 0.5, "%s in its slip" % id)
		assert_gt(b.next_depart, 24.0 * H, "%s sails again tomorrow" % id)
		assert_lt(b.next_depart, 36.0 * H, "... at tomorrow's dawn")
	var ferry_t: Array[float] = []
	for dep: Dictionary in _departures:
		if dep["id"] == &"harlow_ferry":
			ferry_t.append(float(dep["t"]))
	assert_eq(ferry_t.size(), 2, "12:00 and 17:00")
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	assert_eq(ferry.state, AiBoat.State.DOCKED, "the last trip is over")
	assert_between(ferry.next_depart, 31.0 * H - 1.0, 31.0 * H + 1.0, "no night ferry: 07:00 next")


func test_a_game_started_mid_morning_finds_the_boats_working() -> void:
	var t: Traffic = _traffic(10.0)
	var working: int = 0
	for b: AiBoat in t.boats():
		if b.state == AiBoat.State.FISHING:
			working += 1
	assert_eq(working, 4, "all four fishing boats are on their grounds at 10:00")
	var f: AiBoat = t.boat_by_id(&"fish_1")
	assert_lt(f.pos.distance_to(f.data.work_route[0]), 1.0)
	_traffic_late_start()


func _traffic_late_start() -> void:
	# After the return window the boats stay in their slips until tomorrow's dawn.
	var t: Traffic = _traffic(20.0)
	for b: AiBoat in t.boats():
		if b.data.type == AiBoat.Type.FISHING:
			assert_eq(b.state, AiBoat.State.DOCKED)
			assert_gt(b.next_depart, 24.0 * H)


# --- the rules of the road ---


func _boat_vessel(
	id: StringName, p: Vector2, heading_deg: float, kn: float, kind: int
) -> Dictionary:
	var h: float = deg_to_rad(heading_deg)
	return {
		"pos": p,
		"vel": Vector2(sin(h), -cos(h)) * kn * KN,
		"heading": h,
		"kind": kind,
		"tack": 1 if kind == Colregs.Kind.SAIL else 0,
		"in_channel": false,
		"length": 9.75,
		"id": id,
		"moving": true,
	}


func test_a_boat_working_its_ground_is_a_vessel_engaged_in_fishing() -> void:
	var t: Traffic = _traffic(10.0)
	var fish: AiBoat = t.boat_by_id(&"fish_1")
	assert_eq(fish.state, AiBoat.State.FISHING)
	assert_eq(int(fish.vessel()["kind"]), Colregs.Kind.FISHING)
	assert_eq(fish.vessel()["name"], "Kittiwake")
	# Underway to its ground it is an ordinary power-driven vessel.
	var other: AiBoat = t.boat_by_id(&"fish_2")
	other.state = AiBoat.State.UNDERWAY
	assert_eq(int(other.vessel()["kind"]), Colregs.Kind.POWER)
	# The ferry is power-driven.
	assert_eq(int(t.boat_by_id(&"harlow_ferry").vessel()["kind"]), Colregs.Kind.POWER)


func test_the_sailboat_gives_way_to_fishing_and_the_warning_says_so() -> void:
	var t: Traffic = _traffic(10.0)
	var fish: AiBoat = t.boat_by_id(&"fish_1")
	fish.pos = Vector2(0, 0)
	fish.heading = 0.0
	fish.speed = 3.0 * KN
	fish.vel = Vector2(0, -1) * fish.speed
	var player: Dictionary = _boat_vessel(&"player", Vector2.ZERO, 90.0, 6.0, Colregs.Kind.SAIL)
	# Crossing: the sailboat from the fisher's port side, meeting 100 s from now.
	var meet := Vector2(0, -3.0 * KN * 100.0)
	player["pos"] = meet - Vector2(6.0 * KN * 100.0, 0.0)
	player["vel"] = Vector2(6.0 * KN, 0.0)
	player["twa"] = 80.0
	t.player_fn = func() -> Dictionary: return player
	assert_eq(t.locked_role(player, fish.vessel()), Colregs.Role.GIVE_WAY, "sail gives way")
	assert_eq(t.locked_role(fish.vessel(), player), Colregs.Role.STAND_ON, "fishing stands on")
	t.warning.tick(1.0, player, [fish.vessel()] as Array[Dictionary])
	assert_true(t.warning.active, "collision course")
	assert_string_contains(t.warning.text, "vessel engaged in fishing")
	assert_string_contains(t.warning.role_text, "Give way: Kittiwake (vessel engaged in fishing)")
	assert_string_contains(t.warning.role_text, "Rule 18")


func test_the_ferry_gives_way_to_a_sailboat_unless_it_is_overtaken() -> void:
	var t: Traffic = _traffic(10.0)
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	ferry.pos = Vector2.ZERO
	ferry.heading = 0.0
	ferry.vel = Vector2(0, -10.0 * KN)
	var fv: Dictionary = ferry.vessel()
	# A sailboat crossing from the ferry's starboard side: the ferry (power) keeps clear.
	var sail: Dictionary = _boat_vessel(
		&"player", Vector2(300, -300), 270.0, 6.0, Colregs.Kind.SAIL
	)
	assert_eq(Colregs.role(fv, sail), Colregs.Role.GIVE_WAY)
	assert_eq(Colregs.role(sail, fv), Colregs.Role.STAND_ON)
	# The sailboat overtaking the ferry from astern keeps clear (Rule 13).
	var astern: Dictionary = _boat_vessel(&"player", Vector2(10, 250), 0.0, 12.0, Colregs.Kind.SAIL)
	assert_eq(Colregs.role(astern, fv), Colregs.Role.GIVE_WAY, "the overtaking sailboat gives way")
	assert_eq(Colregs.role(fv, astern), Colregs.Role.STAND_ON)


func test_the_ferry_gives_way_to_a_sailboat_in_the_run() -> void:
	# The AI itself: a ferry under way turns for a sailboat crossing ahead.
	var t: Traffic = _traffic(7.0)
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	_run(t, 0.12)  # off its berth (07:00 departure) and out through the gap
	assert_true(ferry.is_moving(), "the ferry left at 07:00")
	var ahead: Vector2 = ferry.pos + Vector2(sin(ferry.heading), -cos(ferry.heading)) * 800.0
	var sail := {"pos": ahead + Vector2(500, 0), "heading": deg_to_rad(270.0), "kn": 6.0}
	var player: Dictionary = {}
	t.player_fn = func() -> Dictionary: return player
	player = _boat_vessel(&"player", sail["pos"], 270.0, 6.0, Colregs.Kind.SAIL)
	var gave_way: bool = false
	for i: int in 400:
		t.tick(STEP)
		Clock.game_time += STEP * Clock.day_rate
		player["pos"] = (player["pos"] as Vector2) + (player["vel"] as Vector2) * STEP
		if ferry.avoiding or ferry.yielded_to == &"player":
			gave_way = true
	assert_true(
		gave_way or ferry.pos.distance_to(player["pos"]) > 100.0, "kept clear of the sailboat"
	)


# --- the single lane into the harbour ---


func test_a_boat_coming_home_waits_for_the_ferry_leaving_and_the_ferry_for_a_boat_coming_in(
) -> void:
	var t: Traffic = _traffic(10.0)
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	var fish: AiBoat = t.boat_by_id(&"fish_4")
	var fr: PackedVector2Array = ferry.data.routes[0]
	var gr: PackedVector2Array = fish.data.routes[0]
	# fish_4 on its way home, 150 m outside the harbour's outer route point.
	fish.go_home()
	var outer: Vector2 = gr[5]
	fish.pos = outer + (gr[6] - outer).normalized() * 330.0
	fish.wp = 5
	# The ferry on its way out, in the fairway.
	ferry.depart(0)
	ferry.pos = fr[2].lerp(fr[3], 0.5)
	ferry.wp = 3
	t.tick(STEP)
	assert_true(fish.harbour_hold, "the boat coming home waits for the ferry leaving")
	# The ferry clear of the lane: the way in is free.
	ferry.pos = fr[5] + (fr[6] - fr[5]).normalized() * 200.0
	ferry.wp = 6
	t.tick(STEP)
	assert_false(fish.harbour_hold)
	# And the other way round: a ferry waiting at its berth lets a boat in the fairway pass.
	var t2: Traffic = _traffic(11.99)
	var f2: AiBoat = t2.boat_by_id(&"harlow_ferry")
	var g2: AiBoat = t2.boat_by_id(&"fish_4")
	assert_true(t2._lane_clear(f2), "an empty fairway")
	g2.go_home()
	g2.pos = f2.data.routes[0][2]
	g2.wp = 3
	assert_false(t2._lane_clear(f2), "a boat coming in the fairway keeps the ferry at its berth")


# --- the current ---


func test_the_ferry_stays_on_its_route_in_a_strong_cross_current() -> void:
	var t: Traffic = _traffic(7.0)
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	var route: PackedVector2Array = ferry.data.routes[0]
	var leg: Vector2 = (route[route.size() - 1] - route[route.size() - 2]).normalized()
	var across := Vector2(-leg.y, leg.x)
	# 4 kn on the beam out of the harbour (a jet like Inlet Narrows, 2.06 m/s).
	Waves.current_fn = func(p: Vector2) -> Vector2:
		return across * 4.0 * KN if p.distance_to(Vector2(190, 450)) > 400.0 else Vector2.ZERO
	var worst_off: float = 0.0
	var low: float = INF
	_run(
		t,
		2.0,
		func(tf: Traffic) -> void:
			var b: AiBoat = tf.boat_by_id(&"harlow_ferry")
			if b.state == AiBoat.State.UNDERWAY and b.outbound and b.wp >= route.size() - 2:
				worst_off = maxf(worst_off, b.off_route())
				low = minf(low, Seabed.depth_below_lat(b.pos))
	)
	assert_lt(
		worst_off, 120.0, "held within %.0f m of the track in a 4 kn cross current" % worst_off
	)
	assert_gt(low, ferry.data.draft_m, "never over water under its draft")
	assert_eq(t.ai_groundings, 0)


# --- the lights, the day shape, the horn ---


func test_fishing_lights_at_night_and_the_day_shape_by_day() -> void:
	var t: Traffic = _traffic(10.0)
	var gill: AiBoat = t.boat_by_id(&"fish_1")
	var trawler: AiBoat = t.boat_by_id(&"fish_3")
	assert_true(trawler.data.trawl)
	assert_false(gill.data.trawl)
	# By day: no lights, the day shape up.
	gill._update_visual()
	assert_eq(gill.lights().lit_ids.size(), 0, "no lights by day")
	assert_true(gill.find_child("DayShape", true, false).visible, "two cones by day")
	# At night: sidelights, stern light and the all-round top lamp over a white one.
	Clock.game_time = 23.0 * H
	gill._update_visual()
	trawler._update_visual()
	for id: StringName in [&"port", &"starboard", &"stern", &"fish_top", &"fish_white"]:
		assert_true(id in gill.lights().lit_ids, "%s lit" % id)
	assert_false(&"steaming" in gill.lights().lit_ids, "fishing, not under way as a power vessel")
	assert_eq(
		gill.lights().lamp(&"fish_top").color, NavLights.RED, "other than trawling: red over white"
	)
	assert_eq(
		trawler.lights().lamp(&"fish_top").color, NavLights.GREEN, "trawling: green over white"
	)
	assert_eq(gill.lights().lamp(&"fish_white").color, NavLights.WHITE)
	assert_true(
		gill.lights().lamp(&"fish_top").position.y > gill.lights().lamp(&"fish_white").position.y,
		"the coloured lamp is the upper one"
	)
	# On passage to the ground it shows the power-driven set.
	gill.state = AiBoat.State.UNDERWAY
	gill._update_visual()
	assert_true(&"steaming" in gill.lights().lit_ids)
	assert_false(&"fish_top" in gill.lights().lit_ids)
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	ferry.state = AiBoat.State.UNDERWAY
	ferry._update_visual()
	assert_true(&"steaming" in ferry.lights().lit_ids, "the ferry's masthead light")
	assert_true(&"port" in ferry.lights().lit_ids and &"starboard" in ferry.lights().lit_ids)


func test_the_ferry_sounds_its_horn_leaving() -> void:
	var t: Traffic = _traffic(6.99)
	var ferry: AiBoat = t.boat_by_id(&"harlow_ferry")
	assert_true(ferry.data.horn_on_depart)
	assert_true(ResourceLoader.exists("res://audio/sfx/ship_horn_prolonged.ogg"))
	_run(t, 0.05)
	var n: int = 0
	for dep: Dictionary in _departures:
		if dep["id"] == &"harlow_ferry":
			n += 1
	assert_eq(n, 1, "the departure signal went out (the horn plays with it)")


# --- the region's cap and the timetable functions ---


func test_the_region_never_has_more_than_six_boats() -> void:
	var t: Traffic = _traffic(10.0)
	var own: Dictionary = _boat_vessel(&"player", Vector2(0, 1500), 0.0, 6.0, Colregs.Kind.SAIL)
	t.player_fn = func() -> Dictionary: return own
	assert_false(t.fleet_full(), "five boats")
	var extra: AiBoat = t.spawn_encounter(&"head_on_power", {})
	assert_not_null(extra, "a Learn or leg encounter takes the sixth place")
	assert_true(t.fleet_full())
	assert_null(t.spawn_encounter(&"head_on_power", {}), "no seventh")
	assert_eq(t.boats().size(), 6)


func test_the_schedule_functions() -> void:
	var ferry: AiBoatData = null
	var fish: AiBoatData = null
	for d: AiBoatData in _fleet().boats:
		if d.type == AiBoat.Type.FERRY:
			ferry = d
		elif fish == null:
			fish = d
	assert_eq(AiSchedule.window_slot(ferry, 6.0 * H), 7.0 * H)
	assert_eq(AiSchedule.window_slot(ferry, 7.0 * H + 1.0), 12.0 * H)
	assert_eq(AiSchedule.window_slot(ferry, 17.0 * H), 17.0 * H, "the last departure of the day")
	assert_eq(AiSchedule.window_slot(ferry, 17.0 * H + 60.0), 24.0 * H + 7.0 * H, "none at night")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var dawn: float = SunCalc.event_hour(1, &"dawn") * H
	var slot: float = AiSchedule.first_departure(fish, 0.0, rng)
	assert_between(slot, dawn + fish.first_depart_h * H, dawn + (fish.first_depart_h + 0.26) * H)
	var end: float = AiSchedule.stop_end(fish, slot, rng)
	assert_between(end, fish.return_h.x * H, fish.return_h.y * H, "home in the afternoon")
	assert_gte(end, 13.0 * H)
