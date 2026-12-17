extends GutTest
## Issue #17: the leg planner. Cadence, no repeats, quiet zones, weather, night, Learn and
## passage, species and seasons, natural spawns, and the placement and safety of each kind.
## Stub sources (a BoatPhysics, an Autopilot with a destination, the sun and weather); the Calder
## Islands or the Northern Sound for placement.

const KN: float = 0.514444
const DT: float = 1.0 / 30.0
const BOAT_CONFIG: String = "res://data/boats/sloop32_physics.tres"
const NORTH: String = "res://data/regions/northwest.tres"


class StubKinds:
	extends EncounterKinds

	func _init(p: LegPlanner) -> void:
		super(p)

	func allowed(_kind: StringName, _force: bool = false) -> bool:
		return true

	func start(kind: StringName, _force: bool = false) -> Dictionary:
		return {"kind": kind, "at": planner.boat_pos()}


var _boat: BoatPhysics
var _ap: Autopilot
var _anchor: Anchor
var _sun: float = 1.0
var _stormy: bool = false
var _saved_time: float = 0.0
var _saved_seed: int = 0
var _saved_mode: StringName = &"cruise"
var _region: RegionData
var _bird_boat: Node3D


func before_all() -> void:
	_region = load(RegionIndex.default_path()) as RegionData


func before_each() -> void:
	_saved_time = Clock.game_time
	_saved_seed = Game.seed
	_saved_mode = Game.mode
	Game.mode = &"cruise"
	Clock.game_time = 10.0 * 3600.0
	Clock.passage_factor = 1
	Clock.paused = false
	_sun = 1.0
	_stormy = false
	_boat = BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)
	_ap = autofree(Autopilot.new())
	_anchor = autofree(Anchor.new())
	_bird_boat = Node3D.new()
	add_child_autofree(_bird_boat)
	Seabed.unload()
	ContactWorld.clear()
	Wind.main = Wind.new(3, 0.0, 3.0 * KN, 0.0)


func after_each() -> void:
	Clock.game_time = _saved_time
	Clock.passage_factor = 1
	Game.seed = _saved_seed
	Game.mode = _saved_mode
	Seabed.unload()
	ContactWorld.clear()
	Wind.main = null


# ---------------------------------------------------------------- helpers


func _place(p: Vector2, heading: float, kn: float) -> void:
	_boat.pos = p
	_boat.heading = heading
	_boat.u = kn * KN
	_boat.v = 0.0
	_bird_boat.position = Vector3(p.x, 0.0, p.y)
	_bird_boat.rotation = Vector3(0.0, -heading, 0.0)


func _go_to(p: Vector2) -> void:
	_ap.set_destination(p, &"point")


func _planner(stub: bool = true, ml: MarineLife = null, birds: Birds = null) -> LegPlanner:
	var lp := LegPlanner.new()
	lp.boat = _boat
	lp.autopilot = _ap
	lp.anchor = _anchor
	lp.marine = ml
	lp.birds = birds
	lp.sun_elevation_source = func() -> float: return _sun
	lp.stormy_source = func() -> bool: return _stormy
	lp.active = true
	if stub:
		lp.kinds = StubKinds.new(lp)
	add_child_autofree(lp)
	lp.setup()
	return lp


func _ml() -> MarineLife:
	var ml := MarineLife.new()
	add_child_autofree(ml)
	ml.set_process(false)
	ml.boat = _boat
	ml.fx.sounds = false
	ml.sun_elevation_source = func() -> float: return _sun
	ml.setup()
	return ml


func _birds() -> Birds:
	var b := Birds.new()
	add_child_autofree(b)
	b.set_process(false)
	b.boat = _bird_boat
	b.sun_elevation_source = func() -> float: return _sun
	b.setup([] as Array[Island])
	return b


func _traffic() -> Traffic:
	var t := Traffic.new()
	add_child_autofree(t)
	t.player_fn = _vessel
	return t


func _vessel() -> Dictionary:
	return {
		"pos": _boat.pos,
		"vel": _boat.world_velocity(),
		"heading": _boat.heading,
		"kind": Colregs.Kind.SAIL,
		"tack": 1,
		"in_channel": false,
		"length": 10.0,
		"wind_from": 0.0,
		"twa": angle_difference(_boat.heading, 0.0),
		"id": Traffic.PLAYER_ID,
		"moving": true,
	}


## Frames of `dt` for `seconds`; the boat sails on at its speed when `move`.
func _frames(lp: LegPlanner, seconds: float, dt: float = DT, move: bool = false) -> void:
	for i: int in roundi(seconds / dt):
		if move:
			_boat.pos += _boat.world_velocity() * dt
		lp.frame(dt)


## The entrance points of two cargo docks.
func _ent(a: StringName, b: StringName) -> Array[Vector2]:
	var e: Dictionary = RouteMarks.dock_entrances(_region)
	return [e[a][0], e[b][0]]


## An open-water point (the middle of Port Calder - Isla Verde, 600 m from any other shore).
func _open_water() -> Vector2:
	var e: Array[Vector2] = _ent(&"port_calder_cargo", &"isla_verde_dock")
	return e[0].lerp(e[1], 0.5)


static func _bearing(a: Vector2, b: Vector2) -> float:
	var d: Vector2 = b - a
	return atan2(d.x, -d.y)


# ---------------------------------------------------------------- cadence


func test_cadence_first_and_gaps() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner()
	var c: EncounterConfig = lp.config
	_frames(lp, 3600.0)
	assert_gte(lp.history.size(), 11, "an hour gives 11 or more (%d)" % lp.history.size())
	var first: float = float(lp.history[0]["real_s"])
	assert_between(first, c.first_s.x, c.first_s.y + DT * 2.0, "first %.1f s" % first)
	for i: int in range(1, lp.history.size()):
		var gap: float = float(lp.history[i]["real_s"]) - float(lp.history[i - 1]["real_s"])
		assert_between(gap, c.gap_s.x - DT, c.gap_s.y + DT * 2.0, "gap %d: %.1f s" % [i, gap])
	gut.p("cadence: %d encounters in 60 min" % lp.history.size())


func test_cadence_in_frames_whatever_the_passage_factor() -> void:
	var runs: Array = []
	for pf: int in [1, 4]:
		Clock.passage_factor = pf
		_place(Vector2.ZERO, 0.0, 6.0)
		_go_to(Vector2(0.0, -60000.0))
		var lp: LegPlanner = _planner()
		_frames(lp, 18000.0 / 60.0, 1.0 / 60.0)
		var h: Array = []
		for e: Dictionary in lp.history:
			h.append([e["kind"], snappedf(float(e["real_s"]), 0.001)])
		runs.append(h)
	assert_false((runs[0] as Array).is_empty(), "encounters in 18,000 frames")
	assert_eq(runs[0], runs[1], "the same history at passage factor 1 and 4")


func test_never_the_same_kind_twice() -> void:
	var total: int = 0
	for s: int in 5:
		Game.seed = 4000 + s * 17
		_place(Vector2.ZERO, 0.0, 6.0)
		_go_to(Vector2(0.0, -900000.0))
		var lp: LegPlanner = _planner()
		while lp.history.size() < 40:
			_frames(lp, 60.0, 0.25)
		for i: int in range(1, lp.history.size()):
			assert_ne(lp.history[i]["kind"], lp.history[i - 1]["kind"], "seed %d #%d" % [s, i])
		total += lp.history.size()
	assert_gte(total, 200, "200 encounters over 5 seeds")


## A kind unseen for overdue_after encounters goes first: with all five overdue at worst one after
## the other, none is away for longer than overdue_after + the number of kinds.
func test_no_kind_stays_away_for_long() -> void:
	for s: int in 5:
		Game.seed = 900 + s * 31
		var lp: LegPlanner = _planner()
		var away: Dictionary = {}
		var worst: int = 0
		for i: int in 200:
			assert_true(lp._try_start(), "something starts")
			for k: StringName in LegPlanner.KINDS:
				away[k] = 0 if k == lp.last_kind else int(away.get(k, 0)) + 1
				worst = maxi(worst, int(away[k]))
		var most: int = lp.config.overdue_after + LegPlanner.KINDS.size()
		assert_lte(worst, most, "seed %d: at most %d encounters away" % [s, most])


func test_retry_then_a_new_gap() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner()
	lp.last_kind = &"birds"
	lp.kinds = EncounterKinds.new(lp)  # no sources: nothing can start
	_frames(lp, lp.config.first_s.y + lp.config.give_up_s + 5.0, 0.1)
	assert_true(lp.history.is_empty(), "nothing started")
	assert_gt(lp.next_in_s(), lp.config.gap_s.x - 10.0, "gave up and rolled a new gap")


# ---------------------------------------------------------------- quiet


func test_quiet_zones_name_the_reason() -> void:
	Seabed.load_region(_region)
	var dock: DockData = null
	for d: DockData in _region.docks:
		if d.id == &"palm_cay_dock":
			dock = d
	var a: float = deg_to_rad(dock.heading_deg)
	var out := Vector2(sin(a), -cos(a))
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner()
	_place(dock.position + out * 350.0, a, 6.0)
	assert_eq(lp.quiet_reason(), &"harbour", "350 m from a dock")
	_place(_open_water(), 0.0, 6.0)
	assert_eq(lp.quiet_reason(), &"", "open water")
	# Inside a dock zone (the docking sequence's zones).
	var seq: DockingSequence = autofree(DockingSequence.new())
	var zone: DockZone = autofree(DockZone.new())
	zone.inside = true
	seq.zones.append(zone)
	lp.docking = seq
	assert_eq(lp.quiet_reason(), &"harbour", "inside a dock zone")
	zone.inside = false
	seq.state = DockingSequence.State.DOCKED
	assert_eq(lp.quiet_reason(), &"harbour", "docked")
	assert_false(lp.on_leg(), "docked: not on a leg")
	seq.state = DockingSequence.State.NONE
	_anchor.state = Anchor.State.SET
	assert_eq(lp.quiet_reason(), &"harbour", "anchored")
	_anchor.state = Anchor.State.UP
	_place(_open_water(), 0.0, 1.5)
	assert_eq(lp.quiet_reason(), &"slow", "1.5 kn")
	_place(_open_water(), 0.0, 6.0)
	_go_to(_open_water() + Vector2(0.0, -90.0 * 6.0 * KN))
	assert_eq(lp.quiet_reason(), &"eta", "90 s from the destination")
	_ap.clear_destination()
	assert_eq(lp.quiet_reason(), &"off", "no destination")
	assert_false(lp.on_leg())
	# 100 m from a lateral mark well away from the harbours.
	var best: MarkData = null
	var best_d: float = 0.0
	for m: MarkData in _region.marks:
		if m.channel_id == &"":
			continue
		var d: float = _quiet_distance(lp, m.position)
		if d > best_d:
			best_d = d
			best = m
	_go_to(Vector2(0.0, -60000.0))
	_place(best.position + Vector2(100.0, 0.0), 0.0, 6.0)
	assert_true(lp.quiet_reason() in [&"channel", &"harbour"], "100 m from a lateral mark")
	# 450 m from the dock (where nothing else is within quiet_m): it starts.
	var found: bool = false
	for k: int in 72:
		var q: Vector2 = dock.position + Vector2.from_angle(TAU * k / 72.0) * 450.0
		_place(q, a, 6.0)
		if Seabed.depth(q) > 3.0 and lp.quiet_reason() == &"":
			found = true
			break
	assert_true(found, "a point 450 m from every dock is not quiet")
	_frames(lp, lp.config.first_s.y + 1.0)
	assert_eq(lp.history.size(), 1, "an encounter started")


func _quiet_distance(lp: LegPlanner, p: Vector2) -> float:
	var best: float = INF
	for d: DockData in _region.docks:
		best = minf(best, d.position.distance_to(p))
	for an: AnchorageData in _region.anchorages:
		best = minf(best, an.position.distance_to(p))
	return best if lp != null else best


func test_nothing_starts_while_quiet() -> void:
	Seabed.load_region(_region)
	_place(_open_water(), 0.0, 1.5)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner()
	_frames(lp, 400.0, 0.1)
	assert_true(lp.history.is_empty(), "too slow: nothing")
	assert_eq(lp.next_in_s(), INF, "no leg open")


func test_weather() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	var birds: Birds = _birds()
	_place(_open_water(), 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(false, ml, birds)
	lp.traffic = _traffic()
	_stormy = true
	assert_eq(lp.quiet_reason(), &"weather", "stormy")
	assert_true(lp.eligible().is_empty(), "nothing in a storm")
	_frames(lp, 200.0, 0.5)
	assert_true(lp.history.is_empty(), "nothing started in a storm")
	_stormy = false
	ml.weather_index_source = func() -> int: return 3  # rain
	var el: Array[StringName] = lp.eligible()
	for k: StringName in el:
		if k in [&"dolphins", &"whale"]:
			var id: StringName = &"dolphin" if k == &"dolphins" else lp.kinds.whale_species()
			assert_true(ml.allowed_now(ml.species(id)), "%s allows rain" % k)
	assert_true(el.has(&"birds") and el.has(&"boat"), "birds and boats in rain: %s" % [el])
	ml.weather_index_source = func() -> int: return 5  # hurricane
	assert_false(lp.eligible().has(&"dolphins"), "no dolphins in a hurricane")


func test_night_only_lit_things() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	var birds: Birds = _birds()
	_sun = deg_to_rad(-20.0)
	_place(_open_water(), 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(false, ml, birds)
	lp.traffic = _traffic()
	assert_eq(lp.eligible(), [&"boat"] as Array[StringName], "at night only a boat")
	_frames(lp, 600.0, 0.5, true)
	for e: Dictionary in lp.history:
		assert_true(e["kind"] in [&"boat", &"buoy"], "night: %s" % e["kind"])
	assert_true(lp.force(&"birds"), "force still works at night (debug)")


func test_learn_and_passage_hold() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner()
	Game.mode = &"learn"
	assert_eq(lp.quiet_reason(), &"learn")
	_frames(lp, 400.0, 0.5)
	assert_true(lp.history.is_empty(), "nothing in Learn")
	var lesson := LessonData.new()
	lesson.leg_encounters = true
	lp.lesson = lesson
	assert_eq(lp.quiet_reason(), &"", "a lesson that asks for it")
	Game.mode = &"cruise"
	lp.lesson = null
	var pass_node: Passage = autofree(Passage.new())
	lp.passage = pass_node
	_frames(lp, 30.0, 0.5)
	var before: float = lp.next_in_s()
	pass_node.active = true
	assert_eq(lp.quiet_reason(), &"passage")
	_frames(lp, 400.0, 0.5)
	assert_true(lp.history.is_empty(), "nothing during a passage")
	assert_almost_eq(lp.next_in_s(), before, 0.01, "the countdown holds")
	var off: LegPlanner = _planner()
	off.active = false
	_frames(off, 400.0, 0.5)
	assert_true(off.history.is_empty(), "a World that did not ask: nothing")
	assert_eq(off.quiet_reason(), &"off")


# ---------------------------------------------------------------- species


func test_species_and_seasons_by_region() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	var lp: LegPlanner = _planner(false, ml, _birds())
	_place(_open_water(), 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	assert_eq(MarineLife.season(), "dry", "day 60")
	assert_true(lp.kinds.allowed(&"whale"), "Calder: a whale in the dry season")
	assert_eq(lp.kinds.hunter(), &"dolphin", "Calder: dolphins hunt the bait ball")
	Clock.game_time += 140.0 * 86400.0  # day 200: wet
	assert_false(lp.kinds.allowed(&"whale"), "Calder: no whale on day 200 (wet)")
	Clock.game_time -= 140.0 * 86400.0
	Seabed.load_region(load(NORTH) as RegionData)
	assert_false(lp.kinds.allowed(&"dolphins", true), "the Sound: never dolphins")
	assert_eq(lp.kinds.hunter(true), &"harbor_seal", "the Sound: seals hunt the bait ball")
	assert_eq(lp.kinds.bird_kind(), BirdMesh.Kind.GULL, "the Sound: gulls only")
	Clock.game_time += 140.0 * 86400.0  # day 200: northern summer
	assert_eq(lp.kinds.whale_species(), &"humpback", "summer: a humpback")
	Clock.game_time += 150.0 * 86400.0  # day 350: winter
	assert_eq(lp.kinds.whale_species(), &"orca", "winter: an orca")


func test_natural_spawns_count_and_planned_ones_are_tagged() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	_place(_open_water(), 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(true, ml)
	var natural: Array[int] = [0]
	var planned: Array[int] = [0]
	ml.spawned.connect(func(_s: StringName, _n: int) -> void: natural[0] += 1)
	ml.planned_spawned.connect(
		func(_s: StringName, _n: int, tag: StringName) -> void:
			planned[0] += 1 if tag == &"leg" else 0
	)
	_frames(lp, 5.0)
	ml.force_spawn(&"dolphin", _boat.pos + Vector2(200.0, 0.0))
	assert_eq(lp.history.size(), 1, "a natural pod on a leg counts")
	assert_true(bool(lp.history[0]["natural"]), "marked natural")
	assert_eq(lp.last_kind, &"dolphins")
	assert_gte(lp.next_in_s(), lp.config.gap_s.x - 0.01, "the countdown reset")
	var pod: Array[Animal] = ml.spawn_planned(&"dolphin", _boat.pos + Vector2(-200.0, 0.0), &"leg")
	assert_eq(natural[0], 1, "a planned spawn never fires spawned")
	assert_eq(planned[0], 1, "planned_spawned fired")
	assert_eq(ml.group_tag(pod[0]), &"leg", "tagged")
	assert_eq(lp.history.size(), 1, "not counted as natural")


# ---------------------------------------------------------------- placement


## Port Calder - Saltwind (the ticket named Palm Cay; after #114 no water 350-700 m from
## that leg's middle is 50 m deep and 550 m from land: see the ticket's build notes).
func test_forced_whale_mid_leg_deep_and_off_land() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	var e: Array[Vector2] = _ent(&"port_calder_cargo", &"saltwind_dock")
	_place(e[0].lerp(e[1], 0.5), _bearing(e[0], e[1]), 6.0)
	_ap.set_destination(e[1], &"dock", &"saltwind_dock")
	var lp: LegPlanner = _planner(false, ml)
	assert_true(lp.force(&"whale"), "a whale")
	var at: Vector2 = lp.current["at"]
	var d: float = at.distance_to(_boat.pos)
	assert_between(d, 349.0, 701.0, "350-700 m off (%.0f)" % d)
	assert_gte(Seabed.depth(at), 50.0, "at least 50 m deep")
	assert_gte(ml.habitat.land_distance(at), 550.0, "at least 550 m from land")
	# Ten minutes steering straight at it.
	var closest: float = INF
	for i: int in roundi(600.0 / DT):
		var w: Animal = null
		for a: Animal in ml.active():
			if a.species.id == lp.current.get("species", &"humpback"):
				w = a
		if w == null:
			break
		_boat.heading = _bearing(_boat.pos, w.xz())
		_boat.pos += _boat.world_velocity() * DT
		ml.step(DT)
		closest = minf(closest, ml.hull_distance(w.xz()))
	assert_gte(closest, 99.0, "never within 100 m (%.1f)" % closest)


func test_forced_dolphins_at_a_suitable_point() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	_place(_open_water(), 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(false, ml)
	assert_true(lp.force(&"dolphins"))
	var at: Vector2 = lp.current["at"]
	assert_true(ml.suitable(ml.species(&"dolphin"), at), "a suitable point")
	assert_between(at.distance_to(_boat.pos), 149.0, 301.0, "150-300 m abeam")
	assert_eq(ml.planned_count(), 1)


func test_forced_boat_crosses_clear() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(false)
	var t: Traffic = _traffic()
	lp.traffic = t
	assert_true(lp.force(&"boat"), "a boat")
	var b: AiBoat = lp.current["boat"]
	var miss: float = float(lp.current["miss_m"])
	var closest: float = INF
	var warned: bool = false
	for i: int in roundi(400.0 / 0.1):
		_boat.pos += _boat.world_velocity() * 0.1
		t.tick(0.1)
		if not is_instance_valid(b):
			break
		closest = minf(closest, b.pos.distance_to(_boat.pos))
		warned = warned or t.warning.active
	gut.p("boat: aimed at %.0f m, passed at %.0f m" % [miss, closest])
	assert_between(closest, miss * 0.85, miss * 1.15, "CPA near its aim (200-300 m)")
	assert_between(closest, 170.0, 330.0)
	assert_false(warned, "no collision warning")
	assert_eq(t.ai_contacts, 0)


func test_boat_takes_its_role_when_the_player_turns_toward_it() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(false)
	var t: Traffic = _traffic()
	lp.traffic = t
	assert_true(lp.force(&"boat"))
	var b: AiBoat = lp.current["boat"]
	t.tick(0.1)
	# The player turns onto a collision course (the AI's track through the player's position),
	# at 12 kn (motor-sailing hard) so that it can reach the crossing boat.
	var r: Vector2 = b.pos - _boat.pos
	var u: Vector2 = r.normalized()
	var s: float = 12.0 * KN
	_boat.u = s
	var va: Vector2 = b.vel
	var bq: float = va.dot(u)
	var k: float = -bq + sqrt(maxf(bq * bq - (va.length_squared() - s * s), 0.0))
	var vp: Vector2 = va + u * k
	_boat.heading = atan2(vp.x, -vp.y)
	var acted: bool = false
	for i: int in roundi(300.0 / 0.1):
		if not is_instance_valid(b):
			break
		_boat.pos += _boat.world_velocity() * 0.1
		t.tick(0.1)
		acted = acted or b.avoiding
	assert_true(acted, "the AI motorboat gives way to the player under sail")


func test_boat_never_runs_over_mount_ashby() -> void:
	Seabed.load_region(_region)
	var ashby: IslandData = _region.island(&"mount_ashby")
	var p: Vector2 = ashby.position + Vector2(0.0, ashby.radius_m + 450.0)
	_place(p, deg_to_rad(-55.0), 6.0)  # Ashby 55 deg on the starboard bow
	_go_to(p + Vector2(sin(-0.96), -cos(-0.96)) * 20000.0)
	var lp: LegPlanner = _planner(false)
	var t: Traffic = _traffic()
	lp.traffic = t
	var bad: Dictionary = t.plan_clear(
		{"distance_m": 1000.0, "angle_deg": 55.0, "miss_m": 250.0, "speed_kn": 8.0, "type": 1}
	)
	assert_false(
		t.run_clear(bad["start"], bad["heading"], bad["length_m"], 1.8),
		"the starboard run crosses Mount Ashby"
	)
	for k: int in 6:
		lp.kinds.rng.seed = 77 + k
		lp.current = {}
		lp.last_kind = &""
		if lp.force(&"boat"):
			var b: AiBoat = lp.current["boat"]
			var len_m: float = b.route[0].distance_to(b.route[b.route.size() - 1])
			assert_true(t.run_clear(b.route[0], b.heading, len_m, 1.8), "its run is clear")
			var rel: float = angle_difference(_boat.heading, _bearing(_boat.pos, b.route[0]))
			assert_lt(rel, 0.0, "placed on the other (port) side")
			t.remove_boat(b)


func test_forced_bait_ball_and_its_end() -> void:
	Seabed.load_region(_region)
	var ml: MarineLife = _ml()
	var birds: Birds = _birds()
	_place(_open_water(), 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner(false, ml, birds)
	var started: bool = false
	for k: int in 8:  # a few headings until the ring off the bow has 15-60 m water
		_place(_open_water(), k * PI / 4.0, 6.0)
		if lp.force(&"bait_ball"):
			started = true
			break
	assert_true(started, "a bait ball")
	if not started:
		return
	var ball: BaitBall = lp.current["ball"]
	assert_true(birds.flock_alive(ball.flock), "its flock")
	assert_gt(ball.hunters.size(), 0, "its hunters")
	assert_eq(ball.hunters[0].species.id, &"dolphin")
	assert_gt(ball.fish_count(), 39, "its fish")
	_boat.u = 0.0
	var most: int = 0
	var t: float = 0.0
	while t < ball.life_s + 31.0:
		ml.step(DT)
		birds.step(DT)
		lp.frame(DT)
		most = maxi(most, ml.group_count())
		t += DT
	assert_true(ball.done or not is_instance_valid(ball), "the ball ended")
	assert_false(birds.flock_alive(ball.flock), "the birds left")
	for a: Animal in ball.hunters:
		assert_true(not is_instance_valid(a) or a.done, "the hunters left")
	assert_lte(most, MarineLife.MAX_GROUPS + 1, "never over MAX_GROUPS + 1")
	assert_gt(ball.splashes, 10, "the surface boiled (%d splashes)" % ball.splashes)


func test_bait_ball_hunters_in_the_north_are_seals() -> void:
	var north := load(NORTH) as RegionData
	Seabed.load_region(north)
	Clock.game_time += 140.0 * 86400.0
	var ml: MarineLife = _ml()
	var lp: LegPlanner = _planner(false, ml, _birds())
	assert_eq(lp.kinds.hunter(), &"harbor_seal")
	assert_false(lp.kinds.allowed(&"dolphins"), "no dolphins kind")
	Clock.game_time -= 140.0 * 86400.0


func test_status_line() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var lp: LegPlanner = _planner()
	_frames(lp, 1.0)
	assert_string_starts_with(lp.status_line(), "legs on · next ")
	_place(Vector2.ZERO, 0.0, 1.0)
	assert_eq(lp.status_line(), "legs quiet: slow")


# ---------------------------------------------------------------- ice (#18)


func _ice_field(rect: Rect2, contact: bool = true) -> IceField:
	var f := IceField.new()
	f.setup(RegionData.new(), load("res://data/ice_config.tres") as IceConfig)
	f.contact_on = contact
	add_child_autofree(f)
	_ice_zone(f, rect)
	return f


## The zone as the cells of `rect` (metres), every cell in it.
func _ice_zone(f: IceField, rect: Rect2) -> void:
	var g: float = f.zone.grid_m
	var cx0: int = floori(rect.position.x / g)
	var cx1: int = ceili(rect.end.x / g) - 1
	var cy0: int = floori(rect.position.y / g)
	var cy1: int = ceili(rect.end.y / g) - 1
	var ix0: int = floori(float(cx0) / 64.0) * 64
	var words: int = (cx1 - ix0) / 64 + 1
	var rows: int = cy1 - cy0 + 1
	var bits := PackedInt64Array()
	bits.resize(words * rows)
	for y: int in rows:
		for x: int in range(cx0, cx1 + 1):
			bits[y * words + ((x - ix0) >> 6)] |= 1 << ((x - ix0) & 63)
	var thick := PackedInt64Array()
	thick.resize(words * rows)
	f.zone.set_grid(ix0, cy0, words, rows, bits, thick)


func test_ice_is_a_quiet_reason_within_warn_m_in_any_direction() -> void:
	var f: IceField = _ice_field(Rect2(1000.0, -500.0, 600.0, 1000.0))  # x 1000..1600, y -500..500
	var warn: float = f.config.warn_m
	_go_to(Vector2(-60000.0, 0.0))
	var lp: LegPlanner = _planner()
	lp.ice = f
	# Heading away from the zone, 450 m west of its edge: within warn_m, whatever the course.
	_place(Vector2(1000.0 - 450.0, 0.0), -PI * 0.5, 6.0)
	assert_eq(lp.quiet_reason(), &"ice", "450 m west, heading away")
	_place(Vector2(1000.0 - warn - 50.0, 0.0), -PI * 0.5, 6.0)
	assert_eq(lp.quiet_reason(), &"", "550 m west: clear")
	# Abeam of it: 450 m north of its north edge, heading along it.
	_place(Vector2(1300.0, -500.0 - 450.0), PI * 0.5, 6.0)
	assert_eq(lp.quiet_reason(), &"ice", "450 m north, running along it")
	_place(Vector2(1300.0, -500.0 - warn - 50.0), PI * 0.5, 6.0)
	assert_eq(lp.quiet_reason(), &"", "550 m north")
	# A diagonal: the distance is to the nearest cell corner, not along an axis.
	_place(Vector2(1000.0 - 330.0, -500.0 - 330.0), 0.0, 6.0)  # 467 m from the corner
	assert_eq(lp.quiet_reason(), &"ice", "467 m from the corner")
	_place(Vector2(1000.0 - 360.0, -500.0 - 360.0), 0.0, 6.0)  # 509 m
	assert_eq(lp.quiet_reason(), &"", "509 m from the corner")
	# Inside the zone.
	_place(Vector2(1300.0, 0.0), 0.0, 6.0)
	assert_eq(lp.quiet_reason(), &"ice", "inside")


func test_ice_is_not_a_reason_without_a_field_or_with_contact_off() -> void:
	_go_to(Vector2(-60000.0, 0.0))
	var lp: LegPlanner = _planner()
	_place(Vector2(1300.0, 0.0), -PI * 0.5, 6.0)
	assert_eq(lp.quiet_reason(), &"", "no field")
	lp.ice = _ice_field(Rect2(1000.0, -500.0, 600.0, 1000.0), false)
	assert_eq(lp.quiet_reason(), &"", "contact off")
	assert_true(lp.clear_of_quiet(Vector2(1300.0, 0.0)), "and placement is as before")
	_frames(lp, lp.config.first_s.y + 1.0)
	assert_eq(lp.history.size(), 1, "an encounter starts as before")


func test_an_encounter_waits_while_the_boat_is_near_the_ice() -> void:
	var f: IceField = _ice_field(Rect2(1000.0, -500.0, 600.0, 1000.0))
	_go_to(Vector2(-60000.0, 0.0))
	var lp: LegPlanner = _planner()
	lp.ice = f
	_place(Vector2(1000.0 - 450.0, 0.0), -PI * 0.5, 6.0)
	_frames(lp, lp.config.first_s.y + 60.0)
	assert_true(lp.history.is_empty(), "nothing starts within warn_m of the zone")
	assert_eq(lp.status_line(), "legs quiet: ice")


func test_nothing_is_placed_within_zone_pad_m_of_the_zone() -> void:
	var f: IceField = _ice_field(Rect2(1000.0, -500.0, 600.0, 1000.0))
	var pad: float = f.config.zone_pad_m
	var lp: LegPlanner = _planner()
	lp.ice = f
	assert_false(lp.clear_of_quiet(Vector2(1300.0, 0.0)), "inside")
	assert_false(lp.clear_of_quiet(Vector2(1000.0 - pad + 5.0, 0.0)), "5 m inside the pad")
	assert_true(lp.clear_of_quiet(Vector2(1000.0 - pad - 5.0, 0.0)), "5 m outside it")
	assert_false(
		lp.clear_of_quiet(Vector2(1300.0, -500.0 - pad + 5.0)), "north side, inside the pad"
	)
	assert_true(lp.clear_of_quiet(Vector2(1300.0, -500.0 - pad - 5.0)), "north side, outside it")
	# Every point the ring kinds (dolphins, birds, bait ball) pick keeps the pad. Boat at the
	# origin heading north; the zone's west half covers the cone ahead.
	_place(Vector2(0.0, 0.0), 0.0, 6.0)
	_ice_zone(f, Rect2(-2000.0, -2000.0, 2000.0, 2000.0))  # x < 0, north of the boat
	var found: int = 0
	for k: int in 40:
		lp.kinds.rng.seed = 100 + k
		var p: Vector2 = lp.kinds._ring_point(Vector2(150.0, 300.0), -90.0, 90.0, Callable(), false)
		if p.is_finite():
			found += 1
			assert_false(f.zone.within(p, pad - 1.0), "a ring point keeps the pad (%s)" % p)
			assert_gt(p.x, 0.0, "so it lies on the clear (east) side")
	gut.p("ring points found with the zone on the west: %d of 40" % found)
	assert_gt(found, 10, "the checks above really ran")
	_ice_zone(f, Rect2(-2000.0, -2000.0, 4000.0, 2000.0))  # all of the cone
	assert_false(
		lp.kinds._ring_point(Vector2(150.0, 300.0), -60.0, 60.0, Callable(), false).is_finite(),
		"all ice: none"
	)


func test_a_boat_encounter_keeps_its_whole_run_outside_the_zone_by_the_pad() -> void:
	_place(Vector2.ZERO, 0.0, 6.0)
	_go_to(Vector2(0.0, -60000.0))
	var f: IceField = _ice_field(Rect2(800.0, -6000.0, 3000.0, 12000.0))  # a wall to the east
	var pad: float = f.config.zone_pad_m
	var lp: LegPlanner = _planner(false)
	var t: Traffic = _traffic()  # no ice of its own: only the planner's field counts
	lp.traffic = t
	lp.ice = f
	var started: int = 0
	for k: int in 12:
		lp.kinds.rng.seed = 300 + k
		lp.current = {}
		lp.last_kind = &""
		if lp.force(&"boat"):
			started += 1
			var b: AiBoat = lp.current["boat"]
			var dir := Vector2(sin(b.heading), -cos(b.heading))
			var len_m: float = b.route[0].distance_to(b.route[b.route.size() - 1])
			assert_false(
				f.zone.line_within(b.route[0], dir, len_m, pad - 1.0), "the whole run clear of ice"
			)
			assert_false(f.zone.within(b.route[0], pad - 1.0), "and the start")
			t.remove_boat(b)
	gut.p("boat encounters started with a wall of ice to the east: %d of 12" % started)
	assert_gt(started, 0, "some start, so the checks above ran")
	# Control: with no ice every seed starts, so the wall is what refused the others.
	f.contact_on = false
	var free: int = 0
	for k: int in 12:
		lp.kinds.rng.seed = 300 + k
		lp.current = {}
		lp.last_kind = &""
		if lp.force(&"boat"):
			free += 1
			t.remove_boat(lp.current["boat"])
	gut.p("the same seeds with contact ice off: %d of 12" % free)
	assert_gt(free, started, "the wall refused some runs")
	f.contact_on = true
	# Ice both sides: every run reaches one of the walls.
	_ice_zone_both(f)
	for k: int in 6:
		lp.kinds.rng.seed = 400 + k
		lp.current = {}
		lp.last_kind = &""
		assert_false(lp.force(&"boat"), "no run is clear")


func _ice_zone_both(f: IceField) -> void:
	# two walls: x -3500..-500 and 500..3500 (the grid takes one rectangle: fill the rows)
	var g: float = f.zone.grid_m
	var cx0: int = floori(-3500.0 / g)
	var cx1: int = ceili(3500.0 / g) - 1
	var cy0: int = floori(-6000.0 / g)
	var cy1: int = ceili(6000.0 / g) - 1
	var ix0: int = floori(float(cx0) / 64.0) * 64
	var words: int = (cx1 - ix0) / 64 + 1
	var rows: int = cy1 - cy0 + 1
	var bits := PackedInt64Array()
	bits.resize(words * rows)
	for y: int in rows:
		for x: int in range(cx0, cx1 + 1):
			if absf((x + 0.5) * g) >= 500.0:
				bits[y * words + ((x - ix0) >> 6)] |= 1 << ((x - ix0) & 63)
	var thick := PackedInt64Array()
	thick.resize(words * rows)
	f.zone.set_grid(ix0, cy0, words, rows, bits, thick)


func test_run_clear_checks_the_zone_with_the_pad() -> void:
	var f: IceField = _ice_field(Rect2(1000.0, -500.0, 600.0, 1000.0))
	var pad: float = f.config.zone_pad_m
	var east: float = PI * 0.5
	assert_true(ClearCrossing.run_clear(Vector2(0.0, 0.0), east, 800.0, 1.8, f), "ends 200 m short")
	assert_false(ClearCrossing.run_clear(Vector2(0.0, 0.0), east, 900.0, 1.8, f), "ends in the pad")
	assert_false(ClearCrossing.run_clear(Vector2(0.0, 0.0), east, 3000.0, 1.8, f), "through it")
	# Alongside: a run due north 100 m west of the zone is in the pad; 160 m west is not.
	assert_false(ClearCrossing.run_clear(Vector2(1000.0 - 100.0, 800.0), 0.0, 2000.0, 1.8, f))
	assert_true(ClearCrossing.run_clear(Vector2(1000.0 - pad - 10.0, 800.0), 0.0, 2000.0, 1.8, f))
	assert_true(
		ClearCrossing.run_clear(Vector2(0.0, 0.0), east, 3000.0, 1.8), "no field: as before"
	)
	f.contact_on = false
	assert_true(ClearCrossing.run_clear(Vector2(0.0, 0.0), east, 3000.0, 1.8, f), "contact off")
