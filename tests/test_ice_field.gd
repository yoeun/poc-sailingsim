extends GutTest
## Issue #18: the ice field's own behaviour: calving cadence, melt and the caps, and which
## regions have ice at all (a source is a FJORD island with calving above 0; no code names one).

const NORTH_ID: StringName = &"northwest"
const CODE_DIRS: Array[String] = [
	"res://autoload",
	"res://boat",
	"res://camera",
	"res://learn",
	"res://sim",
	"res://ui",
	"res://water",
	"res://world",
	"res://audio",
]

var _cfg: IceConfig
var _fields: Array[IceField] = []
var _calved: Array[Array] = []


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig


func before_each() -> void:
	Waves.current_fn = Callable()
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	_calved.clear()


func after_each() -> void:
	Waves.current_fn = Callable()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	for f: IceField in _fields:
		f.free()
	_fields.clear()


func after_all() -> void:
	Wind.main = null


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
	f.calved.connect(func(_id: StringName, b: int, g: int) -> void: _calved.append([b, g]))
	_fields.append(f)
	return f


## The sim times of every calving over `hours`, read off the field's log in 12 h legs.
func _calving_times(f: IceField, hours: float) -> PackedFloat64Array:
	var all := PackedFloat64Array()
	var legs: int = ceili(hours / 12.0)
	for i: int in legs:
		f.advance(12.0 * 3600.0)
		for t: float in f.calve_log():
			if all.is_empty() or t > all[all.size() - 1] + 1e-9:
				all.append(t)
	return all


func _gaps(times: PackedFloat64Array) -> PackedFloat64Array:
	var g := PackedFloat64Array()
	var last: float = 0.0
	for t: float in times:
		g.append(t - last)
		last = t
	return g


func _mean(a: PackedFloat64Array) -> float:
	var s: float = 0.0
	for v: float in a:
		s += v
	return s / maxf(a.size(), 1)


func _quick_cfg() -> IceConfig:
	var c: IceConfig = _cfg.duplicate() as IceConfig
	c.warm_dt_s = 600.0  # coarse steps: the cadence does not depend on them
	return c


func test_calving_gaps_and_counts() -> void:
	var f: IceField = _field(1.0, _quick_cfg())
	var times: PackedFloat64Array = _calving_times(f, 72.0)
	var gaps: PackedFloat64Array = _gaps(times)
	assert_gt(gaps.size(), 100, "a calving every half hour or so")
	for g: float in gaps:
		assert_between(g, _cfg.calving_gap_s.x - 1e-6, _cfg.calving_gap_s.y + 1e-6)
	var middle: float = (_cfg.calving_gap_s.x + _cfg.calving_gap_s.y) * 0.5
	assert_almost_eq(_mean(gaps), middle, middle * 0.1, "mean gap")
	assert_eq(_calved.size(), times.size())
	for c: Array in _calved:
		assert_between(c[0] as int, _cfg.calving_bergy.x, _cfg.calving_bergy.y)
		assert_between(c[1] as int, _cfg.calving_growlers.x, _cfg.calving_growlers.y)


func test_a_calving_makes_pieces_in_the_configured_ranges() -> void:
	var f: IceField = _field(1.0)
	for i: int in 20:
		f.clear()
		f.calve_now()
		var bergy: int = f.count(IcePiece.Kind.BERGY)
		var growlers: int = f.count(IcePiece.Kind.GROWLER)
		assert_between(bergy, _cfg.calving_bergy.x, _cfg.calving_bergy.y)
		assert_between(growlers, _cfg.calving_growlers.x, _cfg.calving_growlers.y)
		assert_between(f.count(IcePiece.Kind.BRASH), _cfg.calving_brash.x, _cfg.calving_brash.y)
	for p: IcePiece in f.pieces:
		var wide: Vector2 = (
			_cfg.bergy_diam_m if p.kind == IcePiece.Kind.BERGY else _cfg.growler_diam_m
		)
		assert_between(p.diam_m, wide.x, wide.y)
		assert_gte(Seabed.depth(p.pos), p.draft_m, "in water deeper than its draft")


func test_calving_twice_as_often_halves_the_gap() -> void:
	var one: IceField = _field(1.0, _quick_cfg())
	var two: IceField = _field(2.0, _quick_cfg())
	var g1: float = _mean(_gaps(_calving_times(one, 72.0)))
	var gaps2: PackedFloat64Array = _gaps(_calving_times(two, 72.0))
	assert_almost_eq(_mean(gaps2) / g1, 0.5, 0.05)
	for g: float in gaps2:
		assert_between(g, _cfg.calving_gap_s.x / 2.0 - 1e-6, _cfg.calving_gap_s.y / 2.0 + 1e-6)


func test_the_same_seed_gives_the_same_history() -> void:
	var a: IceField = _field(1.0, _quick_cfg())
	var b: IceField = _field(1.0, _quick_cfg())
	a.advance(24.0 * 3600.0)
	b.advance(24.0 * 3600.0)
	assert_eq(a.calve_log(), b.calve_log())
	assert_eq(a.pieces.size(), b.pieces.size())
	for i: int in a.pieces.size():
		assert_eq(a.pieces[i].pos, b.pieces[i].pos)
		assert_eq(a.pieces[i].diam_m, b.pieces[i].diam_m)


func test_a_different_seed_gives_a_different_history() -> void:
	var a: IceField = _field(1.0, _quick_cfg())
	var seed_was: int = Game.seed
	Game.seed = seed_was + 99
	var b: IceField = _field(1.0, _quick_cfg())
	Game.seed = seed_was
	a.advance(6.0 * 3600.0)
	b.advance(6.0 * 3600.0)
	assert_ne(a.calve_log(), b.calve_log())


func test_brash_only_without_contact() -> void:
	var f: IceField = _field(1.0, null, false)
	f.calve_now()
	assert_eq(f.pieces.size(), 0)
	assert_gte(f.brash.size(), _cfg.calving_brash.x)


func test_next_calving_counts_down() -> void:
	var f: IceField = _field(1.0)
	var t0: float = f.next_calving_s()
	assert_between(t0, _cfg.calving_gap_s.x, _cfg.calving_gap_s.y)
	f.step(10.0)
	assert_almost_eq(f.next_calving_s(), t0 - 10.0, 1e-6)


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


## A field whose source (the stub inlet at the origin, heading north) never calves in a test.
func _quiet_field(cfg: IceConfig = null) -> IceField:
	return _field(0.00001, cfg)


func test_a_small_bergy_bit_becomes_a_growler_and_is_gone_at_its_life() -> void:
	var c: IceConfig = _cfg.duplicate() as IceConfig
	c.outflow_mps = 0.0  # it stays inside the inlet, so its age runs at the plain rate
	var f: IceField = _quiet_field(c)
	# Inside the inlet (t = 1550 m up from the mouth): still water, no wind.
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.BERGY, Vector2(0, -50))
	p.life_s = 20000.0
	var became: float = -1.0
	var steps: int = 0
	while f.pieces.has(p) and steps < 1000:
		f.step(60.0)
		steps += 1
		if became < 0.0 and p.kind == IcePiece.Kind.GROWLER:
			became = p.age_s
			assert_eq(p.ice_kind, &"growler")
			assert_eq(p.damage_pct_per_mps, float(_cfg.damage_pct_per_mps["growler"]))
			assert_eq(p.damage_from_mps, float(_cfg.damage_from_mps["growler"]))
			assert_lt(p.diam_m, _cfg.growler_diam_m.y)
			assert_lt(p.freeboard_m, _cfg.growler_freeboard_m.y)
	assert_gt(became, 0.0, "turned into a growler")
	assert_lt(became, p.life_s, "before its life ends")
	assert_false(f.pieces.has(p), "and was removed")
	assert_between(p.age_s, p.life_s, p.life_s + 60.0 + 1e-6, "gone at life_s")
	assert_between(float(steps) * 60.0, p.life_s, p.life_s + 60.0 + 1e-6)


func test_melt_is_faster_outside_the_inlet() -> void:
	var f: IceField = _quiet_field()
	var inside: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(0, 0))
	var outside: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(0, 2500))
	inside.life_s = 1e6
	outside.life_s = 1e6
	f.step(100.0)
	f.step(100.0)
	assert_almost_eq(inside.age_s, 200.0, 1e-6)
	assert_almost_eq(outside.age_s / inside.age_s, _cfg.melt_outside_factor, 1e-6)
	assert_false(f.outside_inlet(inside.pos))
	assert_true(f.outside_inlet(outside.pos))


func test_size_shrinks_with_the_cube_root_of_the_life_left() -> void:
	var f: IceField = _quiet_field()
	var p: IcePiece = _lone_piece(f, IcePiece.Kind.BERGY, Vector2(0, 0))
	p.life_s = 10000.0
	var d0: float = p.diam_m
	var m0: float = p.mass
	f.step(5000.0)
	var s: float = pow(0.5, 1.0 / 3.0)
	assert_almost_eq(p.diam_m, d0 * s, d0 * 0.01)
	assert_almost_eq(p.mass, m0 * 0.5, m0 * 0.02, "mass goes with the volume")


func test_counts_never_exceed_the_caps() -> void:
	var c: IceConfig = _cfg.duplicate() as IceConfig
	c.max_pieces = 20
	c.max_brash = 70
	var f: IceField = _field(1.0, c)
	for i: int in 60:
		f.calve_now()
		assert_lte(f.pieces.size(), 20)
		assert_lte(f.brash.size(), 70)
	assert_eq(f.pieces.size(), 20)
	assert_eq(f.brash.size(), 70)


func test_the_smallest_growler_goes_first() -> void:
	var c: IceConfig = _cfg.duplicate() as IceConfig
	c.max_pieces = 6
	var f: IceField = _quiet_field(c)
	var bergy: Array[IcePiece] = []
	for i: int in 2:
		bergy.append(_lone_piece(f, IcePiece.Kind.BERGY, Vector2(100 * i, 0)))
	var sizes: Array[float] = [1.6, 2.2, 2.8, 3.4, 4.0, 4.6]
	for s: float in sizes:
		var g: IcePiece = _lone_piece(f, IcePiece.Kind.GROWLER, Vector2(0, 100))
		g.diam0_m = s
		g.set_scale(1.0)
	f.calve_now()
	assert_eq(f.pieces.size(), 6)
	for b: IcePiece in bergy:
		assert_true(f.pieces.has(b), "bergy bits stay while growlers can go")
	var smallest: float = INF
	for p: IcePiece in f.pieces:
		if p.kind == IcePiece.Kind.GROWLER:
			smallest = minf(smallest, p.diam_m)
	# The calving's own growlers are anywhere in 1.5-5 m; the 1.6 m one we put in is long gone.
	assert_gt(smallest, 1.6, "the smallest growler went first")


func test_sources_are_fjord_islands_with_calving() -> void:
	var r := RegionData.new()
	r.islands = [_fjord(1.0), _fjord(0.0)] as Array[IslandData]
	assert_eq(IceField.sources(r).size(), 1)
	assert_eq(IceField.sources(null).size(), 0)


func test_a_calving_on_a_rocky_island_warns_and_is_ignored() -> void:
	var rocky := IslandData.new()
	rocky.id = &"stub_rocky"
	rocky.type = IslandData.Type.ROCKY_FIR
	rocky.calving = 1.0
	var r := RegionData.new()
	r.islands = [rocky] as Array[IslandData]
	assert_eq(IceField.sources(r).size(), 0)
	assert_push_warning("not a FJORD")


func test_the_shipped_regions_have_no_source_without_a_calving_glacier() -> void:
	# The Calder Islands (no FJORD at all) and a Northern Sound whose glacier has calving 0.
	var calder := load(RegionIndex.default_path()) as RegionData
	assert_eq(IceField.sources(calder).size(), 0, "no ice in the tropics")
	var north := load(RegionIndex.path_for(NORTH_ID)) as RegionData
	var glacier: IslandData = null
	for d: IslandData in north.islands:
		if d.type == IslandData.Type.FJORD:
			glacier = d
	assert_not_null(glacier)
	var was: float = glacier.calving
	glacier.calving = 0.0
	assert_eq(IceField.sources(north).size(), 0, "calving 0: no ice")
	glacier.calving = 1.0
	assert_eq(IceField.sources(north).size(), 1, "calving above 0: one source")
	glacier.calving = was


func _gd_files(dir: String, out: Array[String]) -> void:
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d: String in DirAccess.get_directories_at(dir):
		_gd_files(dir + "/" + d, out)


func test_no_code_names_a_region_or_the_glacier() -> void:
	var files: Array[String] = []
	for dir: String in CODE_DIRS:
		_gd_files(dir, files)
	assert_gt(files.size(), 100)
	var bad: Array[String] = []
	for path: String in files:
		var text: String = FileAccess.get_file_as_string(path)
		if text.contains('"northwest"') or text.contains('"glacier"'):
			bad.append(path)
	assert_eq(bad, [] as Array[String], "region literals outside tests")


# --- a warm start leaves the player's boat in clear water ---


func _within(f: IceField, at: Vector2, r_m: float) -> int:
	var n: int = 0
	for p: IcePiece in f.pieces:
		if p.pos.distance_to(at) <= r_m:
			n += 1
	return n


func test_a_warm_start_never_leaves_a_piece_within_contact_m_of_the_boat() -> void:
	var a: IceField = _field(1.0)
	a.spawn_field()
	assert_gt(a.pieces.size(), 10, "a field")
	var at: Vector2 = a.pieces[a.pieces.size() / 2].pos  # where the ice is thick (no boat yet)
	assert_gt(_within(a, at, _cfg.contact_m), 0, "control: ice lies there without a boat")
	var b: IceField = _field(1.0)
	b.set_focus(at)  # the boat at anchor right there
	b.spawn_field()
	assert_eq(_within(b, at, _cfg.contact_m), 0, "dense field: clear round the boat")
	assert_lt(b.pieces.size(), a.pieces.size(), "only those pieces are gone")
	assert_eq(b.contact_count(), 0)
	# An old save without ice warm-starts the same way.
	var c: IceField = _field(1.0)
	c.set_focus(at)
	c.from_dict({})
	assert_gt(c.pieces.size(), 10, "it warm-started")
	assert_eq(_within(c, at, _cfg.contact_m), 0, "an old save: clear round the boat")
	# The field's own books agree: the zone and the hash hold no stale piece.
	assert_eq(c.pieces_within(at, _cfg.contact_m).size(), 0, "the hash too")
	c.step(1.0 / 60.0)
	assert_eq(c.contact_count(), 0, "nothing joins the contact set")


# --- the steps written out (IceField._step_far, _step_piece, _step_near and IceHash.moved) ---
#
# For speed those inline _advance_piece, _wheel_add, _near_a_pocket, _water_ok, _melt (its light half),
# IceHash.cell_of and the player test. The functions below are the steps as they were before, built
# from those functions, so that the two can not drift apart unnoticed: the same field is stepped both
# ways and the pieces, the near list and the wheel must come out equal.


## A field with two docks, land to the north, shoals to the east and about 120 pieces of every kind
## around the docks, some inside the pockets, some grounded, all with their own velocities.
func _varied_field() -> IceField:
	Seabed.depth_override = func(p: Vector2) -> float: return 30.0 - p.x * 0.03
	Seabed.bottom_override = func(p: Vector2) -> Seabed.Bottom:
		return Seabed.Bottom.LAND if p.y > 500.0 else Seabed.Bottom.SAND
	var r := RegionData.new()
	r.islands = [_fjord(1.0)] as Array[IslandData]
	for at: Vector2 in [Vector2(0.0, 0.0), Vector2(300.0, 150.0)]:
		var d := DockData.new()
		d.position = at
		r.docks.append(d)
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = true
	_fields.append(f)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i: int in 120:
		var kind: IcePiece.Kind = [IcePiece.Kind.BERGY, IcePiece.Kind.GROWLER, IcePiece.Kind.BRASH][
			i % 3
		]
		var at := Vector2(rng.randf_range(-500.0, 1200.0), rng.randf_range(-600.0, 520.0))
		var p: IcePiece = IcePiece.make(kind, _cfg, rng, at)
		p.vel = Vector2(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0))
		p.tgt = Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
		p.life_s = rng.randf_range(60.0, 400.0)
		(f.brash if kind == IcePiece.Kind.BRASH else f.pieces).append(p)
	f.set_focus(Vector2(150.0, 50.0))
	f.step(0.0)
	return f


## _step_piece as it was: _near_a_pocket, _water_ok and _melt called.
func _ref_step_piece(f: IceField, p: IcePiece, dt: float, full: bool) -> bool:
	f._c.steps += 1
	var k: float = 1.0 - exp(-dt / f._c.tau[p.kind])
	if p.grounded and f._water_ok(p, p.pos):
		p.grounded = false
	if full:
		p.tgt = f._drift(p.pos, f._c.windage[p.kind])
	var pocket: bool = f._near_a_pocket(p.pos)
	if p.grounded:
		p.vel = Vector2.ZERO
	else:
		var v0: Vector2 = p.vel
		p.vel += (p.tgt - p.vel) * k
		var tau: float = f._c.tau[p.kind]
		var np: Vector2 = p.pos + p.tgt * dt + (v0 - p.tgt) * (tau * k)
		if pocket:
			np = f._hold_out_of_pockets(p.pos, np)
		if f._water_ok(p, np):
			p.pos = np
		else:
			p.grounded = true
			p.vel = Vector2.ZERO
	if pocket:
		f._push_out_of_pockets(p, dt)
	if full:
		p.env_last = p.stamp
	p.yaw_rate += (p.yaw_own - p.yaw_rate) * k
	p.heading = fposmod(p.heading + p.yaw_rate * dt, TAU)
	return f._melt(p, dt, full)


## _advance_piece with the reference _step_piece.
func _ref_advance(f: IceField, p: IcePiece, now: float, full: bool) -> bool:
	var dt: float = now - p.stamp
	if dt <= 1e-12:
		return true
	p.stamp = now
	return _ref_step_piece(f, p, dt, full)


## _step_far as it was: _advance_piece, IceHash.cell_of, _has_player, _interval and _wheel_add.
func _ref_step_far(f: IceField, p: IcePiece, now: float) -> void:
	if not _ref_advance(f, p, now, now >= p.env_last + f.config.env_dt_s - 1e-9):
		f._remove(p)
		return
	var is_brash: bool = p.kind == IcePiece.Kind.BRASH
	if not is_brash:
		if p.hashed and IceHash.cell_of(p.pos) != p.cell:  # IceHash.moved as it was
			f._hash._take(p)
			f._hash._add(p)
		if (
			f._has_player()
			and p.pos.distance_squared_to(f._player_pos()) <= (f.config.near_m * f.config.near_m)
		):
			p.near = true
			f._c.near.append(p)
			return
	p.due = now + f._interval(is_brash)
	f._wheel_add(p)


func _same_field(a: IceField, b: IceField, what: String) -> void:
	assert_eq(a.pieces.size(), b.pieces.size(), what + ": pieces")
	assert_eq(a.brash.size(), b.brash.size(), what + ": brash")
	assert_eq(a._c.near.size(), b._c.near.size(), what + ": near list")
	var wa: int = 0
	var wb: int = 0
	for bucket: Array in a._c.wheel:
		wa += bucket.size()
	for bucket: Array in b._c.wheel:
		wb += bucket.size()
	assert_eq(wa, wb, what + ": wheel entries")
	var la: Array[IcePiece] = a.pieces + a.brash
	var lb: Array[IcePiece] = b.pieces + b.brash
	for i: int in mini(la.size(), lb.size()):
		if la[i].to_array() != lb[i].to_array() or la[i].hashed != lb[i].hashed:
			fail_test("%s: piece %d differs" % [what, i])
			return


func test_the_written_out_far_step_matches_the_functions_it_replaces() -> void:
	var a: IceField = _varied_field()
	var b: IceField = _varied_field()
	_same_field(a, b, "to begin with")
	var grounded: int = 0
	for round_n: int in 8:
		var now: float = a._st.sim_s + 2.0 * float(round_n + 1)
		for f: IceField in [a, b]:
			f._read_seabed()
			f._c.far_on = f._has_player()
			f._c.far_at = f._player_pos()
			f._c.far_r2 = f.config.near_m * f.config.near_m
		for p: IcePiece in a.pieces + a.brash:
			if not p.dead and not p.near:
				a._step_far(p, now)
		for p: IcePiece in b.pieces + b.brash:
			if not p.dead and not p.near:
				_ref_step_far(b, p, now)
		_same_field(a, b, "round %d" % round_n)
	for p: IcePiece in a.pieces:
		if p.grounded:
			grounded += 1
	assert_gt(grounded, 0, "the field had grounded pieces")
	assert_gt(a._c.near.size(), 0, "and pieces that went near")


func test_the_written_out_near_step_matches_the_functions_it_replaces() -> void:
	var a: IceField = _varied_field()
	var b: IceField = _varied_field()
	for f: IceField in [a, b]:
		for p: IcePiece in f.pieces:  # everything near, so every piece takes the light step
			if not p.near:
				p.near = true
				f._c.near.append(p)
	var now: float = a._st.sim_s
	for i: int in 240:
		now += 1.0 / 60.0
		a._read_seabed()
		a._step_near(now)
		b._read_seabed()
		_ref_step_near(b, now)
	_same_field(a, b, "after 240 near steps")
	var pocketed: int = 0
	for p: IcePiece in a.pieces:
		if a._near_a_pocket(p.pos):
			pocketed += 1
	assert_gt(pocketed, 0, "some pieces were in or near the pockets")


## _step_near as it was: the light step with _near_a_pocket and _water_ok called.
func _ref_step_near(f: IceField, now: float) -> void:
	var near: Array[IcePiece] = f._c.near
	var k: int = near.size() - 1
	while k >= 0:
		var p: IcePiece = near[k]
		if p.dead:
			near.remove_at(k)
		elif now >= p.env_last + f.config.env_dt_s - 1e-9:
			f._step_near_full(p, now, k)
		else:
			var dt: float = now - p.stamp
			if dt > 1e-12:
				p.stamp = now
				f._c.steps += 1
				if dt != f._c.kk_dt:
					f._c.kk_dt = dt
					for kind: int in 3:
						f._c.kk[kind] = 1.0 - exp(-dt / f._c.tau[kind])
				var kk: float = f._c.kk[p.kind]
				var pocket: bool = f._near_a_pocket(p.pos)
				if p.grounded:
					if f._water_ok(p, p.pos):
						p.grounded = false
					else:
						p.vel = Vector2.ZERO
				if not p.grounded:
					var v0: Vector2 = p.vel
					p.vel += (p.tgt - p.vel) * kk
					var np: Vector2 = p.pos + (v0 + p.vel) * 0.5 * dt
					if pocket:
						np = f._hold_out_of_pockets(p.pos, np)
					if Seabed.is_land(np):
						p.vel = Vector2.ZERO
					else:
						p.pos = np
				if pocket:
					f._push_out_of_pockets(p, dt)
				p.yaw_rate += (p.yaw_own - p.yaw_rate) * kk
				p.heading = fposmod(p.heading + p.yaw_rate * dt, TAU)
				p.age_s += dt * p.melt_rate
				if p.age_s >= p.life_s:
					near.remove_at(k)
					f._remove(p)
		k -= 1
