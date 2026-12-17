extends GutTest
## Issue #18: how ice moves. An IceField with stub sources, a stub current and wind, flat water
## unless a test says otherwise; the outflow, grounding and harbour tests run on the Northern
## Sound's real sea floor.

const REGION_ID: StringName = &"northwest"
const KN: float = 0.514444
const BOAT_PATH: String = "res://data/boats/sloop32_physics.tres"
const H: float = 1.0 / 240.0

var _cfg: IceConfig
var _real: RegionData
var _tide_extra: float = 0.0
var _fields: Array[IceField] = []


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig
	_real = load(RegionIndex.path_for(REGION_ID)) as RegionData


func before_each() -> void:
	Waves.current_fn = Callable()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	_tide_extra = 0.0
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)


func after_each() -> void:
	Waves.current_fn = Callable()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	for f: IceField in _fields:
		f.free()
	_fields.clear()


func after_all() -> void:
	RegionLoader.clear()
	Wind.main = null


## A field over a region with these islands (none = no source), in flat 50 m water.
func _field(islands: Array[IslandData] = [], region: RegionData = null) -> IceField:
	var r: RegionData = region
	if r == null:
		r = RegionData.new()
		r.islands = islands
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = true
	_fields.append(f)
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	return f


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


## The Northern Sound's real sea floor and docks, with its glacier calving at `calving`.
func _real_field(calving: float) -> IceField:
	RegionLoader.load_region(RegionIndex.path_for(REGION_ID))
	Waves.current_fn = Callable()  # slack water unless a test sets a current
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


func _piece(kind: IcePiece.Kind, p: Vector2, diam: float = 8.0, free: float = 2.0) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var piece: IcePiece = IcePiece.make(kind, _cfg, rng, p)
	piece.diam0_m = diam
	piece.freeboard0_m = free
	piece.set_scale(1.0)
	return piece


func _run(f: IceField, seconds: float, dt: float = 1.0) -> void:
	for i: int in int(seconds / dt):
		f.step(dt)


func _tau(p: IcePiece) -> float:
	return float(_cfg.drag_tau_s[p.ice_kind])


## Distance a piece starting at rest covers in t s of a constant drift v: v (t − τ(1 − e^(−t/τ))).
func _expect_dist(v: float, tau: float, t: float) -> float:
	return v * (t - tau * (1.0 - exp(-t / tau)))


func test_current_carries_ice() -> void:
	var f: IceField = _field()
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.3, 0.0)
	var bergy: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(0, 0))
	var growler: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(0, 100), 3.0, 0.4)
	f.pieces.append(bergy)
	f.pieces.append(growler)
	var t: float = 5.0 * 25.0  # 5 × the bergy bit's drag_tau_s
	_run(f, t)
	assert_almost_eq(bergy.vel.x, 0.3, 0.3 * 0.02, "bergy bit speed")
	assert_almost_eq(bergy.vel.y, 0.0, 1e-6)
	assert_almost_eq(bergy.pos.x, _expect_dist(0.3, 25.0, t), _expect_dist(0.3, 25.0, t) * 0.02)
	assert_almost_eq(growler.vel.x, 0.3, 0.3 * 0.02, "growler speed")
	assert_almost_eq(growler.pos.x, _expect_dist(0.3, 10.0, t), _expect_dist(0.3, 10.0, t) * 0.02)


func test_brash_follows_the_current_too() -> void:
	var f: IceField = _field()
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.0, -0.2)
	var b: IcePiece = _piece(IcePiece.Kind.BRASH, Vector2(5, 5), 1.0, 0.2)
	f.brash.append(b)
	_run(f, 100.0)
	assert_almost_eq(b.vel.y, -0.2, 0.2 * 0.02)


func test_windage_scales_with_the_kind() -> void:
	var f: IceField = _field()
	# 15 kn from the north: the air goes south (+z).
	Wind.main = Wind.new(3, 0.0, 15.0 * KN, 0.0)
	var bergy: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(0, 0))
	var growler: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(200, 0), 3.0, 0.4)
	f.pieces.append(bergy)
	f.pieces.append(growler)
	_run(f, 400.0)
	var w10: float = 15.0 * KN
	assert_almost_eq(bergy.vel.length(), float(_cfg.windage["bergy"]) * w10, 0.002)
	assert_almost_eq(growler.vel.length(), float(_cfg.windage["growler"]) * w10, 0.002)
	assert_almost_eq(
		growler.vel.length() / bergy.vel.length(), 0.5, 0.01, "half a bergy bit's drift"
	)
	assert_gt(bergy.vel.y, 0.0, "downwind")
	assert_almost_eq(bergy.vel.x, 0.0, 1e-4)
	assert_gt(growler.vel.y, 0.0)


## Local (x, local z) of the inlet at t metres up from its mouth, in the world.
func _inlet_point(d: IslandData, t: float) -> Vector2:
	var s := IslandShapes.shape(d) as IslandShapes.FjordShape
	var w: Vector3 = s.world * Vector3(s.centre_x(t), 0.0, s.half_len - t)
	return Vector2(w.x, w.z)


func test_outflow_runs_seaward_and_fades_past_the_mouth() -> void:
	var f: IceField = _real_field(1.0)
	var d: IslandData = _real.island(&"glacier")
	var rot: float = deg_to_rad(d.rotation_deg)
	var seaward := -Vector2(sin(rot), -cos(rot))
	var mid: Vector2 = _inlet_point(d, 1500.0)
	var piece: IcePiece = _piece(IcePiece.Kind.BERGY, mid)
	f.pieces.append(piece)
	_run(f, 5.0 * 25.0)
	assert_almost_eq(piece.vel.length(), _cfg.outflow_mps, _cfg.outflow_mps * 0.05, "outflow speed")
	assert_gt(piece.vel.normalized().dot(seaward), 0.999, "seaward along the axis")
	# Past the mouth the drift fades to 0 within outflow_fade_m.
	var out: Vector2 = d.position + seaward * (1500.0 + _cfg.outflow_fade_m)
	assert_almost_eq(f.drift_at(out, &"bergy").length(), 0.0, 1e-6, "none a fade length out")
	var half: Vector2 = d.position + seaward * (1500.0 + _cfg.outflow_fade_m * 0.5)
	assert_almost_eq(f.drift_at(half, &"bergy").length(), _cfg.outflow_mps * 0.5, 1e-6)
	var at_mouth: Vector2 = d.position + seaward * 1500.0
	assert_almost_eq(f.drift_at(at_mouth, &"bergy").length(), _cfg.outflow_mps, 1e-6)


func test_grounding_on_shoals_and_lifting_off_on_the_tide() -> void:
	var f: IceField = _field()
	# 50 m of water west of x = 100, a shelf 8 m deep (+ the tide) east of it.
	Seabed.depth_override = func(p: Vector2) -> float:
		return 50.0 if p.x < 100.0 else 8.0 + _tide_extra
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.3, 0.0)
	var piece: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(60, 0), 10.0, 3.0)
	assert_almost_eq(piece.draft_m, 12.0, 1e-6)
	f.pieces.append(piece)
	_run(f, 300.0)
	assert_true(piece.grounded, "stopped on the shelf's edge")
	assert_lt(piece.pos.x, 100.0)
	assert_eq(piece.vel, Vector2.ZERO)
	var stuck: Vector2 = piece.pos
	_run(f, 200.0)
	assert_eq(piece.pos, stuck, "held fast while the water is 8 m")
	_tide_extra = 3.9  # 11.9 m: still short of 12
	_run(f, 5.0)
	assert_true(piece.grounded)
	_tide_extra = 4.5  # 12.5 m
	f.step(1.0)
	assert_false(piece.grounded, "lifted off")
	_run(f, 60.0)
	assert_gt(piece.pos.x, stuck.x, "and drifting again")


func test_land_is_never_reached() -> void:
	var f: IceField = _real_field(1.0)
	# A strong set across the inlet pushes ice at its walls.
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.3, 0.0)
	Wind.main = Wind.new(3, deg_to_rad(270.0), 12.0 * KN, 0.0)
	var worst: int = 0
	var grounded_seen: int = 0
	for i: int in 360:  # 6 sim hours
		f.advance(60.0)
		for p: IcePiece in f.pieces:
			if Seabed.is_land(p.pos):
				worst += 1
			if p.grounded:
				grounded_seen += 1
		for p: IcePiece in f.brash:
			if Seabed.is_land(p.pos):
				worst += 1
	assert_eq(worst, 0, "no piece on land")
	assert_gt(f.pieces.size(), 5, "the field is not empty")
	assert_gt(grounded_seen, 0, "ice did meet the walls")


func test_harbour_pockets_stay_clear() -> void:
	var f: IceField = _real_field(1.0)
	# Wind down the inlet (from its head) sends the ice past the docks.
	var from: float = deg_to_rad(_real.island(&"glacier").rotation_deg)
	Wind.main = Wind.new(3, from, 20.0 * KN, 0.0)
	var limit: float = _cfg.harbour_clear_m - 5.0
	var nearest: float = INF
	for i: int in 360:
		f.advance(60.0)
		for dock: DockData in _real.docks:
			for p: IcePiece in f.pieces:
				var d: float = p.pos.distance_to(dock.position)
				nearest = minf(nearest, d)
				assert_gt(d, limit, "contact piece in the pocket of %s" % dock.id)
			for p: IcePiece in f.brash:
				assert_gt(p.pos.distance_to(dock.position), limit)
	assert_lt(nearest, _cfg.harbour_clear_m + 60.0, "ice did come to a dock (the test bites)")


## Game time of the next peak of Tide.norm_rate (the ebb: its minimum, −1 at best) or of the
## flood (its maximum) at or after `from`, found by a 60 s scan and a bisection of the slope.
func _tide_peak(from: float, flood: bool) -> float:
	var dir: float = 1.0 if flood else -1.0
	var t: float = from
	var prev: float = dir * Tide.norm_rate(t)
	var best_t: float = t
	var best: float = prev
	# Walk to the first local maximum of dir x rate past the rise.
	var rising: bool = false
	while t < from + 14.0 * 3600.0:
		t += 60.0
		var v: float = dir * Tide.norm_rate(t)
		if v > prev:
			rising = true
		elif rising and v < prev:
			break
		prev = v
		if v > best:
			best = v
			best_t = t
	return best_t


func _seaward_count(f: IceField) -> int:
	var n: int = 0
	for p: IcePiece in f.pieces:
		if f.outside_inlet(f.piece_pos(p)):
			n += 1
	return n


## How far down the inlet the zone reaches: the smallest "metres up from the mouth" of any cell
## (negative = out past the mouth), so a smaller number is farther from the face.
func _farthest_cell(f: IceField) -> float:
	var far: float = INF
	for c: Vector2 in f.zone.cells():
		far = minf(far, float(f.zone.along_fn.call(c)))
	return far


## Game time of the next slack water at or after `from`: norm_rate crossing zero upward (the end
## of the ebb, low water) or downward (the end of the flood, high water).
func _slack(from: float, upward: bool) -> float:
	var t: float = from
	var prev: float = Tide.norm_rate(t)
	while t < from + 14.0 * 3600.0:
		t += 60.0
		var v: float = Tide.norm_rate(t)
		if (upward and prev < 0.0 and v >= 0.0) or (not upward and prev > 0.0 and v <= 0.0):
			return t
		prev = v
	return t


## The field at game time `t_to`: advanced there from `t_from` (both with the real tide).
func _advance_to(f: IceField, t_from: float, t_to: float) -> void:
	Clock.game_time = t_to
	f.advance((t_to - t_from) / Clock.day_rate)


## A warm-started field in the real Northern Sound with the real tide, fixed seed, no wind, and
## the game time of a strong ebb's peak (at least 0.8 of the largest rate: the tide has a
## diurnal inequality), which is where the warm start ends.
func _tidal_field() -> IceField:
	var f: IceField = _real_field(1.0)
	RegionLoader.load_region(RegionIndex.path_for(REGION_ID))  # the real tidal current again
	assert_true(Waves.current_fn.is_valid())
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	var t_ebb: float = _tide_peak(86400.0 * 3.0, false)
	while Tide.norm_rate(t_ebb) > -0.8 and t_ebb < 86400.0 * 30.0:
		t_ebb = _tide_peak(t_ebb + 4.0 * 3600.0, false)
	assert_lt(Tide.norm_rate(t_ebb), -0.8, "a strong ebb peak")
	Clock.game_time = t_ebb
	f.spawn_field()
	return f


func _report(tag: String, f: IceField) -> String:
	return (
		"%s: %d of %d pieces seaward of the mouth, zone reaches %.0f m past it, tide %.2f"
		% [
			tag,
			_seaward_count(f),
			f.pieces.size(),
			-_farthest_cell(f),
			Tide.norm_rate(Clock.game_time)
		]
	)


## The field at the end of an ebb (low water slack) and at the end of the next flood (high water
## slack), both found from the tide itself, starting from a warm start that ends at a strong
## ebb's peak. [pieces seaward, farthest cell (m up from the mouth), total] for each.
func _slack_measures(game_seed: int) -> Array:
	var rate_was: float = Clock.day_rate
	var clock_was: float = Clock.game_time
	var seed_was: int = Game.seed
	Game.seed = game_seed
	Clock.day_rate = 12.0
	var f: IceField = _tidal_field()
	var t0: float = Clock.game_time
	var t_low: float = _slack(t0, true)
	_advance_to(f, t0, t_low)
	var low: Array = [_seaward_count(f), _farthest_cell(f), f.pieces.size()]
	gut.p(_report("seed %d end of the ebb" % game_seed, f))
	var t_high: float = _slack(t_low + 3600.0, false)
	_advance_to(f, t_low, t_high)
	var high: Array = [_seaward_count(f), _farthest_cell(f), f.pieces.size()]
	gut.p(_report("seed %d end of the flood" % game_seed, f))
	Clock.day_rate = rate_was
	Clock.game_time = clock_was
	Game.seed = seed_was
	return [low, high]


## Section 7, Ebb vs flood: at the end of the ebb (slack water) there are more contact pieces
## seaward of the mouth than at the end of the next flood, and the zone's farthest cell from the
## face is at least 200 m farther out. Slack, not peak flow: ice position is the integral of the
## current, so the tip is half way through its swing at either peak. The project's fixed seed
## (1234) must meet both; six other seeds are measured too: the 200 m always holds, the count
## never goes the wrong way but is a tie on seed 6 (2 and 2), so there it is only "not fewer".
func test_the_field_reaches_farther_out_at_the_end_of_the_ebb_than_at_the_end_of_the_flood(
) -> void:
	for game_seed: int in [1234, 1, 2, 3, 4, 5, 6]:
		var m: Array = _slack_measures(game_seed)
		var low: Array = m[0]
		var high: Array = m[1]
		if game_seed == 1234:
			assert_gt(int(low[0]), int(high[0]), "seed %d: more ice seaward" % game_seed)
		else:
			assert_gte(int(low[0]), int(high[0]), "seed %d: not fewer seaward" % game_seed)
		assert_lte(float(low[1]), float(high[1]) - 200.0, "seed %d: 200 m farther" % game_seed)


func test_yaw_rate_stays_at_its_drawn_rate_without_contact() -> void:
	var f: IceField = _field()
	var piece: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2.ZERO)
	piece.yaw_own = 0.01
	piece.yaw_rate = 0.01
	piece.heading = 0.0
	f.pieces.append(piece)
	_run(f, 300.0)
	assert_almost_eq(piece.yaw_rate, 0.01, 1e-9)
	assert_almost_eq(piece.heading, 3.0, 1e-6, "turned at 0.01 rad/s for 300 s")


func test_a_knocked_spin_relaxes_back() -> void:
	var f: IceField = _field()
	var piece: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2.ZERO)
	piece.yaw_own = 0.002
	piece.yaw_rate = 0.05
	f.pieces.append(piece)
	_run(f, 5.0 * 25.0)
	assert_almost_eq(piece.yaw_rate, 0.002, 0.0005)


func test_contact_force_moves_a_light_piece_not_a_heavy_one() -> void:
	var growler: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2.ZERO, 3.0, 0.4)
	growler.mass = 5000.0  # a 5 t growler
	var bergy: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2.ZERO, 15.0, 5.0)
	bergy.mass = 500000.0  # a 500 t bergy bit
	# A boat pushing at 0.5 m/s: #90's damper alone is 8000 N per m/s of closing speed.
	var push := Vector2(8000.0 * 0.5, 0.0)
	for i: int in 240:  # one second of sub-steps
		growler.add_contact_force(push, growler.pos)
		bergy.add_contact_force(push, bergy.pos)
	assert_almost_eq(growler.vel.x, 4000.0 * 1.0 / (5000.0 * 1.5), 1e-6, "F t / (m (1 + added))")
	assert_gt(growler.vel.x, 0.4, "the growler goes")
	assert_lt(bergy.vel.length(), 0.02, "the bergy bit hardly moves")
	assert_almost_eq(growler.yaw_rate, growler.yaw_own, 1e-9, "a push through the centre: no spin")


func test_an_off_centre_force_turns_the_piece() -> void:
	var piece: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2.ZERO, 4.0, 0.5)
	piece.mass = 4000.0
	piece.yaw_rate = 0.0
	var f := Vector2(600.0, 0.0)
	var at := Vector2(0.0, 1.0)  # 1 m south of the centre, force east
	piece.add_contact_force(f, at)
	var m: float = 4000.0 * (1.0 + _cfg.added_mass)
	var inertia: float = m * 4.0 * 4.0 / 8.0
	# torque (heading sense) = r.x F.y − r.y F.x = −1 × 600
	assert_almost_eq(piece.yaw_rate, -600.0 * H / inertia, 1e-9)
	assert_almost_eq(piece.vel.x, 600.0 * H / m, 1e-9)


func test_a_grounded_piece_ignores_pushes() -> void:
	var piece: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2.ZERO)
	piece.grounded = true
	piece.add_contact_force(Vector2(1e5, 0.0), Vector2.ZERO)
	assert_eq(piece.vel, Vector2.ZERO)


func test_piece_round_trips_through_an_array() -> void:
	var piece: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(12.5, -40.25), 3.0, 0.4)
	piece.vel = Vector2(0.1, -0.2)
	piece.age_s = 123.0
	var back: IcePiece = IcePiece.from_array(piece.to_array())
	assert_eq(back.kind, IcePiece.Kind.GROWLER)
	assert_eq(back.ice_kind, &"growler")
	assert_almost_eq(back.pos.x, 12.5, 1e-4)
	assert_almost_eq(back.vel.y, -0.2, 1e-6)
	assert_almost_eq(back.mass, piece.mass, piece.mass * 1e-5)
	assert_eq(back.outline.size(), 8)
	assert_almost_eq(back.draft_m, piece.draft_m, 1e-5)


## The real boat (sails down, calm sea) pushing a free piece dead ahead at `speed` m/s; the
## piece's greatest speed over `steps` inner steps, along the push. Drives BoatPhysics,
## HullContact and the field's contact set, not mocks.
func _push_speed(kind: IcePiece.Kind, diam: float, free: float, speed: float, steps: int) -> float:
	var amp: float = Waves.cfg().amp_scale
	Waves.cfg().amp_scale = 0.0
	var sea: float = Waves.sea_scale
	Waves.sea_scale = 0.0
	ContactWorld.clear()
	var bp := BoatPhysics.new(load(BOAT_PATH) as BoatConfig)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.heading = 0.0
	bp.u = speed
	var hc := HullContact.new(bp)
	var f: IceField = _field()
	f.boat = bp
	var piece: IcePiece = _piece(kind, Vector2.ZERO, diam, free)
	var ext: float = 0.0
	for o: Vector2 in piece.outline:
		ext = maxf(ext, -o.x)
	piece.pos = Vector2(0.0, -(4.87 + 0.3 + ext))
	f.pieces.append(piece)
	var best: float = 0.0
	var touched: bool = false
	for i: int in steps:
		f.step(1.0 / 60.0)
		bp.step(1.0 / 60.0)
		best = maxf(best, -piece.vel.y)
		touched = touched or hc.in_contact
	assert_true(touched, "the boat touched the piece")
	hc.detach()
	ContactWorld.clear()
	Waves.cfg().amp_scale = amp
	Waves.sea_scale = sea
	return best


func test_a_boat_pushing_a_5_t_growler_at_half_a_metre_a_second_moves_it() -> void:
	var piece: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2.ZERO, 2.5, 0.34)
	assert_almost_eq(piece.mass, 5000.0, 500.0, "a 5 t growler")
	var v: float = _push_speed(IcePiece.Kind.GROWLER, 2.5, 0.34, 0.5, 300)
	gut.p("5 t growler pushed at 0.5 m/s: it reaches %.3f m/s" % v)
	assert_gt(v, 0.2, "the growler is pushed along")


func test_a_500_t_bergy_bit_hardly_moves() -> void:
	var piece: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2.ZERO, 10.0, 2.1)
	assert_almost_eq(piece.mass, 500000.0, 50000.0, "a 500 t bergy bit")
	var v: float = _push_speed(IcePiece.Kind.BERGY, 10.0, 2.1, 0.5, 300)
	gut.p("500 t bergy bit pushed at 0.5 m/s: it reaches %.4f m/s" % v)
	assert_lt(v, 0.02, "under 0.02 m/s")
	assert_gt(v, 0.0, "but it is not nothing")


func test_a_blow_off_the_centre_spins_the_piece_in_contact() -> void:
	var amp: float = Waves.cfg().amp_scale
	Waves.cfg().amp_scale = 0.0
	ContactWorld.clear()
	var bp := BoatPhysics.new(load(BOAT_PATH) as BoatConfig)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.u = 0.6
	var hc := HullContact.new(bp)
	var f: IceField = _field()
	f.boat = bp
	var piece: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2.ZERO, 3.0, 0.5)
	piece.yaw_own = 0.0
	piece.yaw_rate = 0.0
	piece.pos = Vector2(1.6, -(4.87 + 1.6))  # its centre off the bow's line, to starboard
	f.pieces.append(piece)
	var spun: float = 0.0
	for i: int in 240:
		f.step(1.0 / 60.0)
		bp.step(1.0 / 60.0)
		spun = maxf(spun, absf(piece.yaw_rate))
	hc.detach()
	ContactWorld.clear()
	Waves.cfg().amp_scale = amp
	assert_gt(spun, 0.005, "a glancing push turns it")
