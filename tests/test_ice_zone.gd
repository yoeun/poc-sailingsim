extends GutTest
## Issue #18: the charted ice zone. The grid IceField builds from its contact pieces, its queries,
## the version that tells the chart when to redraw, the rebuild spread over inner steps, and
## what a warm start, a time jump, clear() and a load do to it.

const DT: float = 1.0 / 60.0

var _cfg: IceConfig
var _fields: Array[IceField] = []
var _clock_was: float = 0.0
var _rate_was: float = 12.0
var _paused_was: bool = false


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig


func before_each() -> void:
	Waves.current_fn = Callable()
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	_clock_was = Clock.game_time
	_rate_was = Clock.day_rate
	_paused_was = Clock.paused
	Clock.day_rate = 12.0
	Clock.paused = false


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


func _fjord(calving: float) -> IslandData:
	var d := IslandData.new()
	d.id = &"stub_fjord"
	d.type = IslandData.Type.FJORD
	d.position = Vector2(0.0, -6000.0)
	d.radius_m = 1500.0
	d.calving = calving
	d.seed = 11
	return d


## A field far from where the test pieces are (so the outflow and melt rules stay out of the way).
func _field(calving: float = 0.0001, contact: bool = true) -> IceField:
	var r := RegionData.new()
	r.islands = [_fjord(calving)] as Array[IslandData]
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = contact
	_fields.append(f)
	return f


func _add(f: IceField, at: Vector2, kind: IcePiece.Kind = IcePiece.Kind.GROWLER) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var p: IcePiece = IcePiece.make(kind, _cfg, rng, at)
	p.grounded = true  # held in place: the zone tests are about the grid, not the drift
	f.pieces.append(p)
	return p


func _scatter(
	f: IceField, n: int, rng_seed: int, half: float, centre: Vector2 = Vector2.ZERO
) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	for i: int in n:
		var at := centre + Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		_add(f, at, IcePiece.Kind.BERGY if i % 4 == 0 else IcePiece.Kind.GROWLER)


## Connected components (4-neighbours) of the zone's cells.
func _components(z: IceZone) -> int:
	var cells: Dictionary = {}
	for c: Vector2 in z.cells():
		cells[Vector2i((c / z.grid_m).floor())] = true
	var seen: Dictionary = {}
	var n: int = 0
	for s: Vector2i in cells:
		if seen.has(s):
			continue
		n += 1
		var stack: Array[Vector2i] = [s]
		seen[s] = true
		while not stack.is_empty():
			var k: Vector2i = stack.pop_back()
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if cells.has(k + d) and not seen.has(k + d):
					seen[k + d] = true
					stack.append(k + d)
	return n


func test_every_contact_piece_is_inside_the_zone_by_the_pad_less_a_cell() -> void:
	var f: IceField = _field()
	_scatter(f, 120, 5, 1500.0)
	f.rebuild_zone()
	var z: IceZone = f.zone
	assert_gt(z.cell_count(), 100)
	var reach: float = _cfg.zone_pad_m - _cfg.grid_m
	var bad: int = 0
	for p: IcePiece in f.pieces:
		for k: int in 24:
			for r: float in [0.0, reach * 0.5, reach]:
				if not z.contains(p.pos + Vector2.from_angle(TAU * k / 24.0) * r):
					bad += 1
	assert_eq(bad, 0, "points within pad - grid of a piece that are not in the zone")


func test_gaps_narrower_than_zone_close_are_closed_and_wider_ones_are_not() -> void:
	# Each piece's pad reaches 150 m; the gap between the two pads is the distance less 300 m.
	var f: IceField = _field()
	_add(f, Vector2(0.0, 0.0))
	_add(f, Vector2(500.0, 0.0))  # a 200 m gap: closed
	f.rebuild_zone()
	assert_eq(_components(f.zone), 1, "a 200 m gap between pads is closed")
	assert_true(f.zone.contains(Vector2(250.0, 0.0)), "the closed gap is in the zone")
	var g: IceField = _field()
	_add(g, Vector2(0.0, 0.0))
	_add(g, Vector2(650.0, 0.0))  # a 350 m gap: stays open
	g.rebuild_zone()
	assert_eq(_components(g.zone), 2, "a 350 m gap between pads stays open")
	assert_false(g.zone.contains(Vector2(325.0, 0.0)))


func test_a_lone_growler_3_km_from_the_rest_makes_its_own_small_charted_zone() -> void:
	var f: IceField = _field()
	_scatter(f, 20, 3, 300.0)
	var lone: IcePiece = _add(f, Vector2(3000.0, 0.0))
	f.rebuild_zone()
	assert_eq(_components(f.zone), 2)
	assert_true(f.zone.contains(lone.pos), "the lone growler is charted")
	assert_true(f.zone.contains(lone.pos + Vector2(100.0, 0.0)))
	assert_false(f.zone.contains(Vector2(1500.0, 0.0)), "and nothing in between")
	# Its zone is about the pad disk (pi r^2 = 0.07 km2), well under the main field's.
	var only := _field()
	_add(only, Vector2(3000.0, 0.0))
	only.rebuild_zone()
	assert_gt(only.zone.area_km2(), 0.04)
	assert_lt(only.zone.area_km2(), 0.12)


func test_first_on_line_matches_a_brute_force_sampling_on_random_lines() -> void:
	var f: IceField = _field()
	_scatter(f, 60, 21, 1200.0)
	f.rebuild_zone()
	var z: IceZone = f.zone
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var hits: int = 0
	for i: int in 50:
		var p := Vector2(rng.randf_range(-2500.0, 2500.0), rng.randf_range(-2500.0, 2500.0))
		var dir := Vector2.from_angle(rng.randf() * TAU)
		var half: float = 0.0 if i % 2 == 0 else 50.0
		var length: float = rng.randf_range(200.0, 1500.0)
		var want: float = INF
		var n := Vector2(-dir.y, dir.x)
		for k: int in floori(length / 25.0) + 1:
			var q: Vector2 = p + dir * (k * 25.0)
			if (
				z.contains(q)
				or (half > 0.0 and (z.contains(q + n * half) or z.contains(q - n * half)))
			):
				want = k * 25.0
				break
		var got: float = z.first_on_line(p, dir, length, half)
		assert_eq(got, want, "line %d" % i)
		if not is_inf(want):
			hits += 1
	assert_gt(hits, 10, "enough of the lines meet the zone to mean something")
	assert_lt(hits, 50)
	assert_eq(
		z.first_on_line(Vector2(0.0, 0.0), Vector2.RIGHT, 0.0),
		0.0 if z.contains(Vector2.ZERO) else INF
	)


func test_a_point_inside_gives_zero_and_a_clear_line_gives_inf() -> void:
	var f: IceField = _field()
	_add(f, Vector2(0.0, 0.0))
	f.rebuild_zone()
	assert_eq(f.zone.first_on_line(Vector2(10.0, 0.0), Vector2.UP, 500.0), 0.0)
	assert_eq(f.zone.first_on_line(Vector2(1000.0, 0.0), Vector2.RIGHT, 500.0), INF)
	# 300 m south of the growler, heading north: the zone starts 150 m out, so the 25 m samples
	# find it at 150 m.
	assert_almost_eq(f.zone.first_on_line(Vector2(0.0, 300.0), Vector2.UP, 500.0), 150.0, 25.0)


func test_thick_cells_need_thick_count_pieces_within_200_m() -> void:
	var f: IceField = _field()
	for i: int in _cfg.thick_count:
		_add(f, Vector2(float(i) * 20.0, 0.0))
	var single: IcePiece = _add(f, Vector2(3000.0, 0.0))
	f.rebuild_zone()
	var z: IceZone = f.zone
	assert_true(z.thick(Vector2(50.0, 0.0)), "six pieces within 200 m")
	assert_true(z.contains(Vector2(50.0, 0.0)))
	assert_false(z.thick(single.pos), "a single piece is scattered ice")
	assert_true(z.contains(single.pos))
	assert_false(z.thick(Vector2(50.0, 400.0)), "not thick outside the zone")
	var c: Vector2 = z.thick_centre()
	assert_lt(c.distance_to(Vector2(50.0, 0.0)), 80.0, "the label goes at the thick cluster")
	var few := _field()
	for i: int in _cfg.thick_count - 1:
		_add(few, Vector2(float(i) * 20.0, 0.0))
	few.rebuild_zone()
	assert_false(few.zone.thick(Vector2(50.0, 0.0)), "five are not enough")
	assert_eq(few.zone.thick_centre(), Vector2.INF)


func test_the_label_goes_at_the_largest_thick_cluster() -> void:
	var f: IceField = _field()
	for i: int in 6:
		_add(f, Vector2(i * 15.0, 0.0))
	for i: int in 20:  # a wider spread: more cells have six pieces within 200 m
		_add(f, Vector2(2000.0 + (i % 5) * 80.0, 2000.0 + floorf(i / 5.0) * 80.0))
	f.rebuild_zone()
	assert_lt(f.zone.thick_centre().distance_to(Vector2(2160.0, 2120.0)), 120.0)


func test_area_matches_the_cell_count() -> void:
	var f: IceField = _field()
	_scatter(f, 30, 8, 500.0)
	f.rebuild_zone()
	var z: IceZone = f.zone
	assert_almost_eq(z.area_km2(), z.cell_count() * 2500.0 / 1.0e6, 1e-9)
	assert_eq(z.cells().size(), z.cell_count())
	assert_gt(z.area_km2(), 0.2)


func test_beyond_asks_for_a_cell_seaward_of_the_mouth() -> void:
	var f: IceField = _field()
	# The stub inlet's mouth is its position (0, -6000) (local z = half_len) and it runs along
	# its rotation_deg 0 axis toward the south or north; ask the field where "seaward" is.
	var seaward_pt := Vector2(0.0, 1.0e5)
	var inland_pt := Vector2(0.0, -6000.0)
	var a_out: float = f.zone.along_fn.call(seaward_pt)
	var a_in: float = f.zone.along_fn.call(inland_pt)
	var out_pt: Vector2 = seaward_pt if a_out < a_in else inland_pt
	var in_pt: Vector2 = inland_pt if a_out < a_in else seaward_pt
	_add(f, in_pt)
	f.rebuild_zone()
	var mouth_t: float = 0.0
	assert_eq(f.zone.beyond(mouth_t), float(f.zone.along_fn.call(in_pt)) < mouth_t)
	var g: IceField = _field()
	_add(g, out_pt)
	g.rebuild_zone()
	assert_true(g.zone.beyond(mouth_t), "a cell seaward of the mouth")
	assert_false(g.zone.beyond(-1.0e7), "but none seaward of a point far out to sea")
	assert_false(IceZone.new().beyond(0.0), "an empty zone has nothing beyond")


func test_version_bumps_only_when_the_grid_changes() -> void:
	var f: IceField = _field()
	_scatter(f, 30, 8, 500.0)
	f.rebuild_zone()
	var v: int = f.zone.version
	assert_gt(v, 0)
	f.rebuild_zone()
	f.rebuild_zone()
	assert_eq(f.zone.version, v, "the same pieces give the same grid and the same version")
	var p: IcePiece = _add(f, Vector2(4000.0, 4000.0))
	f.rebuild_zone()
	assert_eq(f.zone.version, v + 1, "a new piece changes the grid")
	p.pos += Vector2(1.0, 1.0)  # a metre: the same cells
	f.rebuild_zone()
	assert_eq(f.zone.version, v + 1, "a metre of drift changes nothing")


func test_a_still_field_steps_without_bumping_the_version() -> void:
	var f: IceField = _field()
	_scatter(f, 30, 8, 500.0)
	f.rebuild_zone()
	var v: int = f.zone.version
	for i: int in 600:  # 10 s: five timed rebuilds
		Clock.advance(DT)
		f.step(DT)
	assert_eq(f.zone.version, v)
	assert_gt(f.zone_chunks(), 20, "the timed rebuilds ran")


func test_with_contact_off_the_zone_stays_empty_and_never_bumps() -> void:
	var f: IceField = _field(0.0001, false)
	_scatter(f, 30, 8, 500.0)
	for i: int in 400:
		Clock.advance(DT)
		f.step(DT)
	var z: IceZone = f.zone
	assert_eq(z.version, 0)
	assert_true(z.is_empty())
	assert_false(z.contains(f.pieces[0].pos))
	assert_false(z.thick(f.pieces[0].pos))
	assert_eq(z.first_on_line(f.pieces[0].pos, Vector2.UP, 500.0, 50.0), INF)
	assert_eq(z.area_km2(), 0.0)
	assert_false(z.beyond(0.0))
	f.rebuild_zone()
	assert_true(f.zone.is_empty(), "also when asked to rebuild")
	assert_eq(f.zone_chunks(), 0, "and no work was done")


func test_switching_contact_off_empties_the_zone_once() -> void:
	var f: IceField = _field()
	_scatter(f, 30, 8, 500.0)
	f.rebuild_zone()
	var v: int = f.zone.version
	f.contact_on = false
	Clock.advance(DT)
	f.step(DT)
	assert_true(f.zone.is_empty())
	assert_eq(f.zone.version, v + 1)
	Clock.advance(DT)
	f.step(DT)
	assert_eq(f.zone.version, v + 1)


func test_the_timed_rebuild_follows_the_pieces_within_zone_every_s() -> void:
	var f: IceField = _field()
	var p: IcePiece = _add(f, Vector2(0.0, 0.0))
	f.rebuild_zone()
	assert_true(f.zone.contains(Vector2.ZERO))
	p.pos = Vector2(2000.0, 0.0)  # the piece "jumps" (a test edit)
	var steps: int = 0
	while not f.zone.contains(Vector2(2000.0, 0.0)) and steps < 600:
		Clock.advance(DT)
		f.step(DT)
		steps += 1
	assert_lte(steps * DT, _cfg.zone_every_s * 1.5 + 0.5, "the moved piece is charted in time")
	assert_gt(steps, 2, "not at once: the work is spread over the steps")
	assert_false(f.zone.contains(Vector2.ZERO), "and the old place is clear")


func test_no_inner_step_runs_more_than_one_chunk() -> void:
	var f: IceField = _field()
	_scatter(f, 300, 2, 2500.0)
	f.rebuild_zone()
	var worst: int = 0
	var total: int = 0
	var before: int = f.zone_chunks()
	for i: int in 480:  # 8 s
		Clock.advance(DT)
		f.step(DT)
		var now: int = f.zone_chunks()
		worst = maxi(worst, now - before)
		total += now - before
		before = now
	assert_lte(worst, 1, "the rebuild of 300 pieces is spread, never bunched in a step")
	assert_gt(total, 100, "and it did run (four rebuilds of about 93 chunks)")


func test_any_grouping_of_the_same_inner_steps_gives_the_same_zone() -> void:
	var a: IceField = _field()
	var b: IceField = _field()
	_scatter(a, 80, 6, 1500.0)
	_scatter(b, 80, 6, 1500.0)
	for p: IcePiece in a.pieces:
		p.grounded = false
		p.vel = Vector2(1.5, 0.5)  # they all move, so the zone changes
	for p: IcePiece in b.pieces:
		p.grounded = false
		p.vel = Vector2(1.5, 0.5)
	a.set_focus(Vector2(0.0, 0.0))
	b.set_focus(Vector2(0.0, 0.0))
	var clock0: float = Clock.game_time
	for i: int in 960:
		Clock.advance(DT)
		a.step(DT)
	Clock.game_time = clock0
	var burst: Array[int] = [1, 3, 4, 16]
	var done: int = 0
	var k: int = 0
	while done < 960:
		var n: int = mini(burst[k % burst.size()], 960 - done)
		for i: int in n:
			Clock.advance(DT)
			b.step(DT)
		done += n
		k += 1
	assert_eq(a.zone.to_dict(), b.zone.to_dict(), "the same zone")
	assert_gt(a.zone.version, 2, "and it changed along the way")
	assert_eq(a.to_dict(), b.to_dict())


func test_a_warm_start_and_spawn_field_leave_the_zone_built() -> void:
	var f: IceField = _field(1.0)
	f.spawn_field()
	assert_gt(f.pieces.size(), 10)
	assert_false(f.zone.is_empty(), "built without a single step")
	for p: IcePiece in f.pieces:
		assert_true(f.zone.contains(f.piece_pos(p)), "every piece is in the zone")
	var g: IceField = _field(1.0, false)
	g.advance(_cfg.warm_start_s)
	assert_true(g.zone.is_empty(), "brash only: no zone")


func test_a_time_jump_rebuilds_the_zone() -> void:
	var f: IceField = _field(1.0)
	f.spawn_field()
	Clock.advance(DT)
	f.step(DT)
	var v: int = f.zone.version
	Clock.game_time += 8.0 * 3600.0  # skip time: advances 2400 sim s
	Clock.advance(DT)
	f.step(DT)
	assert_ne(f.zone.version, v, "the field moved a long way: a new zone")
	for p: IcePiece in f.pieces:
		assert_true(f.zone.contains(f.piece_pos(p)))


func test_clear_empties_the_zone() -> void:
	var f: IceField = _field(1.0)
	f.spawn_field()
	assert_false(f.zone.is_empty())
	var n: int = 0
	while not f.zone_building() and n < 1500:
		Clock.advance(DT)
		f.step(DT)
		n += 1
	assert_true(f.zone_building(), "a timed rebuild is under way")
	var v: int = f.zone.version
	f.clear()
	assert_true(f.zone.is_empty())
	assert_eq(f.zone.version, v + 1)
	assert_false(f.zone_building(), "the clear stops the rebuild under way")
	var chunks: int = f.zone_chunks()
	f.clear()
	assert_eq(f.zone.version, v + 1, "clearing a clear zone changes nothing")
	assert_eq(f.zone_chunks(), chunks, "and runs no zone work")


func test_the_zone_round_trips_through_a_save_exactly() -> void:
	var f: IceField = _field(1.0)
	f.spawn_field()
	var d: Dictionary = JSON.parse_string(JSON.stringify(f.to_dict()))
	var g: IceField = _field(1.0)
	g.from_dict(d)
	assert_eq(g.zone.to_dict(), f.zone.to_dict())
	assert_eq(g.zone.bits, f.zone.bits)
	assert_eq(g.zone.thick_bits, f.zone.thick_bits)
	assert_eq(g.zone.version, f.zone.version)


## Runs a field until its zone rebuild is in `stage` (with at least `done` pieces done), saves it
## through JSON text, loads a second field, adds the same new piece to both and runs both on:
## they must end equal, and the zone must have changed (so the loaded rebuild mattered).
func _load_in(stage: IceZoneBuilder.Stage, done: int) -> void:
	var at: String = "%s, %d done" % [IceZoneBuilder.Stage.keys()[stage], done]
	var f: IceField = _field(1.0)
	f.spawn_field()
	f.set_focus(Vector2(100.0, 100.0))
	var n: int = 0
	while not (f.zone_building() and f._zb.stage == stage and f._zb.done >= done):
		Clock.advance(DT)
		f.step(DT)
		n += 1
		if n >= 1500:
			fail_test("%s: never in that stage" % at)
			return
	var d: Dictionary = JSON.parse_string(JSON.stringify(f.to_dict()))
	var g: IceField = _field(1.0)
	g.set_focus(Vector2(100.0, 100.0))
	g.from_dict(d)
	assert_true(g.zone_building(), "%s: the loaded field is mid-rebuild" % at)
	assert_eq(g._zb.stage, stage, "%s: stage" % at)
	assert_eq(g._zb.done, f._zb.done, "%s: done" % at)
	assert_eq(g.to_dict(), f.to_dict(), "%s: loaded as saved" % at)
	var v: int = f.zone.version
	# The same new piece in both, so the zone changes once the rebuild is done.
	_add(f, Vector2(4000.0, 4000.0))
	_add(g, Vector2(4000.0, 4000.0))
	var clock0: float = Clock.game_time
	for i: int in 700:
		Clock.advance(DT)
		f.step(DT)
	var clock1: float = Clock.game_time
	Clock.game_time = clock0
	for i: int in 700:
		Clock.advance(DT)
		g.step(DT)
	assert_eq(Clock.game_time, clock1, "%s: clock" % at)
	assert_eq(g.zone.to_dict(), f.zone.to_dict(), "%s: the same zone" % at)
	assert_gt(f.zone.version, v, "%s: which has changed since the save" % at)
	assert_true(f.zone.contains(Vector2(4000.0, 4000.0)), "%s: the new piece is in it" % at)
	assert_eq(g.to_dict(), f.to_dict(), "%s: and the same field" % at)


## A load in each stage of the rebuild: the snapshot, the marking, while closing the grid, before
## publishing. The closing is done in bands (IceZoneBuilder.MORPH_PARTS, the row pass then the
## column pass): a load in the middle of either pass replays the finished bands.
func test_a_load_in_any_stage_of_the_zone_rebuild_continues_identically() -> void:
	_load_in(IceZoneBuilder.Stage.SNAP, 1)
	_load_in(IceZoneBuilder.Stage.MARK, 40)
	_load_in(IceZoneBuilder.Stage.DILATE, 0)
	_load_in(IceZoneBuilder.Stage.ERODE, 0)
	for part: int in [1, 4, 5, 7]:
		_load_in(IceZoneBuilder.Stage.DILATE, part)
		_load_in(IceZoneBuilder.Stage.ERODE, part)
	_load_in(IceZoneBuilder.Stage.PUBLISH, 0)


func test_an_empty_zone_and_an_idle_rebuild_save_and_load() -> void:
	var f: IceField = _field(0.0001)
	var d: Dictionary = JSON.parse_string(JSON.stringify(f.to_dict()))
	var g: IceField = _field(0.0001)
	g.from_dict(d)
	assert_true(g.zone.is_empty())
	assert_eq(g.to_dict(), f.to_dict())


func test_a_save_without_a_zone_builds_one() -> void:
	var f: IceField = _field(1.0)
	f.spawn_field()
	var d: Dictionary = f.to_dict()
	d.erase("zone")
	d.erase("zb")
	var g: IceField = _field(1.0)
	g.from_dict(d)
	assert_false(g.zone.is_empty())
	assert_true(g.zone.contains(g.piece_pos(g.pieces[0])))


## Runs until the timed rebuild is in the snapshot stage with `at_least` pieces done.
func _to_mid_snapshot(f: IceField, at_least: int) -> void:
	var n: int = 0
	while not (
		f.zone_building() and f._zb.stage == IceZoneBuilder.Stage.SNAP and f._zb.done >= at_least
	):
		Clock.advance(DT)
		f.step(DT)
		n += 1
		if n > 1500:
			fail_test("never in the snapshot stage")
			return


## A piece that melts away while the snapshot is under way shifts the live list; no piece that
## is still there may be left out of the zone it publishes.
func test_a_piece_removed_during_the_snapshot_hides_no_other_piece() -> void:
	var f: IceField = _field()
	_scatter(f, 100, 31, 2500.0)
	f.rebuild_zone()
	_to_mid_snapshot(f, 20)
	assert_lt(f._zb.done, f._zb.n)
	for k: int in 3:  # three low-index pieces melt away, as IceField._remove does it
		var gone: IcePiece = f.pieces[k * 2]
		gone.dead = true
		f.pieces.erase(gone)
	var guard: int = 0
	var v: int = f.zone.version
	while f.zone.version == v and guard < 600:
		Clock.advance(DT)
		f.step(DT)
		guard += 1
	assert_ne(f.zone.version, v, "the rebuild published")
	for p: IcePiece in f.pieces:
		assert_true(f.zone.contains(f.piece_pos(p)), "a piece at %s is in the zone" % p.pos)


func test_a_load_in_the_snapshot_stage_after_a_removal_continues_identically() -> void:
	var f: IceField = _field(1.0)
	f.spawn_field()
	f.set_focus(Vector2(100.0, 100.0))
	_to_mid_snapshot(f, 5)
	var gone: IcePiece = f.pieces[0]
	gone.dead = true
	f.pieces.erase(gone)
	var d: Dictionary = JSON.parse_string(JSON.stringify(f.to_dict()))
	var g: IceField = _field(1.0)
	g.set_focus(Vector2(100.0, 100.0))
	g.from_dict(d)
	assert_eq(g.to_dict(), f.to_dict(), "loaded as saved")
	var clock0: float = Clock.game_time
	for i: int in 400:
		Clock.advance(DT)
		f.step(DT)
	Clock.game_time = clock0
	for i: int in 400:
		Clock.advance(DT)
		g.step(DT)
	assert_eq(g.to_dict(), f.to_dict())


## Pieces drifting at 1.5 m/s while the zone is rebuilt by timed chunks for 15 s: at every inner
## step, against where each piece is now (piece_pos), the points zone_pad_m - grid_m - 10 m
## around it are in the zone. A fresh rebuild guarantees pad - grid (the 100 m test above); the
## 10 m is the age allowance: the snapshot is up to ~3.15 s of chunks old (a rebuild is 107 chunks at
## 34 a second, so rebuilds follow each other) and the zone is used for up to ~3.15 s more before the
## next one replaces it, up to 6.3 s: 9.5 m at 1.5 m/s. The 10 m holds up to about 1.58 m/s; the
## narrows' 2 m/s needs 13 m. The same at 2 m/s (the fastest the ice moves in the narrows): 6.3 s
## is 12.6 m, so 13 m.
func test_the_safety_distance_holds_for_moving_pieces_at_1_5_and_2_m_s() -> void:
	_drift_through_rebuilds(1.5, 0.5, 10.0)
	_drift_through_rebuilds(1.94, 0.5, 13.0)


func _drift_through_rebuilds(vx: float, vy: float, allowance_m: float) -> void:
	var f: IceField = _field()
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(vx, vy)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for i: int in 100:
		var at := Vector2(rng.randf_range(-1500.0, 1500.0), rng.randf_range(-1500.0, 1500.0))
		var p: IcePiece = _add(f, at, IcePiece.Kind.BERGY if i % 4 == 0 else IcePiece.Kind.GROWLER)
		p.grounded = false
		p.vel = Vector2(vx, vy)
	f.set_focus(Vector2(5000.0, 5000.0))
	f.rebuild_zone()
	var start: Vector2 = f.piece_pos(f.pieces[0])
	var reach: float = _cfg.zone_pad_m - _cfg.grid_m - allowance_m
	var dirs: Array[Vector2] = []
	for k: int in 8:
		dirs.append(Vector2.from_angle(TAU * k / 8.0) * reach)
	var bad: int = 0
	var versions: int = 0
	var last: int = f.zone.version
	for i: int in 900:  # 15 s
		Clock.advance(DT)
		f.step(DT)
		if f.zone.version != last:
			last = f.zone.version
			versions += 1
		for p: IcePiece in f.pieces:
			var at: Vector2 = f.piece_pos(p)
			if not f.zone.contains(at):
				bad += 1
			for d: Vector2 in dirs:
				if not f.zone.contains(at + d):
					bad += 1
	assert_eq(
		bad,
		0,
		(
			"%.2f m/s: points within pad - grid - %.0f m of a piece that are not in the zone"
			% [vx, allowance_m]
		)
	)
	assert_gt(versions, 3, "%.2f m/s: the zone was rebuilt (and changed) several times" % vx)
	assert_gt(
		f.piece_pos(f.pieces[0]).distance_to(start), 20.0, "%.2f m/s: the pieces really moved" % vx
	)
