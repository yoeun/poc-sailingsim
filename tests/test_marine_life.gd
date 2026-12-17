extends GutTest
## Issue #61: marine life. Dolphins ride the bow, the spawn rules, whales keep clear, animals
## never touch the simulation, the reef fish schools and the meshes.

const KN: float = 0.514444
const DT: float = 1.0 / 30.0
const BOAT_CONFIG: String = "res://data/boats/sloop32_physics.tres"
## Issue #114: the spots in the layout after the islands moved closer (LayoutMap of the old ones,
## or new ones where the old rule no longer holds there).
const DOLPHIN_WATER := Vector2(1207.5, 235.5)  # 25 m, 380 m and more from land
const WHALE_WATER := Vector2(3857.5, -3867.5)  # 60 m, over 2 km from land
const WHALE_NEAR_LAND := Vector2(3000.0, -1200.0)  # 59 m, 1.2 km from land
const TURTLE_NEAR_CORAL := Vector2(-2012.5, 322.5)  # 7 m, Turtle Reef
const TURTLE_FAR := Vector2(307.5, -1442.5)  # 9 m, over 550 m from any coral
const LAGOON := Vector2(2032.5, 417.5)  # Blue Lagoon, 7 m of sand

var _region: RegionData
var _saved_game_time: float = 0.0
var _saved_day_rate: float = 12.0
var _boat: BoatPhysics
var _messages: Array[String] = []


func before_all() -> void:
	_region = load(RegionIndex.default_path()) as RegionData


func before_each() -> void:
	_saved_game_time = Clock.game_time
	_saved_day_rate = Clock.day_rate
	Clock.game_time = 10.0 * 3600.0
	Clock.passage_factor = 1
	_boat = BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Clock.game_time = _saved_game_time
	Clock.day_rate = _saved_day_rate
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	Seabed.unload()


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


func _ml(region: bool) -> MarineLife:
	if region:
		Seabed.load_region(_region)
	else:
		Seabed.unload()
	var ml := MarineLife.new()
	add_child_autofree(ml)
	ml.set_process(false)
	ml.boat = _boat
	ml.fx.sounds = false  # no voices left playing at exit
	ml.setup()
	return ml


func _place(p: Vector2, heading_deg: float, kn: float) -> void:
	_boat.pos = p
	_boat.heading = deg_to_rad(heading_deg)
	_boat.u = kn * KN
	_boat.v = 0.0


## Steps the boat (straight at its speed) and the marine life for `seconds`; on_tick(t) after
## each step.
func _run(ml: MarineLife, seconds: float, on_tick: Callable = Callable()) -> void:
	var t: float = 0.0
	for i: int in roundi(seconds / DT):
		_boat.pos += _boat.world_velocity() * DT
		Clock.game_time += DT * Clock.day_rate
		ml.step(DT)
		t += DT
		if on_tick.is_valid():
			on_tick.call(t)


# ---------------------------------------------------------------- dolphins


## Spec acceptance: force_spawn 300 m abeam while sailing at 6 kn: within 60 s a dolphin is
## within 6 m of the bow; the pod rides for 30-90 s, leaps at least once, and is gone within 3 min.
func test_dolphins_ride_the_bow() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	var ml: MarineLife = _ml(false)
	_place(Vector2.ZERO, 0.0, 6.0)
	var abeam: Vector2 = Vector2(cos(_boat.heading), sin(_boat.heading)) * 300.0
	var pod: Array[Animal] = ml.force_spawn(&"dolphin", _boat.pos + abeam)
	assert_between(pod.size(), 3, 6, "a pod of 3-6")
	var first: Array[float] = [INF]
	var last: Array[float] = [-INF]
	var gone: Array[float] = [INF]
	var tick := func(t: float) -> void:
		var bow: Vector2 = ml.bow()
		for a: Animal in pod:
			if not a.done and a.xz().distance_to(bow) <= 6.0:
				first[0] = minf(first[0], t)
				last[0] = t
		if ml.group_count(&"dolphin") == 0 and gone[0] == INF:
			gone[0] = t
	_run(ml, 180.0, tick)
	assert_lt(first[0], 60.0, "a dolphin at the bow within 60 s (%.1f s)" % first[0])
	var ride: float = last[0] - first[0]
	assert_between(ride, 30.0, 92.0, "rides 30-90 s (%.1f s)" % ride)
	var leaps: int = 0
	for a: Animal in pod:
		leaps += a.leaps
	gut.p(
		(
			"dolphins: at the bow %.1f s, rode %.1f s, %d leaps, gone %.1f s"
			% [first[0], ride, leaps, gone[0]]
		)
	)
	assert_gte(leaps, 1, "leaps at least once")
	assert_gte(ml.fx.splash_count, 1, "a splash on re-entry")
	assert_lt(gone[0], 180.0, "the pod is gone within 3 min (%.1f s)" % gone[0])


func test_dolphins_keep_clear_of_the_hull() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	var ml: MarineLife = _ml(false)
	_place(Vector2.ZERO, 30.0, 6.0)
	var pod: Array[Animal] = ml.force_spawn(&"dolphin", _boat.pos + Vector2(100.0, 0.0))
	var closest: Array[float] = [INF]
	_run(
		ml,
		120.0,
		func(_t: float) -> void:
			for a: Animal in pod:
				if not a.done:
					closest[0] = minf(closest[0], ml.hull_distance(a.xz()))
	)
	assert_gte(closest[0], 2.0 - 1e-3, "never inside 2 m of the hull (%.2f m)" % closest[0])


# ---------------------------------------------------------------- spawn rules


func test_no_spawns_in_stormy_weather() -> void:
	var ml: MarineLife = _ml(true)
	ml.spawn_roll_override = 1.0
	ml.weather_index_source = func() -> int: return Weather.STORMY_INDEX
	_place(DOLPHIN_WATER, 90.0, 0.0)
	_run(ml, 10.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(), 0, "nothing spawns in Stormy")
	ml.weather_index_source = func() -> int: return 3
	_run(ml, 3.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"dolphin"), 1, "dolphins in Rain")


func test_at_most_one_group_per_species() -> void:
	var ml: MarineLife = _ml(true)
	ml.spawn_roll_override = 1.0
	_place(DOLPHIN_WATER, 90.0, 0.0)
	var spawns: Array[StringName] = []
	ml.spawned.connect(func(sp: StringName, _n: int) -> void: spawns.append(sp))
	_run(ml, 20.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"dolphin"), 1, "one dolphin group")
	assert_eq(spawns.count(&"dolphin"), 1, "spawned once")
	assert_lte(ml.group_count(), MarineLife.MAX_GROUPS)


func test_turtles_only_near_coral() -> void:
	var ml: MarineLife = _ml(true)
	ml.spawn_roll_override = 1.0
	var turtle: SpeciesData = ml.species(&"sea_turtle")
	_place(TURTLE_FAR, 0.0, 0.0)
	assert_false(ml.suitable(turtle, TURTLE_FAR), "no coral within 500 m")
	_run(ml, 5.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"sea_turtle"), 0, "no turtles far from coral")
	ml.clear()
	_place(TURTLE_NEAR_CORAL, 0.0, 0.0)
	_run(ml, 3.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"sea_turtle"), 1, "turtles by the reef")
	for a: Animal in ml.active():
		if a.species.id == &"sea_turtle":
			assert_lte(_coral_distance(a.xz()), 500.0 + Habitat.CELL_M * 2.0, "spawned near coral")


## Brute force: distance to the nearest coral pixel, sampled every 10 m within 600 m.
func _coral_distance(p: Vector2) -> float:
	var best: float = INF
	for y: int in range(-60, 61):
		for x: int in range(-60, 61):
			var q: Vector2 = p + Vector2(x, y) * 10.0
			if Seabed.bottom(q) == Seabed.Bottom.CORAL:
				best = minf(best, p.distance_to(q))
	return best


func test_whales_only_deep_far_from_land_in_the_dry_season() -> void:
	var ml: MarineLife = _ml(true)
	ml.spawn_roll_override = 1.0
	var whale: SpeciesData = ml.species(&"humpback")
	assert_eq(MarineLife.season(), "dry", "start day 60 is dry")
	assert_true(ml.suitable(whale, WHALE_WATER), "60 m, 2 km from land")
	assert_false(ml.suitable(whale, WHALE_NEAR_LAND), "57 m but near land")
	_place(WHALE_NEAR_LAND, 0.0, 0.0)
	_run(ml, 3.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"humpback"), 0, "no whales within 1.5 km of land")
	_place(WHALE_WATER, 0.0, 0.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return 45.0
	_run(ml, 3.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"humpback"), 0, "no whales in water under 50 m")
	Seabed.depth_override = Callable()
	Clock.game_time += 150.0 * 86400.0  # day of the year 210: the wet season
	assert_eq(MarineLife.season(), "wet")
	_run(ml, 3.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"humpback"), 0, "no whales outside the dry season")
	Clock.game_time -= 150.0 * 86400.0
	_run(ml, 3.0 * 60.0 / Clock.day_rate)
	assert_eq(ml.group_count(&"humpback"), 1, "whales in deep water far from land, dry season")
	for a: Animal in ml.active():
		if a.species.id == &"humpback":
			var d: float = a.xz().distance_to(_boat.pos)
			assert_between(d, 150.0, 850.0, "appears 200-800 m off (%.0f m)" % d)


## Whales stay 100 m or more from a boat steering straight at them for 10 min; "Whale ahead:
## keep clear" shows once per whale when within 300 m.
func test_whales_keep_clear_of_the_boat() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 60.0
	var ml: MarineLife = _ml(false)
	_place(Vector2.ZERO, 0.0, 6.0)
	var whales: Array[Animal] = ml.force_spawn(&"humpback", Vector2(0.0, -400.0))
	assert_gt(whales.size(), 0)
	var closest: Array[float] = [INF]
	var tick := func(_t: float) -> void:
		var target: Animal = null
		for a: Animal in whales:
			if not a.done:
				var d: float = a.xz().distance_to(_boat.pos)
				closest[0] = minf(closest[0], d)
				if target == null or d < target.xz().distance_to(_boat.pos):
					target = a
		if target != null:
			var to: Vector2 = target.xz() - _boat.pos
			_boat.heading = atan2(to.x, -to.y)
	_run(ml, 600.0, tick)
	assert_gte(closest[0], 100.0 - 1e-3, "never closer than 100 m (%.1f m)" % closest[0])
	gut.p("whales: closest %.1f m, %d warned" % [closest[0], ml.whale_warnings])
	var warned: int = 0
	for a: Animal in whales:
		if a.warned:
			warned += 1
	assert_gte(warned, 1, "the message fired")
	assert_eq(_messages.count(tr("MSG_WHALE_AHEAD")), warned, "once per whale")
	assert_eq(ml.whale_warnings, warned)


## A whale's surfacing starts with blows.
func test_whale_blows() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 60.0
	var ml: MarineLife = _ml(false)
	_place(Vector2.ZERO, 0.0, 0.0)
	ml.force_spawn(&"humpback", Vector2(0.0, -300.0))
	_run(ml, 30.0)
	assert_gte(ml.fx.blow_count, 1, "blows within 30 s")


# ---------------------------------------------------------------- the simulation


## No animal ever applies a force: a 10-minute auto-sail run through the Blue Lagoon's pass with
## forced spawns of every species ends exactly where the same run without them does.
func test_animals_never_touch_the_boat() -> void:
	var with_animals: Array = _auto_sail_run(true)
	var without: Array = _auto_sail_run(false)
	assert_true(
		with_animals[0] == without[0], "same position %s / %s" % [with_animals[0], without[0]]
	)
	assert_true(with_animals[1] == without[1], "same heading")
	assert_gt((with_animals[0] as Vector2).distance_to(Vector2(1130.0, -480.0)), 300.0, "it sailed")


func _auto_sail_run(animals: bool) -> Array:
	Game.set_seed("2929")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(0, 10.0)
	Waves.time = 0.0
	var w: Node = (load("res://world/world.tscn") as PackedScene).instantiate()
	add_child(w)
	TriangleRun.lock_weather(w, &"sunny")
	var from: float = deg_to_rad(220.0)
	Wind.main.set_now(from, 12.0 * KN, TriangleRun.gustiness_for(&"sunny"))
	# The sea fully built for the wind (as TriangleRun), whatever an earlier run left.
	var wc: WaterConfig = Waves.cfg()
	Waves.sea_scale = clampf(
		pow(12.0 * KN / wc.ref_wind_mps, wc.wind_exponent), wc.sea_scale_min, wc.sea_scale_max
	)
	Waves.sea_dir = Vector2(sin(from + PI), -cos(from + PI))
	var boat: PlayerBoat = w.call("boat")
	boat.physics.pos = Vector2(1130.0, -480.0)
	boat.physics.heading = deg_to_rad(20.0)
	boat.snap_visual()
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false
	boat.autopilot.toggle()
	boat.autopilot.set_destination(Vector2(1860.0, 140.0), &"point", &"test")
	var ml: MarineLife = w.get("marine_life")
	ml.fx.sounds = false
	if animals:
		var p: Vector2 = boat.physics.pos
		ml.force_spawn(&"dolphin", p + Vector2(60.0, 0.0))
		ml.force_spawn(&"sea_turtle", p + Vector2(0.0, 40.0))
		ml.force_spawn(&"manta", p + Vector2(-30.0, 30.0))
		ml.force_spawn(&"reef_shark", p + Vector2(30.0, 30.0))
		ml.force_spawn(&"humpback", p + Vector2(0.0, -300.0))
		ml.spawn_roll_override = 1.0
	SimRunner.new(w).run_for(600.0)
	var out: Array = [boat.physics.pos, boat.physics.heading]
	if animals:
		assert_gt(
			ml.fx.splash_count + ml.fx.blow_count + ml.active().size(), 0, "animals were there"
		)
	remove_child(w)
	w.free()
	return out


# ---------------------------------------------------------------- fish schools and meshes


func test_fish_schools_over_the_reefs() -> void:
	var ml: MarineLife = _ml(true)
	var n: int = ml.fish.count()
	assert_between(n, 20, 60, "20-60 schools (%d)" % n)
	for c: Vector3 in ml.fish.centres():
		var p := Vector2(c.x, c.z)
		var b: Seabed.Bottom = Seabed.bottom(p)
		assert_true(
			b == Seabed.Bottom.CORAL or b == Seabed.Bottom.ROCK, "over coral or rock at %s" % p
		)
		assert_between(Seabed.depth(p), 1.0, 12.0, "in 1-12 m at %s" % p)
		assert_lt(c.y, 0.0, "under the surface")
		assert_gt(c.y, -Seabed.depth(p), "above the sea floor")
	for k: int in ml.fish.fish_counts():
		assert_between(k, 20, 40, "20-40 fish")
	gut.p("fish schools: %d, habitat built in %.0f ms" % [n, ml.habitat.build_ms])


func test_fish_scatter_near_the_boat_and_draw_within_400_m() -> void:
	var ml: MarineLife = _ml(true)
	var c: Vector3 = ml.fish.centres()[0]
	_place(Vector2(c.x, c.z) + Vector2(300.0, 0.0), 0.0, 0.0)
	ml.fish.update(0.1, Vector3(c.x + 300.0, 3.0, c.z), ml)
	assert_gte(ml.fish.drawn_count(), 1, "drawn within 400 m")
	assert_almost_eq(ml.fish.scatters()[0], 0.0, 1e-6, "calm while the boat is far")
	_place(Vector2(c.x, c.z), 0.0, 0.0)
	for i: int in 30:
		ml.fish.update(0.1, Vector3(c.x, 3.0, c.z), ml)
	assert_gt(ml.fish.scatters()[0], 0.9, "scattered with the boat over them")
	ml.fish.update(0.6, Vector3(c.x + 5000.0, 3.0, c.z), ml)
	assert_eq(ml.fish.drawn_count(), 0, "none drawn 5 km away")


func test_meshes_are_low_poly() -> void:
	for kind: int in MarineMesh.TRIANGLES:
		var mesh: ArrayMesh = MarineMesh.build(kind)
		var n: int = MarineMesh.triangle_count(mesh)
		var want: int = MarineMesh.TRIANGLES[kind][0]
		assert_between(n, roundi(want * 0.6), want, "kind %d: %d triangles" % [kind, n])
		var aabb: AABB = mesh.get_aabb()
		var length: float = float(MarineMesh.LENGTH_M[kind])
		# The manta's length is its wingspan.
		var size: float = aabb.size.x if kind == MarineMesh.Kind.MANTA else aabb.size.z
		assert_between(size, length * 0.85, length * 1.25, "kind %d is %.2f m" % [kind, size])


## #115: a school beyond FAR_M of the camera is drawn with the far meshes, a nearer one with the
## near ones; every drawn fish is in exactly one of them.
func test_fish_schools_near_and_far_meshes() -> void:
	var ml: MarineLife = _ml(true)
	_place(Vector2(1e5, 1e5), 0.0, 0.0)
	var c: Vector3 = ml.fish.centres()[0]
	var n: int = ml.fish.fish_counts()[0]
	ml.fish.update(1.0, c + Vector3(0.0, 5.0, 0.0), ml)
	assert_gte(ml.fish.drawn_fish().x, n, "the school under the camera is near")
	ml.fish.update(1.0, c + Vector3(0.0, FishSchools.FAR_M + 200.0, 0.0), ml)
	assert_eq(ml.fish.drawn_fish().x, 0, "none near from high above")
	assert_gte(ml.fish.drawn_fish().y, n, "drawn far instead")


func test_force_spawn_every_species() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 30.0
	var ml: MarineLife = _ml(false)
	_place(Vector2.ZERO, 0.0, 0.0)
	for id: StringName in MarineLife.MOBILE:
		var got: Array[Animal] = ml.force_spawn(id)
		var sp: SpeciesData = ml.species(id)
		assert_between(got.size(), sp.group_size.x, sp.group_size.y, "%s group size" % id)
	assert_eq(ml.group_count(), MarineLife.MOBILE.size())
	_run(ml, 60.0)
	for a: Animal in ml.active():
		assert_true(a.pos.is_finite(), "%s moves sanely" % a.species.id)
		assert_gte(
			ml.hull_distance(a.xz()),
			a.species.min_boat_distance_m - 1e-3,
			"%s clear" % a.species.id
		)
	assert_eq(ml.force_spawn(&"fish_school").size(), 0, "schools are static")


func test_manta_glides_in_the_lagoon() -> void:
	var ml: MarineLife = _ml(true)
	_place(LAGOON + Vector2(0.0, 80.0), 0.0, 0.0)
	var mantas: Array[Animal] = ml.force_spawn(&"manta", LAGOON)
	_run(ml, 120.0)
	for a: Animal in mantas:
		if a.done or a.airborne:
			continue
		assert_lt(a.pos.y, 0.0, "under the surface")
		assert_gt(a.pos.y, -2.0, "just under the surface (%.2f)" % a.pos.y)
		assert_lt(a.xz().distance_to(LAGOON), 80.0, "loops near home")


# ---------------------------------------------------------------- #17: planned spawns


func test_spawn_planned_is_additive_and_tagged() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	var ml: MarineLife = _ml(false)
	_place(Vector2.ZERO, 0.0, 0.0)
	var natural: Array[int] = [0]
	var planned: Array[StringName] = []
	ml.spawned.connect(func(_s: StringName, _n: int) -> void: natural[0] += 1)
	ml.planned_spawned.connect(
		func(_s: StringName, _n: int, tag: StringName) -> void: planned.append(tag)
	)
	var pod: Array[Animal] = ml.force_spawn(&"dolphin", Vector2(200.0, 0.0))
	_run(ml, 2.0)
	var state: String = pod[0].behaviour.state_name()
	var where: Vector3 = pod[0].pos
	var second: Array[Animal] = ml.spawn_planned(&"dolphin", Vector2(-200.0, 0.0), &"leg")
	assert_eq(ml.group_count(&"dolphin"), 2, "a second pod: the natural one stays")
	assert_false(pod[0].done, "the natural pod keeps its animals")
	assert_eq(pod[0].behaviour.state_name(), state, "... and its state")
	assert_eq(pod[0].pos, where)
	assert_eq(ml.group_tag(pod[0]), &"", "natural: no tag")
	assert_eq(ml.group_tag(second[0]), &"leg", "planned: tagged")
	assert_eq(natural[0], 1, "spawned fired for the natural pod only")
	assert_eq(planned, [&"leg"] as Array[StringName], "planned_spawned for the planned one")
	assert_eq(ml.planned_count(), 1)
	assert_false(ml.can_spawn(ml.species(&"dolphin")), "no natural roll while a pod holds the slot")
	ml.clear()
	for id: StringName in [&"sea_turtle", &"manta", &"reef_shark", &"humpback"]:
		ml.force_spawn(id, Vector2(300.0, 300.0))
	assert_eq(ml.group_count(), MarineLife.MAX_GROUPS, "4 natural groups")
	assert_false(ml.spawn_planned(&"dolphin", Vector2(200.0, 0.0), &"leg").is_empty(), "a fifth")
	assert_true(ml.spawn_planned(&"orca", Vector2(200.0, 0.0), &"leg").is_empty(), "no sixth")
	assert_eq(ml.group_count(), MarineLife.MAX_GROUPS + 1)


func test_circle_patrol_round_a_moving_centre() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 40.0
	var ml: MarineLife = _ml(false)
	_place(Vector2(0.0, 300.0), 0.0, 0.0)
	var c: Array[Vector2] = [Vector2.ZERO]
	var hunters: Array[Animal] = ml.spawn_planned(
		&"dolphin", Vector2(15.0, 0.0), &"leg", 3, &"circle_patrol", func() -> Vector2: return c[0]
	)
	assert_eq(hunters.size(), 3)
	assert_true(hunters[0].behaviour is CirclePatrol, "the behaviour override")
	var t: float = 0.0
	var far: float = 0.0
	while t < 60.0:
		c[0] += Vector2(0.3, 0.0) * DT  # the centre drifts
		ml.step(DT)
		t += DT
		if t > 10.0:
			for a: Animal in hunters:
				far = maxf(far, a.xz().distance_to(c[0]))
	assert_lt(far, 30.0, "they keep circling the moving centre (%.1f m)" % far)
	assert_gt(ml.fx.splash_count, 2, "breaking the surface")
	# The boat comes close: they keep their distance.
	_place(c[0], 0.0, 0.0)
	var closest: float = INF
	for i: int in roundi(10.0 / DT):
		ml.step(DT)
		for a: Animal in hunters:
			closest = minf(closest, ml.hull_distance(a.xz()))
	assert_gte(closest, ml.species(&"dolphin").min_boat_distance_m - 0.01, "min distance kept")
	for a: Animal in hunters:
		(a.behaviour as CirclePatrol).finish(a, ml)
	_run(ml, 31.0)
	assert_eq(ml.group_count(&"dolphin"), 0, "gone 30 s after the end")
