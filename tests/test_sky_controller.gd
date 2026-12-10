extends GutTest
## Issue #47: the sky's colours by sun elevation and weather, its day-long continuity, the
## radiance throttle, the stars, the 3D clouds and the World's wiring.

const WORLD_SCENE: String = "res://world/world.tscn"
const DAY_S: float = 86400.0

var _clock: Dictionary
var _rate: float
var _sky: SkyController


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_sky = SkyController.new()
	add_child_autofree(_sky)


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.day_rate = _rate


func _near(a: Color, b: Color, eps: float = 1e-4) -> bool:
	return absf(a.r - b.r) < eps and absf(a.g - b.g) < eps and absf(a.b - b.b) < eps


func test_keyframes_are_exact_and_interpolate_between() -> void:
	var noon: Dictionary = _sky.colors_for(45.0, 0.0, 0.0)
	assert_true(_near(noon["zenith"], Color("#2f6fd0")), "noon zenith")
	assert_true(_near(noon["horizon"], Color("#a9d6f2")), "noon horizon")
	var low: Dictionary = _sky.colors_for(2.0, 0.0, 0.0)
	assert_true(_near(low["horizon"], Color("#ff8a3d")), "2 degrees: orange horizon")
	var dark: Dictionary = _sky.colors_for(-20.0, 0.0, 0.0)
	assert_true(_near(dark["zenith"], Color("#060a1c")), "night zenith")
	assert_true(_near(dark["horizon"], Color("#0d1530")), "night horizon")
	# 20 degrees is the midpoint of the 30 and 10 degree rows
	var mid: Dictionary = _sky.colors_for(20.0, 0.0, 0.0)
	var z: Color = Color("#2f6fd0").lerp(Color("#3a73c4"), 0.5)
	var h: Color = Color("#a9d6f2").lerp(Color("#f2c48a"), 0.5)
	assert_true(_near(mid["zenith"], z), "20 degrees zenith is the midpoint")
	assert_true(_near(mid["horizon"], h), "20 degrees horizon is the midpoint")
	assert_true(_near(mid["fog"], mid["horizon"]), "the fog colour is the horizon colour")


func test_overcast_greys_and_darkness_dims() -> void:
	var clear: Dictionary = _sky.colors_for(45.0, 0.0, 0.0)
	var over: Dictionary = _sky.colors_for(45.0, 0.0, 1.0)
	assert_true(_near(over["zenith"], Color("#7d8a94")), "full overcast zenith")
	assert_true(_near(over["horizon"], Color("#a5afb6")), "full overcast horizon")
	var dim: Dictionary = _sky.colors_for(45.0, 1.0, 0.0)
	var f: float = 1.0 - SkyController.DARKNESS_DIM
	assert_almost_eq((dim["zenith"] as Color).r, (clear["zenith"] as Color).r * f, 1e-4)
	# a grey sky at night stays dark
	var night: Dictionary = _sky.colors_for(-20.0, 0.0, 1.0)
	var clear_night: Dictionary = _sky.colors_for(-20.0, 0.0, 0.0)
	assert_lte(
		(night["horizon"] as Color).get_luminance(),
		(clear_night["horizon"] as Color).get_luminance() * 1.1,
		"a grey night is no brighter than a clear one"
	)


func test_no_pop_over_a_simulated_day() -> void:
	# every 10 game s for 24 game hours and through the weather kinds: no step in the zenith or
	# horizon colour over 5% of the full range
	var prev: Dictionary = {}
	var worst: float = 0.0
	var kinds: Array = [[0.05, 0.0, 0.0], [0.45, 0.15, 0.0], [1.0, 0.85, 0.35], [1.0, 1.0, 0.7]]
	for ki in kinds.size():
		prev = {}
		for i in int(DAY_S / 10.0):
			var t: float = float(i) * 10.0
			var elev: float = rad_to_deg(asin(clampf(SunCalc.sun_dir(t).y, -1.0, 1.0)))
			var c: Dictionary = _sky.colors_for(elev, float(kinds[ki][2]), float(kinds[ki][1]), 0.5)
			if not prev.is_empty():
				for key: String in ["zenith", "horizon"]:
					var a: Color = c[key]
					var b: Color = prev[key]
					worst = maxf(
						worst, maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
					)
			prev = c
	assert_lt(worst, 0.05, "no frame-to-frame jump over 5% of the range")


func test_blend_between_kinds_never_pops() -> void:
	# a kind change blends cover, overcast and darkness linearly: the steps stay small
	var prev: Color = _sky.colors_for(40.0, 0.0, 0.0)["horizon"]
	var worst: float = 0.0
	for i in 101:
		var f: float = float(i) / 100.0
		var c: Color = _sky.colors_for(40.0, 0.7 * f, 1.0 * f)["horizon"]
		worst = maxf(worst, absf(c.r - prev.r) + absf(c.g - prev.g) + absf(c.b - prev.b))
		prev = c
	assert_lt(worst, 0.15)


func test_stars_by_sun_elevation() -> void:
	assert_eq(SkyController.stars_for(10.0, 0.0), 0.0)
	assert_eq(SkyController.stars_for(-5.9, 0.0), 0.0)
	assert_almost_eq(SkyController.stars_for(-9.0, 0.0), 0.5, 1e-6)
	assert_eq(SkyController.stars_for(-12.0, 0.0), 1.0)
	assert_eq(SkyController.stars_for(-40.0, 0.0), 1.0)
	assert_almost_eq(SkyController.stars_for(-40.0, 0.4), 0.6, 1e-6, "x (1 - cover)")


func test_radiance_updates_at_most_twice_per_second() -> void:
	Clock.game_time = 12.0 * 3600.0
	_sky.update_now()
	var base: int = _sky.radiance_updates
	for _i in 59:  # just under one real second at 60 fps
		Clock.game_time += 0.2  # day rate 12: 0.2 game s per frame, no jump
		_sky._process(1.0 / 60.0)
	assert_lte(_sky.radiance_updates - base, 2, "refreshed at most every 0.5 s")
	assert_gte(_sky.radiance_updates - base, 1, "but it does refresh")
	# a skip (game time jumps) refreshes at once
	var before: int = _sky.radiance_updates
	Clock.game_time += 3.0 * 3600.0
	_sky._process(0.001)
	assert_eq(_sky.radiance_updates, before + 1, "a time jump refreshes at once")


func test_update_now_sets_the_shader() -> void:
	Clock.game_time = 22.0 * 3600.0
	_sky.update_now()
	assert_gt(_sky.star_alpha, 0.9, "stars at 22:00 in clear weather")
	Clock.game_time = 12.0 * 3600.0
	_sky.update_now()
	assert_eq(_sky.star_alpha, 0.0)
	assert_true(_near(_sky.horizon_now, Color("#a9d6f2"), 0.05), "noon horizon")


func test_clouds_follow_the_cover() -> void:
	var cl: Clouds3D = _sky.clouds
	assert_eq(cl.visible_clusters(0.0), 0)
	assert_eq(cl.visible_clusters(0.45), 18)
	assert_eq(cl.visible_clusters(1.0), 40)
	cl.max_clusters = 20
	assert_eq(cl.visible_clusters(1.0), 20, "a settings preset caps them")
	cl.max_clusters = 40
	cl.set_cover(1.0)
	cl.advance(0.0, Vector2.ZERO, Vector3.ZERO)
	assert_gte(cl.drawn_instances(), 40 * 3, "3 to 7 puffs per cluster")
	assert_lte(cl.drawn_instances(), 40 * 7)
	cl.set_cover(0.0)
	cl.advance(0.0, Vector2.ZERO, Vector3.ZERO)
	assert_eq(cl.drawn_instances(), 0)
	var m: ArrayMesh = Clouds3D.icosphere(2)
	var verts: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_eq(verts.size(), 320 * 3, "two subdivisions: 320 flat triangles")


func test_clouds_wrap_around_the_camera() -> void:
	var cl: Clouds3D = _sky.clouds
	var cam := Vector3(5000.0, 0.0, -3000.0)
	for step in 40:  # drifting 40 x 50 m: clusters leave one side and re-enter on the other
		cl.advance(5.0, Vector2(10.0, -4.0), cam)
		for i in Clouds3D.CLUSTERS:
			var rel: Vector2 = cl.cluster_rel(i, cam)
			assert_lte(absf(rel.x), Clouds3D.BOX_M, "inside the box around the camera")
			assert_lte(absf(rel.y), Clouds3D.BOX_M)
			assert_between(cl.cluster_height(i), 600.0, 1200.0, "600 to 1,200 m up")
	var before: Vector2 = cl.cluster_rel(0, cam)
	cl.advance(1.0, Vector2(10.0, 0.0), cam)
	var after: Vector2 = cl.cluster_rel(0, cam)
	assert_gt(absf(after.x - before.x), 0.1, "it drifts with the wind")


func test_world_uses_the_sky() -> void:
	Clock.paused = true
	Clock.game_time = 21.0 * 3600.0
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", "")
	add_child_autofree(world)
	await wait_process_frames(2)
	var env: Environment = (world.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_eq(env.background_mode, Environment.BG_SKY)
	assert_not_null(env.sky)
	assert_eq(SkyController.main, world.get("sky"))
	assert_eq(env.fog_sky_affect, 0.0, "the sky is not fogged")
	var sky: SkyController = world.get("sky")
	assert_true(_near(env.fog_light_color, sky.horizon_now, 0.02), "fog = the sky's horizon")
