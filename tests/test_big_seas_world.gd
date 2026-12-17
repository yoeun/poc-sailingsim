extends GutTest
## Issue #118: big seas in the running game: where they are on, skip time and saves, the things that
## ride them, the camera, and that the boat still sails its legs and docks in a storm.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"
const KNOCKDOWN_DEG: float = 70.0

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _boat: PlayerBoat
var _groundings: int = 0


func before_all() -> void:
	Waves.set_backend(&"gerstner")


func after_all() -> void:
	Waves.reset_backend()


func before_each() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_groundings = 0
	Events.grounded.connect(_on_grounded)


func after_each() -> void:
	Events.grounded.disconnect(_on_grounded)
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)


func _on_grounded(_severity: float) -> void:
	_groundings += 1


func _build(region: String, on: bool = true) -> void:
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", region)
	_world.set("big_seas", on)
	add_child(_world)
	_world.set_physics_process(false)
	_boat = _world.call("boat")


## This weather at once and for good, the wind waves settled.
func _force(id: StringName, from_deg: float) -> void:
	var w: Weather = _world.get("weather")
	w.locked = true
	w.set_kind_now(id, from_deg)
	Waves.sea_scale = Swell.wind_sea_scale(w.target.wind_kn)
	var a: float = deg_to_rad(from_deg) + PI
	Waves.sea_dir = Vector2(sin(a), -cos(a))


func _step(s: float) -> void:
	for i: int in roundi(s / DT):
		_world.call("sim_step", DT)


func test_off_unless_it_is_the_players_cruise_game() -> void:
	_build("", false)
	assert_null(Waves.swell, "a test, tool or scenario World")
	_world.free()
	_build("", true)
	assert_not_null(Waves.swell)
	_world.free()
	assert_null(Waves.swell, "a World takes its sea with it")
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", "")
	_world.set("force_game_start", true)
	add_child(_world)
	_world.set_physics_process(false)
	assert_not_null(Waves.swell, "the player's Cruise game")
	assert_false(LessonData.new().big_seas, "a lesson has to ask")


func test_forced_weather_is_there_on_the_next_step_and_skip_time_moves_the_sea() -> void:
	_build("")
	assert_almost_eq(Waves.swell.height_m, 1.2, 1e-6, "the first picture has its swell")
	_force(&"hurricane", 120.0)
	_world.call("sim_step", DT)
	assert_almost_eq(Waves.swell.height_m, 30.0, 1e-6)
	var w: Weather = _world.get("weather")
	w.set_kind(&"stormy")  # the debug key and panel
	_world.call("sim_step", DT)
	assert_almost_eq(Waves.swell.height_m, 9.0, 1e-6)
	w.set_kind(&"hurricane")
	_world.call("sim_step", DT)
	w.call("_change_to", &"sunny", w.step_wind_from_deg)
	_world.call("skip_to", Clock.game_time + 6.0 * 3600.0)
	assert_almost_eq(Waves.swell.height_m, 1.2 + 28.8 * exp(-1.0), 0.05)


func test_the_sea_survives_a_save() -> void:
	_build("")
	var w: Weather = _world.get("weather")
	_force(&"stormy", 120.0)
	_step(1.0)
	w.call("_change_to", &"sunny", w.step_wind_from_deg)
	w.step_wind_from_deg = 30.0
	_step(120.0)
	var d: Dictionary = JSON.parse_string(JSON.stringify(SaveGame.capture(_world), "", false, true))
	var comps: Array[Vector4] = Waves.components_now().duplicate()
	var since: float = w.target_since
	_world.free()
	_build("")
	SaveGame.apply(_world, d)
	assert_eq(Waves.components_now(), comps)
	var now: float = (_world.get("weather") as Weather).target_since
	assert_true(now == since or (is_nan(now) and is_nan(since)))


func test_the_camera_sees_the_boat_over_the_crests() -> void:
	_build("")
	_force(&"hurricane", 75.0)
	_step(1.0)
	var rig: CameraRig = _world.get_node("CameraRig")
	var lowest: float = INF
	var hidden: int = 0
	var steps: int = 60 * 60
	for i: int in steps:
		_world.call("sim_step", DT)
		_boat._process(DT)
		rig._process(DT)
		if i % 10 != 0:
			continue
		var cp: Vector3 = rig.camera.global_position
		lowest = minf(lowest, cp.y - Waves.height(Vector2(cp.x, cp.z)))
		var mast: Vector3 = _boat.global_position + Vector3(0.0, 4.0, 0.0)
		for k: int in range(3, 10):
			var q: Vector3 = mast.lerp(cp, k / 10.0)
			if Waves.height(Vector2(q.x, q.z)) > q.y:
				hidden += 1
				break
	assert_gt(lowest, 1.0, "lowest over the water: %.2f m" % lowest)
	assert_eq(hidden, 0, "looks in which a crest hid the boat")


func test_far_things_ride_the_long_waves() -> void:
	_build(RegionIndex.default_path())
	_force(&"stormy", 75.0)
	_step(0.5)
	var b := AiBoat.new()
	var at := Vector2(2600.0, -2500.0)
	Waves.view_centre = at + Vector2(500.0, 0.0)
	b.pos = at
	for i: int in 3:
		b.call("_water_y")
	assert_eq(float(b.call("_water_y")), float(b.get("_far_y")))
	assert_almost_eq(float(b.call("_water_y")), Waves.swell_height(at), 1e-6)
	Waves.view_centre = at
	assert_almost_eq(float(b.call("_water_y")), Waves.height(at), 1e-6)
	b.free()
	var d := MarkData.new()
	d.id = &"far"
	d.kind = MarkData.Kind.RED_NUN
	d.position = at
	var m := Mark.new()
	m.setup(d, load("res://data/marks_config.tres") as MarksConfig, 0.0)
	add_child_autofree(m)
	for i: int in 300:
		Waves.time += DT
		m.tick(DT, Waves.time, false, Vector3(at.x + 700.0, 10.0, at.y), false)
	assert_almost_eq(m.position.y, Waves.swell_height(at), 0.5)
	for i: int in 600:
		m.tick(DT, Waves.time, false, Vector3(at.x + 1700.0, 10.0, at.y), false)
	assert_almost_eq(m.position.y, Waves.tide_m, 0.05, "too far to tell")


## A leg of 0.8 nm in the open north-east, down the sea and back against it.
func test_auto_sail_completes_open_legs_in_sunny_and_stormy() -> void:
	_build(RegionIndex.default_path())
	for kind: StringName in [&"sunny", &"stormy"]:
		var a := Vector2(2700.0, -2900.0)
		var b := Vector2(2900.0, -1600.0)
		_force(kind, 75.0)
		_boat.physics.pos = a
		_boat.physics.heading = PI
		_boat.physics.u = 1.5
		_boat.snap_visual()
		var ap: Autopilot = _boat.autopilot
		if not ap.enabled:
			ap.toggle()
		for to: Vector2 in [b, a]:
			ap.set_destination(to, &"point")
			var t: float = 0.0
			var heel: float = 0.0
			while t < 1800.0 and _boat.physics.pos.distance_to(to) > 60.0:
				_world.call("sim_step", DT)
				t += DT
				heel = maxf(heel, absf(rad_to_deg(_boat.physics.heel)))
			gut.p("%s to %s: %.0f s, heel to %.0f deg" % [kind, to, t, heel])
			assert_lt(t, 1800.0, "%s: arrived at %s" % [kind, to])
			if kind == &"sunny":
				assert_lt(heel, KNOCKDOWN_DEG, "no knockdown in Sunny")
	assert_eq(_groundings, 0)


func test_docking_at_every_dock_in_a_storm() -> void:
	for id: StringName in RegionIndex.main().ids():
		_build(RegionIndex.path_for(id))
		_force(&"stormy", (_world.get("region") as RegionData).prevailing_from_deg)
		_world.call("sim_step", DT)
		var seq: DockingSequence = _world.get("docking")
		var ap: Autopilot = _boat.autopilot
		var n: int = 0
		var starts: Dictionary = {}  # DockData -> [start, where it heads]
		for z: Node in seq.zones:
			if z is DockZone:
				var dz: DockZone = z
				var out: Vector2 = (dz.dock.approach_point - dz.center).normalized()
				starts[dz.dock] = [dz.center + out * (dz.radius() + 25.0), dz.center]
			elif z is MarinaGate:
				var g: MarinaGate = z
				for md: DockData in g.marina_docks:
					starts[md] = [g.entrance + g.out_dir * 60.0, g.gate_c]
		for d: DockData in starts:
			_groundings = 0
			var p: BoatPhysics = _boat.physics
			p.sleeping = false
			p.pos = starts[d][0]
			p.heading = DockPath.bearing(p.pos, starts[d][1])
			p.u = 1.5
			p.v = 0.0
			_boat.snap_visual()
			if not ap.enabled:
				ap.toggle()
			ap.set_destination(d.position, &"dock", d.id)
			var t: float = 0.0
			while t < 600.0 and seq.state != DockingSequence.State.DOCKED:
				_world.call("sim_step", DT)
				t += DT
			assert_eq(seq.state, DockingSequence.State.DOCKED, "%s in %.0f s" % [d.id, t])
			assert_eq(_groundings, 0, "%s: no grounding" % d.id)
			n += 1
			if seq.state != DockingSequence.State.NONE:
				seq.cast_off()
				t = 0.0
				while t < 400.0 and seq.state != DockingSequence.State.NONE:
					_world.call("sim_step", DT)
					t += DT
		gut.p("%s: %d docks" % [id, n])
		assert_eq(n, (_world.get("region") as RegionData).docks.size(), "every dock")
		_world.free()
