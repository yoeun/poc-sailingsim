extends GutTest
## Issue #18: the ice field's stepping (near every inner step, the rest coarse), its 32 m hash, the warm
## start, time jumps, and save and load.

const NORTH_ID: StringName = &"northwest"
const DT: float = 1.0 / 60.0

var _cfg: IceConfig
var _fields: Array[IceField] = []
var _calved: Array[Array] = []
var _calved_advancing: Array[bool] = []
var _real: RegionData
var _clock_was: float = 0.0
var _rate_was: float = 12.0
var _paused_was: bool = false


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig
	_real = load(RegionIndex.path_for(NORTH_ID)) as RegionData


func before_each() -> void:
	Waves.current_fn = Callable()
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	_calved.clear()
	_calved_advancing.clear()
	_clock_was = Clock.game_time
	_rate_was = Clock.day_rate
	_paused_was = Clock.paused
	Clock.day_rate = 12.0
	Clock.paused = false  # Clock.advance does nothing while paused


func after_each() -> void:
	Waves.current_fn = Callable()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	Clock.game_time = _clock_was
	Clock.day_rate = _rate_was
	Clock.paused = _paused_was
	for f: IceField in _fields:
		f.free()
	_fields.clear()


func after_all() -> void:
	Wind.main = null
	RegionLoader.clear()  # the Northern Sound must not stay loaded for the next test file


func _fjord(calving: float, at: Vector2 = Vector2.ZERO, rot: float = 0.0) -> IslandData:
	var d := IslandData.new()
	d.id = &"stub_fjord"
	d.type = IslandData.Type.FJORD
	d.position = at
	d.radius_m = 1500.0
	d.rotation_deg = rot
	d.calving = calving
	d.seed = 11
	return d


func _field(calving: float, cfg: IceConfig = null, contact: bool = true) -> IceField:
	var r := RegionData.new()
	r.islands = [_fjord(calving)] as Array[IslandData]
	var f := IceField.new()
	f.setup(r, cfg if cfg != null else _cfg)
	f.contact_on = contact
	f.calved.connect(
		func(_id: StringName, b: int, g: int) -> void:
			_calved.append([b, g])
			_calved_advancing.append(f.advancing)
	)
	_fields.append(f)
	return f


func _lone_piece(f: IceField, kind: IcePiece.Kind, at: Vector2) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var p: IcePiece = IcePiece.make(kind, _cfg, rng, at)
	if kind == IcePiece.Kind.BERGY:
		p.diam0_m = 12.0
		p.freeboard0_m = 4.0
		p.set_scale(1.0)
	if kind == IcePiece.Kind.BERGY or kind == IcePiece.Kind.GROWLER:
		f.pieces.append(p)
	else:
		f.brash.append(p)
	return p


func _stream_field(calving: float = 6.0) -> IceField:
	## A stub inlet calving every few minutes, with a populated field and a boat focus.
	var f: IceField = _field(calving, _cfg)
	f.advance(3.0 * 3600.0)
	return f


## Runs n inner steps of dt the way World does: the clock first, then the ice.
func _inner(f: IceField, n: int, dt: float = DT) -> void:
	for i: int in n:
		Clock.advance(dt)
		f.step(dt)


func _snapshot(f: IceField) -> Dictionary:
	return f.to_dict()


func test_near_pieces_step_every_inner_step_and_the_rest_every_coarse_dt() -> void:
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.3, 0.0)
	var f: IceField = _field(0.00001)
	f.set_focus(Vector2(0.0, 0.0))
	var near: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(100.0, 0.0))
	var far: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(2000.0, 0.0))
	near.vel = Vector2(0.3, 0.0)
	far.vel = Vector2(0.3, 0.0)
	var x_near: float = near.pos.x
	var x_far: float = far.pos.x
	f.step(DT)
	assert_gt(near.pos.x, x_near, "a near piece moves on the first inner step")
	assert_almost_eq(near.age_s, DT, 1e-9)
	assert_eq(far.pos.x, x_far, "a far piece waits for its own coarse step")
	assert_eq(far.age_s, 0.0)
	for i: int in 29:
		f.step(DT)
	assert_eq(far.pos.x, x_far, "still waiting at half a second")
	assert_almost_eq(near.age_s, 30.0 * DT, 1e-9)
	var total: int = int(ceil(_cfg.coarse_dt_s / DT)) + 2  # inner steps to just past its coarse step
	for i: int in total - 30:
		f.step(DT)
	assert_gt(far.pos.x, x_far, "stepped once its coarse_dt_s was up")
	assert_between(
		far.age_s,
		_cfg.coarse_dt_s - 1e-6,
		float(total) * DT + 1e-6,
		"with all the time since the last, once"
	)
	assert_almost_eq(near.age_s, float(total) * DT, 1e-6, "near is stepped to now")
	assert_almost_eq(far.pos.x - x_far, 0.3 * far.age_s, 0.02)


func test_brash_always_steps_coarse() -> void:
	var f: IceField = _field(0.00001)
	f.set_focus(Vector2.ZERO)
	var b: IcePiece = _lone_piece(f, IcePiece.Kind.BRASH, Vector2(10.0, 0.0))
	f.step(DT)
	assert_eq(b.age_s, 0.0, "even beside the boat")
	_inner(f, int((_cfg.brash_dt_s + 0.2) / DT))
	assert_between(b.age_s, _cfg.brash_dt_s - 1e-6, _cfg.brash_dt_s + 0.2 + 1e-6)


func test_a_piece_that_comes_near_is_stepped_every_inner_step() -> void:
	var f: IceField = _field(0.00001)
	f.set_focus(Vector2(5000.0, 0.0))
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 0.0))
	_inner(f, 30)
	assert_eq(p.age_s, 0.0, "far: no step yet")
	f.set_focus(Vector2(100.0, 0.0))
	_inner(f, 60)  # the next coarse step reclassifies it
	var a: float = p.age_s
	_inner(f, 10)
	assert_almost_eq(p.age_s - a, 10.0 * DT, 1e-9, "now every inner step")


func test_any_grouping_of_the_same_inner_steps_gives_the_same_field() -> void:
	var a: IceField = _stream_field()
	var b: IceField = _stream_field()
	a.set_focus(Vector2(200.0, -300.0))
	b.set_focus(Vector2(200.0, -300.0))
	var clock0: float = Clock.game_time
	# a: one step per "frame"; b: bursts of 1, 3, 4 and 16 steps (warp factors), the same total.
	for i: int in 1920:
		Clock.advance(DT)
		a.step(DT)
	Clock.game_time = clock0
	var burst: Array[int] = [1, 3, 4, 16]
	var done: int = 0
	var k: int = 0
	while done < 1920:
		var n: int = mini(burst[k % burst.size()], 1920 - done)
		for i: int in n:
			Clock.advance(DT)
			b.step(DT)
		done += n
		k += 1
	assert_eq(a.to_dict(), b.to_dict(), "identical field")
	assert_gt(a.pieces.size(), 10)


func test_the_spatial_hash_finds_what_a_brute_force_scan_finds() -> void:
	var f: IceField = _field(0.00001)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i: int in 300:
		var k: IcePiece.Kind = IcePiece.Kind.BERGY if i % 3 == 0 else IcePiece.Kind.GROWLER
		_lone_piece(f, k, Vector2(rng.randf_range(-800.0, 800.0), rng.randf_range(-800.0, 800.0)))
	f.set_focus(Vector2(5000.0, 5000.0))
	f.step(1.0)  # a coarse step rebuilds the hash
	for q: int in 40:
		var c := Vector2(rng.randf_range(-900.0, 900.0), rng.randf_range(-900.0, 900.0))
		var r: float = rng.randf_range(10.0, 300.0)
		var want: Array[IcePiece] = []
		for p: IcePiece in f.pieces:
			if p.pos.distance_to(c) <= r:
				want.append(p)
		var got: Array[IcePiece] = f.pieces_within(c, r)
		assert_eq(got.size(), want.size(), "query %d" % q)
		for p: IcePiece in want:
			assert_true(got.has(p))
	assert_eq(f.pieces_within(Vector2(1e5, 1e5), 60.0).size(), 0)


func test_the_hash_follows_pieces_that_move_between_rebuilds() -> void:
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(5.0, 0.0)
	var f: IceField = _field(0.00001)
	f.set_focus(Vector2.ZERO)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 0.0))
	p.vel = Vector2(5.0, 0.0)
	f.step(1.0)
	_inner(f, 30, DT)
	assert_gt(p.pos.x, 4.0)
	var got: Array[IcePiece] = f.pieces_within(p.pos, 5.0)
	assert_true(got.has(p), "found at its live position, not the rebuilt cell")


func _real_field(calving: float) -> IceField:
	RegionLoader.load_region(RegionIndex.path_for(NORTH_ID))
	Waves.current_fn = Callable()  # slack water: the outflow alone
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	var r := RegionData.new()
	var g: IslandData = _real.island(&"glacier").duplicate() as IslandData
	g.calving = calving
	r.islands = [g] as Array[IslandData]
	r.docks = _real.docks
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = true
	_fields.append(f)
	return f


func test_a_warm_start_fills_the_inlet_from_the_face_to_the_mouth() -> void:
	var f: IceField = _real_field(1.0)
	var t0: int = Time.get_ticks_usec()  # wall clock for the log only
	f.spawn_field()
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	gut.p(
		(
			"warm start: %.0f ms, %d bergy bits and growlers, %d brash"
			% [ms, f.pieces.size(), f.brash.size()]
		)
	)
	var shape: IslandShapes.FjordShape = (
		IslandShapes.shape(_real.island(&"glacier")) as IslandShapes.FjordShape
	)
	var inv: Transform3D = shape.world.affine_inverse()
	var thirds: Array[int] = [0, 0, 0]
	var len: float = shape.face_t()
	for p: IcePiece in f.pieces:
		var l: Vector3 = inv * Vector3(p.pos.x, 0.0, p.pos.y)
		var t: float = shape.along(Vector2(l.x, l.z))
		thirds[clampi(int(3.0 * t / len), 0, 2)] += 1
	gut.p("pieces by third (mouth, middle, face): %s" % [thirds])
	for i: int in 3:
		assert_gt(thirds[i], 0, "ice in third %d of the inlet" % i)
	assert_gt(f.brash.size(), 0)
	assert_lte(f.pieces.size(), _cfg.max_pieces)


func test_a_warm_start_uses_the_tide_phase_of_the_matching_earlier_time() -> void:
	var seen := PackedFloat64Array()
	Waves.current_fn = func(_p: Vector2) -> Vector2:
		seen.append(Clock.game_time)
		return Vector2.ZERO
	var f: IceField = _field(1.0, _cfg)
	Clock.game_time = 100.0 * 3600.0
	f.advance(_cfg.warm_start_s)
	assert_eq(Clock.game_time, 100.0 * 3600.0, "the clock is put back exactly")
	assert_gt(seen.size(), 100)
	var rate: float = Clock.day_rate
	var first_want: float = 100.0 * 3600.0 - (_cfg.warm_start_s - _cfg.warm_dt_s) * rate
	var step_g: float = _cfg.warm_dt_s * rate
	assert_gte(seen[0], first_want - step_g * 0.01, "no earlier than 12 sim hours before")
	assert_lt(seen[0], 100.0 * 3600.0 - 6.0 * 3600.0 * rate, "the first ice is hours back")
	assert_almost_eq(seen[seen.size() - 1], 100.0 * 3600.0, step_g * 1.01, "and ends now")
	for i: int in range(1, seen.size()):
		assert_gte(seen[i], seen[i - 1], "game time never runs back")


func test_a_warm_start_leaves_out_only_ice_that_would_be_gone_anyway() -> void:
	# advance does not step a newborn piece whose life ends before the advance does; run in
	# 60 s pieces (nothing left to skip) the same field must end with the same contact ice.
	var a: IceField = _field(1.0, _cfg)
	var b: IceField = _field(1.0, _cfg)
	a.advance(_cfg.warm_start_s)
	for i: int in int(_cfg.warm_start_s / 60.0):
		b.advance(60.0)
	assert_gt(a.pieces.size(), 10)
	assert_eq(a.pieces.size(), b.pieces.size())
	for i: int in a.pieces.size():
		assert_eq(a.pieces[i].to_array(), b.pieces[i].to_array(), "piece %d" % i)
	assert_lt(a.brash.size(), b.brash.size() + 1, "and no more brash")


func test_a_warm_start_with_tight_caps_cuts_the_same_pieces_as_a_full_run() -> void:
	# Skipped newborns count toward the caps, so the caps bind exactly as when everything is
	# stepped (the run in 60 s pieces skips nothing).
	var c: IceConfig = _cfg.duplicate() as IceConfig
	c.max_pieces = 24
	c.max_brash = 60
	var a: IceField = _field(1.0, c)
	var b: IceField = _field(1.0, c)
	a.advance(c.warm_start_s)
	for i: int in int(c.warm_start_s / 60.0):
		b.advance(60.0)
	assert_eq(a.pieces.size(), b.pieces.size())
	assert_eq(a.brash.size(), b.brash.size())
	for i: int in a.pieces.size():
		assert_eq(a.pieces[i].to_array(), b.pieces[i].to_array(), "piece %d" % i)


func test_advance_marks_its_calvings_and_touches_no_boat() -> void:
	var f: IceField = _field(4.0, _cfg)
	var boat := BoatPhysics.new(BoatConfig.new())
	boat.pos = Vector2(12.0, 34.0)
	boat.u = 2.5
	f.boat = boat
	f.advance(3.0 * 3600.0)
	assert_gt(_calved_advancing.size(), 5)
	for flag: bool in _calved_advancing:
		assert_true(flag, "advance's calvings say so")
	assert_false(f.advancing, "and the flag drops after")
	assert_eq(boat.pos, Vector2(12.0, 34.0))
	assert_eq(boat.u, 2.5)
	_calved_advancing.clear()
	f.calve_now()
	assert_eq(_calved_advancing, [false] as Array[bool], "a live calving does not")


func test_a_skip_of_eight_game_hours_advances_2400_sim_seconds() -> void:
	var f: IceField = _field(0.00001, _cfg)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.BERGY, Vector2(0.0, -50.0))
	p.life_s = 1e7
	_inner(f, 10)
	var s0: float = f.sim_time()
	var a0: float = p.age_s
	Clock.skip_game_seconds(8.0 * 3600.0)
	_inner(f, 1)
	assert_almost_eq(f.sim_time() - s0, 2400.0 + DT, 1e-6)
	f.step(1.0)  # a coarse step carries the lone piece's pending time
	assert_almost_eq(p.age_s - a0, 2400.0 + DT + 1.0, _cfg.warm_dt_s)


func test_a_jump_is_capped_at_the_warm_start_length() -> void:
	var f: IceField = _field(0.00001, _cfg)
	_inner(f, 5)
	var s0: float = f.sim_time()
	Clock.skip_game_seconds(10.0 * 86400.0)
	_inner(f, 1)
	assert_almost_eq(f.sim_time() - s0, _cfg.warm_start_s + DT, 1e-6)


func test_a_small_clock_step_is_not_a_jump_and_neither_is_the_first_step() -> void:
	var f: IceField = _field(0.00001, _cfg)
	Clock.skip_game_seconds(86400.0)  # before the field has ever stepped
	_inner(f, 1)
	assert_almost_eq(f.sim_time(), DT, 1e-9, "the first step only learns the clock")
	var s0: float = f.sim_time()
	Clock.skip_game_seconds(_cfg.jump_min_s * 0.5)
	_inner(f, 1)
	assert_almost_eq(f.sim_time() - s0, DT, 1e-9, "under jump_min_s is plain time")
	Clock.skip_game_seconds(-3600.0)
	_inner(f, 1)
	assert_almost_eq(f.sim_time() - s0, 2.0 * DT, 1e-9, "a clock moved back is not advanced")


func _json(d: Dictionary) -> Dictionary:
	var text: String = JSON.stringify(d, "\t", false, true)
	return JSON.parse_string(text) as Dictionary


func test_a_piece_round_trips_exactly_as_doubles() -> void:
	var f: IceField = _stream_field()
	for p: IcePiece in f.pieces + f.brash:
		var a: PackedFloat64Array = p.to_array()
		assert_eq(typeof(a), TYPE_PACKED_FLOAT64_ARRAY)
		var q: IcePiece = IcePiece.from_array(a)
		assert_eq(q.to_array(), a)
		assert_eq(q.pos, p.pos)
		assert_eq(q.mass, p.mass)
		assert_eq(q.outline, p.outline)
		assert_eq(q.draft_m, p.draft_m)
		assert_eq(q.diam_m, p.diam_m)


func test_save_round_trips_pieces_next_calvings_and_rng() -> void:
	var f: IceField = _stream_field()
	_inner(f, 600)
	assert_gt(f.pieces.size(), 5)
	assert_gt(f.brash.size(), 5)
	var g: IceField = _field(6.0, _cfg)
	g.from_dict(f.to_dict().duplicate(true))
	assert_eq(g.pieces.size(), f.pieces.size())
	assert_eq(g.brash.size(), f.brash.size())
	for i: int in f.pieces.size():
		assert_eq(g.pieces[i].to_array(), f.pieces[i].to_array(), "piece %d" % i)
	for i: int in f.brash.size():
		assert_eq(g.brash[i].to_array(), f.brash[i].to_array(), "brash %d" % i)
	assert_eq(g.next_calving_s(), f.next_calving_s())
	assert_eq(g.sim_time(), f.sim_time())
	assert_eq(g.contact_on, f.contact_on)
	assert_eq(g.to_dict(), f.to_dict(), "the whole state, exactly")


func test_a_field_continued_after_a_save_ends_equal_to_one_that_never_saved() -> void:
	var a: IceField = _stream_field(8.0)
	a.set_focus(Vector2(100.0, -500.0))
	_inner(a, 900)
	var saved: Dictionary = a.to_dict().duplicate(true)
	var clock_at_save: float = Clock.game_time
	var calvings: int = _calved.size()
	_inner(a, 1800, 0.5)  # 900 s: calvings (gaps are 2 to 6 minutes here) happen in it
	assert_gt(_calved.size(), calvings, "the continuation calves")
	var b: IceField = _field(8.0, _cfg)
	b.set_focus(Vector2(100.0, -500.0))
	b.from_dict(saved)
	Clock.game_time = clock_at_save
	_inner(b, 1800, 0.5)
	var da: Dictionary = a.to_dict()
	var db: Dictionary = b.to_dict()
	for key: String in da:
		assert_eq(db[key], da[key], "saved key %s" % key)
	assert_eq(b.to_dict(), a.to_dict(), "equal to one that never saved")
	assert_eq(b.pieces.size(), a.pieces.size())
	for i: int in a.pieces.size():
		assert_eq(b.pieces[i].pos, a.pieces[i].pos, "piece %d" % i)


func _moving_focus(step: int) -> Vector2:
	## A focus sweeping across the stub inlet at 20 m/s (steps of 0.05 s), so pieces cross the
	## near_m ring in both directions all the time.
	return Vector2(-700.0 + 1.0 * float(step), -300.0 + 0.4 * float(step))


func _run_moving(f: IceField, from_step: int, to_step: int) -> void:
	for i: int in range(from_step, to_step):
		f.set_focus(_moving_focus(i))
		Clock.advance(0.05)
		f.step(0.05)


func test_a_piece_crossing_near_m_after_a_calving_gets_exactly_its_elapsed_time() -> void:
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.0, 0.0)
	var f: IceField = _field(0.00001)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(500.0, 0.0))
	p.life_s = 1e7
	f.set_focus(Vector2(5000.0, 0.0))
	_inner(f, 24)  # 0.4 s: mid-interval
	f.set_focus(Vector2(450.0, 0.0))  # p is now within near_m
	f.calve_now()  # a calving mid-interval
	_inner(f, 156)  # to 3.0 s
	assert_almost_eq(f.sim_time(), 3.0, 1e-6)
	assert_almost_eq(p.age_s, 3.0, 1e-6, "every second of it, once")


func _closing_run(piece_vel: Vector2, boat_mps: float) -> float:
	## A focus sailing straight at a piece from 600 m at boat_mps, the piece drifting at piece_vel
	## toward it. Returns the closest the piece came to the focus while not yet near (0 = never
	## inside contact_m before being promoted).
	Waves.current_fn = func(_p: Vector2) -> Vector2: return piece_vel
	var f: IceField = _field(0.00001)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 0.0))
	p.vel = piece_vel
	p.life_s = 1e7
	var worst: float = INF
	var t: float = 0.0
	for i: int in 3000:
		t += DT
		f.set_focus(Vector2(-600.0 + boat_mps * t, 0.0))
		f.step(DT)
		var d: float = p.pos.distance_to(Vector2(-600.0 + boat_mps * t, 0.0))
		if not p.near:
			worst = minf(worst, d)
	return worst


func test_a_far_piece_is_near_before_it_can_come_within_contact_m() -> void:
	# A fast boat (15 m/s, 29 kn) and ice at 2 m/s (the Narrows jet) closing head on: the piece
	# is promoted at its next step, at most coarse_dt_s later, long before contact_m.
	var closest: float = _closing_run(Vector2(-2.0, 0.0), 15.0)
	assert_gt(closest, _cfg.contact_m + 20.0, "never near-less inside contact_m, with margin")
	assert_gt(closest, _cfg.near_m - 20.0 - (15.0 + 2.0) * (_cfg.coarse_dt_s + 0.1))


func test_far_pieces_near_the_boat_are_near_at_once_after_a_jump() -> void:
	var f: IceField = _field(0.00001)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(5000.0, 5000.0))
	p.life_s = 1e7
	f.set_focus(Vector2.ZERO)
	_inner(f, 90)
	assert_false(p.near)
	f.set_focus(Vector2(5030.0, 5000.0))  # a teleport (or a load) to 30 m from it
	f.step(DT)
	assert_true(p.near, "promoted in the very step after the jump")
	var a: float = p.age_s
	_inner(f, 5)
	assert_almost_eq(p.age_s - a, 5.0 * DT * p.melt_rate, 1e-9, "and stepped every inner step")


func test_a_piece_extrapolates_from_its_stamp() -> void:
	var f: IceField = _field(0.00001)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(10.0, 10.0))
	p.vel = Vector2(2.0, 0.0)
	p.stamp = 5.0
	assert_eq(p.pos_at(5.0), Vector2(10.0, 10.0))
	assert_eq(p.pos_at(6.5), Vector2(13.0, 10.0))
	assert_eq(p.pos_at(4.0), Vector2(10.0, 10.0), "never backwards")


func test_a_piece_leaving_near_m_is_not_stepped_twice_for_the_same_time() -> void:
	var f: IceField = _field(0.00001)
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(100.0, 0.0))
	p.life_s = 1e7
	f.set_focus(Vector2(0.0, 0.0))
	_inner(f, 20)
	f.set_focus(Vector2(5000.0, 0.0))
	f.calve_now()
	_inner(f, 280)  # to 5.0 s
	assert_between(
		p.age_s, 5.0 - _cfg.coarse_dt_s - 1e-6, 5.0 + 1e-6, "no more than the time passed"
	)
	_inner(f, 60)
	assert_between(p.age_s, 6.0 - _cfg.coarse_dt_s - 1e-6, 6.0 + 1e-6)


func test_a_newborn_gets_no_time_from_before_its_birth() -> void:
	var f: IceField = _field(0.00001)
	_inner(f, 24)  # 0.4 s
	f.calve_now()
	_inner(f, 96)  # to 2.0 s
	assert_gt(f.pieces.size() + f.brash.size(), 20)
	for p: IcePiece in f.pieces + f.brash:
		assert_lte(p.age_s, 2.0 - 0.4 + 1e-6, "no older than the time since the calving")


func test_a_moving_focus_saved_and_loaded_mid_interval_ends_equal_to_the_unsaved_run() -> void:
	var a: IceField = _stream_field(8.0)
	_run_moving(a, 0, 333)  # not on a coarse boundary
	var saved: Dictionary = a.to_dict().duplicate(true)
	var clock_at_save: float = Clock.game_time
	var near_flags: int = 0
	for p: IcePiece in a.pieces:
		near_flags += 1 if p.near else 0
	_run_moving(a, 333, 900)
	var b: IceField = _field(8.0, _cfg)
	b.from_dict(saved)
	Clock.game_time = clock_at_save
	_run_moving(b, 333, 900)
	assert_eq(b.to_dict(), a.to_dict(), "equal to one that never saved")
	assert_eq(b.pieces.size(), a.pieces.size())
	for i: int in a.pieces.size():
		assert_eq(b.pieces[i].to_array(), a.pieces[i].to_array(), "piece %d" % i)
	for i: int in a.brash.size():
		assert_eq(b.brash[i].to_array(), a.brash[i].to_array(), "brash %d" % i)
	gut.p("near pieces when saved: %d of %d" % [near_flags, a.pieces.size()])


func _through_the_real_save(f: IceField, into: IceField) -> Dictionary:
	## SaveGame.register(&"ice", f, true), capture, the JSON text of a save file, then a
	## second field registered the same way and apply: the whole path, SaveVars included.
	SaveGame.clear_registry()
	SaveGame.register(&"ice", f, true)
	var cap: Dictionary = SaveGame.capture(null)
	var text: String = JSON.stringify(cap, "\t", false, true)
	var parsed: Dictionary = JSON.parse_string(text) as Dictionary
	SaveGame.clear_registry()
	SaveGame.register(&"ice", into, true)
	SaveGame.apply(null, parsed)
	return parsed


func test_the_real_save_path_through_json_text_is_exact() -> void:
	var a: IceField = _stream_field(8.0)
	_run_moving(a, 0, 333)
	var b: IceField = _field(8.0, _cfg)
	var saved: Dictionary = _through_the_real_save(a, b)
	SaveGame.clear_registry()
	assert_true((saved["systems"] as Dictionary).has("ice"))
	assert_eq(b.to_dict(), a.to_dict(), "everything saved is back, bit for bit")
	assert_eq(b.sim_time(), a.sim_time())
	assert_eq(b.next_calving_s(), a.next_calving_s())
	assert_eq(b.calve_log(), a.calve_log())
	assert_eq(b.rng_state(0), a.rng_state(0))
	var clock_at_save: float = Clock.game_time
	_run_moving(a, 333, 1200)
	Clock.game_time = clock_at_save
	_run_moving(b, 333, 1200)
	assert_eq(b.to_dict(), a.to_dict(), "and they stay equal")
	assert_gt(a.pieces.size(), 10)
	for i: int in a.pieces.size():
		assert_eq(b.pieces[i].to_array(), a.pieces[i].to_array(), "piece %d" % i)
	for i: int in a.brash.size():
		assert_eq(b.brash[i].to_array(), a.brash[i].to_array(), "brash %d" % i)


func test_a_save_file_keeps_the_scalars_exactly() -> void:
	# next calving times are doubles that JSON text can change in the last bit: they travel as
	# raw bytes, and no plain variable of the field carries them.
	var f: IceField = _stream_field(8.0)
	_inner(f, 777, 0.013)
	var g: IceField = _field(8.0, _cfg)
	g.from_dict(_json(f.to_dict()))
	assert_eq(g.sim_time(), f.sim_time())
	assert_eq(g.next_calving_s(), f.next_calving_s())
	assert_eq(g.calve_log(), f.calve_log())
	assert_eq(g.rng_state(0), f.rng_state(0), "the generator state is not a double")
	var names: Array[String] = []
	for prop: Dictionary in f.get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			names.append(str(prop["name"]))
	for banned: String in ["sim_s", "_acc", "_next_s", "_k", "_k_dt", "_tide_m", "_clock_s"]:
		assert_false(
			names.has(banned), "%s is not a plain variable SaveVars could re-apply" % banned
		)


func test_no_more_than_a_few_pieces_step_in_one_inner_step() -> void:
	var f: IceField = _real_field(1.0)
	f.spawn_field()
	for i: int in 40:
		f.calve_now()
	f.set_focus(f.pieces[0].pos)
	var worst: int = 0
	for i: int in 240:
		var before: int = f.piece_steps()
		f.step(DT)
		worst = maxi(worst, f.piece_steps() - before)
	gut.p(
		(
			"%d contact, %d brash: most pieces stepped in one inner step: %d"
			% [f.pieces.size(), f.brash.size(), worst]
		)
	)
	assert_lt(worst, 60, "the coarse step is spread, not 900 pieces at once")


func test_the_hash_misses_nothing_while_pieces_are_stepped_one_at_a_time() -> void:
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(1.5, -0.7)
	var f: IceField = _field(0.00001)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 200:
		var p: IcePiece = _lone_piece(
			f,
			IcePiece.Kind.GROWLER,
			Vector2(rng.randf_range(-600.0, 600.0), rng.randf_range(-600.0, 600.0))
		)
		p.life_s = 1e7
	f.set_focus(Vector2(5000.0, 5000.0))
	for round_i: int in 6:
		_inner(f, 37)  # stops between coarse steps
		for q: int in 12:
			var c := Vector2(rng.randf_range(-900.0, 900.0), rng.randf_range(-900.0, 900.0))
			var r: float = rng.randf_range(20.0, 250.0)
			var want: int = 0
			for p: IcePiece in f.pieces:
				if p.pos.distance_to(c) <= r:
					want += 1
			assert_eq(f.pieces_within(c, r).size(), want, "round %d query %d" % [round_i, q])


func test_a_save_without_state_warm_starts() -> void:
	var f: IceField = _real_field(1.0)
	assert_eq(f.pieces.size(), 0)
	f.from_dict({})
	assert_gt(f.pieces.size(), 10, "a field with no saved state starts warm")
	assert_gt(f.brash.size(), 10)
	var g: IceField = _real_field(1.0)
	g.from_dict({"pieces": {}})
	assert_gt(g.pieces.size(), 10, "an empty dict is no state either")


func test_a_save_from_other_sources_warm_starts() -> void:
	var f: IceField = _field(6.0, _cfg)
	var d: Dictionary = _json(f.to_dict())
	d["rngs"] = [{}, {}]  # two sources saved, one in this region
	var g: IceField = _field(6.0, _cfg)
	g.from_dict(d)
	assert_gt(g.sim_time(), 0.0)
	assert_gt(g.pieces.size() + g.brash.size(), 0)


func test_the_save_size_with_a_full_field() -> void:
	var f: IceField = _real_field(1.0)
	f.spawn_field()
	for i: int in 400:
		f.calve_now()
	var text: String = JSON.stringify(f.to_dict(), "", false, true)
	gut.p("save: %d pieces, %d brash, %d bytes" % [f.pieces.size(), f.brash.size(), text.length()])
	assert_gt(text.length(), 1000)
