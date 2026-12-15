extends GutTest
## Issue #60: seabirds circling the islands, following the boat, roosting at night and in storms.

const DT: float = 1.0 / 30.0

var _islands: Array[Island] = []
var _saved_game_time: float = 0.0
var _boat: Node3D


func before_each() -> void:
	_saved_game_time = Clock.game_time
	_set_hour(10.0)
	_islands.clear()
	_add_island(IslandData.Type.HARBOR, Vector2(0.0, 0.0), 70.0, 14.0)
	_add_island(IslandData.Type.CAY, Vector2(1200.0, 0.0), 30.0, 3.0)
	_add_island(IslandData.Type.MARINA, Vector2(0.0, 1500.0), 90.0, 12.0)
	_add_island(IslandData.Type.HIGH, Vector2(-1800.0, -1800.0), 150.0, 90.0)
	_add_island(IslandData.Type.ATOLL, Vector2(2500.0, 2500.0), 120.0, 2.0)
	_boat = Node3D.new()
	add_child_autofree(_boat)


func after_each() -> void:
	Clock.game_time = _saved_game_time
	for isl: Island in _islands:
		isl.free()
	_islands.clear()


func _set_hour(h: float) -> void:
	Clock.game_time = h * 3600.0


func _add_island(type: IslandData.Type, pos: Vector2, r: float, peak: float) -> void:
	var d := IslandData.new()
	d.id = StringName("isl_%d" % _islands.size())
	d.type = type
	d.seed = 11 + _islands.size()
	d.position = pos
	d.radius_m = r
	d.peak_height_m = peak
	var isl := Island.new()
	isl.data = d
	_islands.append(isl)


func _birds(boat_at: Vector3 = Vector3(5000.0, 0.0, -5000.0)) -> Birds:
	_boat.position = boat_at
	var b := Birds.new()
	add_child_autofree(b)
	b.set_process(false)
	b.boat = _boat
	b.setup(_islands)
	return b


func _run(b: Birds, seconds: float, boat_v: Vector3 = Vector3.ZERO) -> void:
	for i: int in roundi(seconds / DT):
		_boat.position += boat_v * DT
		b.step(DT)


func test_every_island_has_its_birds_by_day() -> void:
	var b: Birds = _birds()
	_run(b, 1.0)
	for i: int in _islands.size():
		var want: int = 10 if _islands[i].data.type == IslandData.Type.MARINA else 5
		assert_eq(b.island_count(i), want, "island %d" % i)
	assert_eq(b.active_count(), 5 * 4 + 10 + Birds.FOLLOWERS)


func test_species_per_island_type() -> void:
	var b: Birds = _birds()
	assert_eq(b.kinds_at(0), [5, 0], "harbour: gulls")
	assert_eq(b.kinds_at(1), [0, 5], "cay: boobies")
	assert_eq(b.kinds_at(2), [10, 0], "marina: 10 gulls")
	assert_eq(b.kinds_at(4), [0, 5], "atoll: boobies")


func test_gone_at_night_and_back_at_dawn() -> void:
	var b: Birds = _birds()
	_run(b, 1.0)
	_set_hour(21.0)
	_run(b, 10.0)
	assert_gt(b.active_count(), 0, "still fading out after 10 s (no pop)")
	_run(b, 15.0)
	assert_eq(b.active_count(), 0, "none visible 25 s after dark")
	assert_eq(b.nearest_to(Vector3.ZERO), INF)
	_set_hour(6.0)
	_run(b, 25.0)
	assert_eq(b.active_count(), 5 * 4 + 10 + Birds.FOLLOWERS, "back at dawn")
	assert_almost_eq(b.presence(), 1.0, 1e-6)


func test_setup_at_night_starts_hidden() -> void:
	_set_hour(23.0)
	var b: Birds = _birds()
	_run(b, 1.0)
	assert_eq(b.active_count(), 0)


func test_stormy_hides_and_calmer_weather_returns() -> void:
	var b: Birds = _birds()
	var stormy: Array[bool] = [true]
	b.stormy_source = func() -> bool: return stormy[0]
	_run(b, 25.0)
	assert_eq(b.active_count(), 0, "hidden within 25 s of Stormy")
	stormy[0] = false
	_run(b, 25.0)
	assert_gt(b.active_count(), 0, "back below Stormy")


func test_forced_hidden() -> void:
	var b: Birds = _birds()
	b.set_forced_hidden(true)
	_run(b, 1.0)
	assert_eq(b.active_count(), 0)
	b.set_forced_hidden(false)
	_run(b, 1.0)
	assert_gt(b.active_count(), 0)


func test_followers_near_land_only() -> void:
	var b: Birds = _birds(Vector3(400.0, 0.0, 300.0))
	var v := Vector3(0.0, 0.0, -3.0)
	_run(b, 30.0, v)
	assert_eq(b.followers(), 3, "3 followers within 2 km of land")
	# Behind and above the stern (the boat heads north, -Z).
	for p: Vector3 in b.follower_positions():
		var rel: Vector3 = p - _boat.position
		assert_between(rel.y, 6.0, 17.0, "height above the boat")
		assert_between(rel.z, 0.0, 30.0, "behind the stern")
	_boat.position = Vector3(6000.0, 0.0, -6000.0)
	_run(b, 1.0)
	assert_eq(b.followers(), 0, "none at 3 km from land")
	_run(b, 60.0)
	assert_eq(b.followers(), 0)
	_boat.position = Vector3(400.0, 0.0, 300.0)
	_run(b, 600.0, Vector3(0.0, 0.0, -0.5))
	assert_eq(b.followers(), 3, "back within 2 km of land")


func test_followers_behind_the_stern_after_a_teleport() -> void:
	# #99: the boat jumps (teleport, load) to within 2 km of land; the followers come along
	# and sit behind and above the stern at once, not after a long flight from the old place.
	var b: Birds = _birds(Vector3(6000.0, 0.0, -6000.0))
	_run(b, 5.0)
	assert_eq(b.followers(), 0, "none far from land")
	_boat.position = Vector3(400.0, 0.0, 300.0)
	_run(b, 2.0, Vector3(0.0, 0.0, -3.0))
	assert_eq(b.followers(), 3, "3 followers within 2 km of land")
	for p: Vector3 in b.follower_positions():
		var rel: Vector3 = p - _boat.position
		assert_between(rel.y, 6.0, 17.0, "height above the boat")
		assert_between(rel.z, 0.0, 30.0, "behind the stern")
		assert_lt(absf(rel.x), 11.0, "over the wake, not off to the side")


func test_bank_angle() -> void:
	assert_almost_eq(rad_to_deg(Birds.bank_angle(10.0, 50.0)), 11.5, 0.5)
	assert_almost_eq(rad_to_deg(Birds.bank_angle(30.0, 10.0)), 35.0, 1e-4, "clamped to 35 deg")


func test_circling_birds_bank_into_turns() -> void:
	var b: Birds = _birds()
	b.set_camera_position(Vector3(0.0, 10.0, 750.0))
	_run(b, 5.0)
	var max_bank: float = 0.0
	var nonzero: int = 0
	for a: float in b.banks():
		max_bank = maxf(max_bank, absf(a))
		if absf(a) > deg_to_rad(1.0):
			nonzero += 1
	assert_lte(max_bank, deg_to_rad(35.0) + 1e-5)
	assert_gt(nonzero, 15, "circling birds bank")


func test_never_below_8_m_or_in_terrain() -> void:
	var b: Birds = _birds(Vector3(-1500.0, 0.0, -1500.0))
	var worst: float = INF
	for phase: int in 4:
		if phase == 1:
			_set_hour(21.0)
		elif phase == 2:
			_set_hour(7.0)
		elif phase == 3:
			_boat.position = Vector3(6000.0, 0.0, -6000.0)
		for i: int in 300:
			_boat.position += Vector3(0.0, 0.0, -3.0) * 0.1
			b.step(0.1)
			if i % 3 != 0:
				continue
			for p: Vector3 in b.positions():
				var m: float = p.y - 8.0
				for isl: Island in _islands:
					if Vector2(p.x, p.z).distance_to(isl.data.position) < isl.data.radius_m * 2.5:
						m = minf(m, p.y - isl.height_at(Vector2(p.x, p.z)) - 8.0)
				worst = minf(worst, m)
	assert_gte(worst, -0.01, "clearance above sea and terrain + 8 m")


func test_deterministic() -> void:
	var a: Birds = _birds()
	_run(a, 3.0)
	var pa: PackedVector3Array = a.positions()
	var c: Birds = _birds()
	_run(c, 3.0)
	assert_eq(pa, c.positions())


func test_culled_beyond_1500_m() -> void:
	var b: Birds = _birds()
	b.set_camera_position(Vector3(0.0, 10.0, 0.0))
	_run(b, 0.5)
	var near: int = b.drawn_count()
	assert_gt(near, 0)
	assert_lt(near, b.active_count(), "far islands are not drawn")
	for p: Vector3 in b.drawn_positions():
		assert_lte(p.distance_to(Vector3(0.0, 10.0, 0.0)), 1500.0)
	b.set_camera_position(Vector3(50000.0, 10.0, 0.0))
	_run(b, 0.5)
	assert_eq(b.drawn_count(), 0)


func test_meshes() -> void:
	for kind: int in [BirdMesh.Kind.GULL, BirdMesh.Kind.BOOBY]:
		var m: ArrayMesh = BirdMesh.build(kind)
		var tris: int = LowPoly.triangle_count(m)
		assert_between(tris, 60, 90, "triangles")
		var span: float = m.get_aabb().size.x
		var want: float = 1.2 if kind == BirdMesh.Kind.GULL else 1.5
		assert_almost_eq(span, want, 0.02, "wingspan")
		var scaled: ArrayMesh = BirdMesh.build(kind, 1.6)
		assert_almost_eq(scaled.get_aabb().size.x, want * 1.6, 0.03, "display-scaled wingspan")


func test_display_scale_from_species() -> void:
	var b: Birds = _birds()
	for kind: int in [BirdMesh.Kind.GULL, BirdMesh.Kind.BOOBY]:
		assert_gt(b.display_scale(kind), 1.0, "drawn larger than life (#99)")


func test_region_budget() -> void:
	# A full region's worth (24 islands, 123 birds) stays cheap per frame.
	for k: int in 19:
		_add_island(
			IslandData.Type.HARBOR, Vector2(3000.0 + 700.0 * k, -800.0 * (k % 3)), 60.0, 10.0
		)
	var b: Birds = _birds(Vector3(400.0, 0.0, 300.0))
	b.set_camera_position(Vector3(400.0, 10.0, 300.0))
	_run(b, 1.0)
	var t0: int = Time.get_ticks_usec()
	var n: int = 120
	for i: int in n:
		b.step(DT)
	var per_frame_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)
	gut.p("birds step: %.3f ms per frame, %d birds" % [per_frame_ms, b.active_count()])
	assert_lt(per_frame_ms, 0.5)


func test_multimesh_instances_follow_the_birds() -> void:
	var b: Birds = _birds()
	b.set_camera_position(Vector3(0.0, 10.0, 0.0))
	_run(b, 0.5)
	var drawn: PackedVector3Array = b.drawn_positions()
	var origins := PackedVector3Array()
	var total: int = 0
	for c: Node in b.get_children():
		var mmi := c as MultiMeshInstance3D
		if mmi == null:
			continue
		var mm: MultiMesh = mmi.multimesh
		assert_true(mm.use_custom_data)
		assert_eq(mmi.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		total += mm.visible_instance_count
	for kind: int in [BirdMesh.Kind.GULL, BirdMesh.Kind.BOOBY]:
		var buf: PackedFloat32Array = b.instance_buffer(kind)
		var mm: MultiMesh = (b.get_child(kind) as MultiMeshInstance3D).multimesh
		for i: int in mm.visible_instance_count:
			var o: int = i * Birds.FLOATS_PER_BIRD
			origins.append(Vector3(buf[o + 3], buf[o + 7], buf[o + 11]))
	assert_eq(total, drawn.size())
	for p: Vector3 in drawn:
		var found: bool = false
		for o: Vector3 in origins:
			found = found or o.distance_to(p) < 1e-3
		assert_true(found, "instance at %s" % p)


# ---------------------------------------------------------------- #17: flocks, perches


## A feeding flock stays at least 8 m up except during a plunge, which goes down to the surface
## and back up within 3 s.
func test_feed_flock_plunges_and_climbs_back() -> void:
	var b: Birds = _birds(Vector3(5000.0, 0.0, -5000.0))
	var splashes: Array[int] = [0]
	b.splash_fn = func(_p: Vector3, _n: int) -> void: splashes[0] += 1
	var id: int = b.add_flock(Vector2(5150.0, -5000.0), BirdMesh.Kind.BOOBY, 8, &"feed", 60.0)
	assert_eq(b.group_birds(id).size(), 8)
	var low_since: Dictionary = {}
	var longest: float = 0.0
	var plunges: int = 0
	var t: float = 0.0
	while t < 55.0:
		b.step(DT)
		t += DT
		for bird: Birds.Bird in b.group_birds(id):
			if bird.pos.y < Birds.MIN_ALT_M:
				assert_gte(bird.plunge_t, 0.0, "below 8 m only in a plunge")
				if not low_since.has(bird):
					low_since[bird] = t
					plunges += 1
				longest = maxf(longest, t - float(low_since[bird]))
			else:
				low_since.erase(bird)
	assert_gt(plunges, 3, "plunges (%d)" % plunges)
	assert_lt(longest, 3.0, "back up within 3 s (%.2f s low)" % longest)
	assert_gt(splashes[0], 3, "a splash per plunge")
	assert_true(b.flock_alive(id), "alive during its life")
	_run(b, 30.0)
	assert_false(b.flock_alive(id), "it left and was removed after its life")


func test_pass_flock_crosses_ahead_of_the_bow() -> void:
	var b: Birds = _birds(Vector3(5000.0, 0.0, -5000.0))
	var id: int = b.add_flock(Vector2(5150.0, -5150.0), BirdMesh.Kind.GULL, 6, &"pass", 60.0)
	var crossed: bool = false
	var low: float = INF
	for i: int in roundi(40.0 / DT):
		b.step(DT)
		for bird: Birds.Bird in b.group_birds(id):
			low = minf(low, bird.pos.y)
			if absf(bird.pos.x - 5000.0) < 10.0 and bird.pos.z < -5000.0:
				crossed = true
	assert_true(crossed, "crosses the line ahead of the bow")
	assert_lt(low, 14.0, "low over the water")


func test_perched_birds_flush_and_land_again() -> void:
	var b: Birds = _birds(Vector3(5000.0, 0.0, -5000.0))
	var p := Vector3(5200.0, 0.45, -5000.0)
	var id: int = b.add_perch(PackedVector3Array([p]), BirdMesh.Kind.BOOBY)
	var bird: Birds.Bird = b.group_birds(id)[0]
	_run(b, 2.0)
	assert_eq(bird.mode, Birds.Mode.PERCH, "sitting")
	assert_eq(bird.folded, 1.0, "wings folded")
	assert_eq(
		b.instance_buffer(BirdMesh.Kind.BOOBY)[15], Birds.SITTING, "sitting in the instance data"
	)
	_boat.position = Vector3(5185.0, 0.0, -5000.0)  # 15 m off
	_run(b, 1.0)
	assert_eq(bird.mode, Birds.Mode.PERCH_FLY, "takes off within 30 m")
	_run(b, 5.0)
	assert_gt(bird.pos.y, 3.0, "up in the air")
	_run(b, 30.0)
	assert_eq(bird.mode, Birds.Mode.PERCH, "lands again")
	assert_almost_eq(Vector2(bird.pos.x, bird.pos.z), Vector2(p.x, p.z), Vector2.ONE * 0.01)


func test_flocks_and_perches_hide_at_night() -> void:
	var b: Birds = _birds(Vector3(5000.0, 0.0, -5000.0))
	b.add_flock(Vector2(5150.0, -5000.0), BirdMesh.Kind.BOOBY, 8, &"feed", 600.0)
	b.add_perch(PackedVector3Array([Vector3(5100.0, 0.45, -5000.0)]), BirdMesh.Kind.GULL)
	_run(b, 3.0)
	assert_gt(b.drawn_count(), 8, "out by day")
	_set_hour(23.0)
	_run(b, Birds.EXIT_S + 1.0)
	assert_eq(b.drawn_count(), 0, "hidden at night")
