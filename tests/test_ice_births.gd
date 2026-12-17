extends GutTest
## Issue #18: a calving's pieces are born over several inner steps (IceBirths): the same pieces as
## one made at once, one signal, their true stamp, the saved pending births, a clear, a jump, the caps.

const DT: float = 1.0 / 60.0

var _cfg: IceConfig
var _fields: Array[IceField] = []
var _calved: Array[Array] = []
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
	_calved.clear()
	_clock_was = Clock.game_time
	_rate_was = Clock.day_rate
	_paused_was = Clock.paused
	Clock.day_rate = 12.0
	Clock.paused = false


func after_each() -> void:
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


func _field(calving: float, cfg: IceConfig) -> IceField:
	var d := IslandData.new()
	d.id = &"stub_fjord"
	d.type = IslandData.Type.FJORD
	d.radius_m = 1500.0
	d.calving = calving
	d.seed = 11
	var r := RegionData.new()
	r.islands = [d] as Array[IslandData]
	var f := IceField.new()
	f.setup(r, cfg)
	f.contact_on = true
	f.calved.connect(func(_id: StringName, b: int, g: int) -> void: _calved.append([b, g]))
	_fields.append(f)
	return f


func _inner(f: IceField, n: int) -> void:
	for i: int in n:
		Clock.advance(DT)
		f.step(DT)


func _json(d: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(d, "\t", false, true)) as Dictionary


# --- a calving's pieces are born over several inner steps ---


## A field with an empty inlet whose source calves on its next step.
func _calving_field() -> IceField:
	var f: IceField = _field(1.0, _cfg)
	f.set_focus(Vector2(8000.0, 8000.0))
	f.calve_next_step()
	return f


func _all_of(f: IceField) -> Array[IcePiece]:
	var out: Array[IcePiece] = []
	out.append_array(f.pieces)
	out.append_array(f.brash)
	return out


func test_a_timed_calving_is_born_over_steps_with_one_signal_and_its_own_stamp() -> void:
	var f: IceField = _calving_field()
	f.step(DT)
	var first: int = f.pieces.size() + f.brash.size()
	assert_eq(_calved.size(), 1, "the signal comes once, at the start")
	assert_gt(first, 0)
	assert_eq(first, 1, "one birth the first step, then one every eighth step")
	var calving_time: float = f.calve_log()[f.calve_log().size() - 1]
	_inner(f, 40)
	var total: int = f.pieces.size() + f.brash.size()
	assert_between(total, 5, 8, "the rest follow, one every eighth step")
	assert_lt(f.brash.size(), _cfg.calving_brash.x, "and the brash is not all there yet")
	_inner(f, 900)
	total = f.pieces.size() + f.brash.size()
	assert_eq(_calved.size(), 1, "and no second signal")
	var b: int = _cfg.calving_bergy.y + _cfg.calving_growlers.y
	assert_lte(f.pieces.size(), b)
	assert_gte(f.pieces.size(), _cfg.calving_bergy.x + _cfg.calving_growlers.x)
	assert_between(f.brash.size(), _cfg.calving_brash.x, _cfg.calving_brash.y)
	for p: IcePiece in _all_of(f):
		assert_almost_eq(
			p.age_s,
			(p.stamp - calving_time) * p.melt_rate,
			1e-6,
			"aged from the calving, not the birth"
		)


func test_the_same_seed_gives_the_same_pieces_born_over_steps_or_at_once() -> void:
	var a: IceField = _field(1.0, _cfg)
	a.set_focus(Vector2(8000.0, 8000.0))
	a.calve_now()
	var b: IceField = _calving_field()
	_inner(b, 900)
	var sig_a: Array[float] = []
	for p: IcePiece in _all_of(a):
		sig_a.append(p.diam0_m + p.life_s)
	var sig_b: Array[float] = []
	for p: IcePiece in _all_of(b):
		sig_b.append(p.diam0_m + p.life_s)
	sig_a.sort()
	sig_b.sort()
	assert_eq(sig_a, sig_b, "the same sizes and lives")


func test_a_save_in_the_middle_of_the_births_continues_identically() -> void:
	var f: IceField = _calving_field()
	_inner(f, 3)
	assert_gt(f.pieces.size() + f.brash.size(), 0)
	var d: Dictionary = _json(f.to_dict())
	var g: IceField = _field(1.0, _cfg)
	g.set_focus(Vector2(8000.0, 8000.0))
	g.from_dict(d)
	var cl: Dictionary = Clock.to_dict()
	_inner(f, 700)
	Clock.from_dict(cl)
	_inner(g, 700)
	assert_eq(_json(g.to_dict()), _json(f.to_dict()), "the same field, births and all")
	assert_gt(f.brash.size(), 20, "births went on after the load")
	assert_eq(f.next_calving_s(), g.next_calving_s())


func test_calve_now_and_a_new_calving_while_births_are_pending() -> void:
	var f: IceField = _calving_field()
	f.step(DT)
	var before: int = f.pieces.size() + f.brash.size()
	f.calve_now()  # finishes the pending births, then makes its own at once
	assert_gt(f.pieces.size() + f.brash.size(), before + _cfg.calving_brash.x)
	assert_lte(f.brash.size(), _cfg.max_brash)
	assert_lte(f.pieces.size(), _cfg.max_pieces)
	assert_gt(f.next_calving_s(), 0.0, "the timer got its gap when the births ended")


func test_clear_and_a_time_jump_while_births_are_pending() -> void:
	var f: IceField = _calving_field()
	f.step(DT)
	f.clear()
	_inner(f, 30)
	assert_eq(f.pieces.size() + f.brash.size(), 0, "a clear drops the births still to come")
	assert_gt(f.next_calving_s(), 0.0, "and the next calving is timed")
	var g: IceField = _calving_field()
	g.step(DT)
	g.advance(600.0)  # a time jump: the rest are born at once, then the field is run on
	assert_gt(g.brash.size(), 0)
	assert_gt(g.next_calving_s(), 0.0)
	assert_lte(g.pieces.size(), _cfg.max_pieces)


func test_births_respect_the_caps_at_the_maximum() -> void:
	var cfg: IceConfig = _cfg.duplicate() as IceConfig
	cfg.max_pieces = 10
	cfg.max_brash = 30
	var f: IceField = _field(1.0, cfg)
	f.set_focus(Vector2(8000.0, 8000.0))
	for k: int in 6:
		f.calve_next_step()
		for i: int in 900:
			Clock.advance(DT)
			f.step(DT)
			assert_lte(f.pieces.size(), cfg.max_pieces)
			assert_lte(f.brash.size(), cfg.max_brash)


## A field at its cap of 40 contact pieces (all different sizes), whose source calves next step.
func _full_field(cfg: IceConfig) -> IceField:
	var f: IceField = _field(1.0, cfg)
	f.set_focus(Vector2(8000.0, 8000.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 40:
		var kind: IcePiece.Kind = IcePiece.Kind.GROWLER if i % 2 == 0 else IcePiece.Kind.BERGY
		var p: IcePiece = IcePiece.make(kind, cfg, rng, Vector2(float(i) * 30.0, -50.0))
		p.diam0_m = 5.0 + float((i * 7) % 40) * 0.37  # all different
		p.set_scale(1.0)
		p.life_s = 1e7
		f.pieces.append(p)
	f.step(0.0)
	f.calve_next_step()
	return f


func _cap40() -> IceConfig:
	var cfg: IceConfig = _cfg.duplicate() as IceConfig
	cfg.max_pieces = 40
	return cfg


## A save at any moment of making the room (the scan, the first cut, the cuts, the births) changes
## nothing: the saved field, the one loaded from the save (through JSON text) and one never saved
## all end the same, piece for piece, with the same next calving and generator.
func test_a_save_while_the_room_is_made_changes_nothing_and_loads_exactly() -> void:
	var clock0: Dictionary = Clock.to_dict()
	for at: int in [3, 5, 7, 20, 60]:
		Clock.from_dict(clock0)
		var never: IceField = _full_field(_cap40())
		_inner(never, at + 400)
		Clock.from_dict(clock0)
		var saved: IceField = _full_field(_cap40())
		_inner(saved, at)
		var d: Dictionary = _json(saved.to_dict())
		var clock_at: Dictionary = Clock.to_dict()
		_inner(saved, 400)
		Clock.from_dict(clock_at)
		var loaded: IceField = _full_field(_cap40())
		loaded.from_dict(d)
		_inner(loaded, 400)
		var want: Dictionary = _json(never.to_dict())
		assert_eq(_json(saved.to_dict()), want, "saved at step %d, and went on" % at)
		assert_eq(_json(loaded.to_dict()), want, "saved at step %d, loaded and went on" % at)
		assert_eq(loaded.next_calving_s(), never.next_calving_s())
		assert_eq(loaded.rng_state(0), never.rng_state(0))
		assert_lt(never.pieces.size(), 41)


## A clear, a time jump or a second calving while the room is being made leave the caps and the
## timers right.
func test_a_clear_a_jump_and_a_second_calving_while_the_room_is_made() -> void:
	var f: IceField = _full_field(_cap40())
	_inner(f, 10)
	assert_true(f._room.active, "the room is still being made")
	f.clear()
	_inner(f, 200)
	assert_eq(f.pieces.size(), 0, "a clear drops the room and the births")
	assert_gt(f.next_calving_s(), 0.0)
	var g: IceField = _full_field(_cap40())
	_inner(g, 10)
	g.advance(600.0)
	assert_lte(g.pieces.size(), 40)
	assert_gt(g.next_calving_s(), 0.0)
	_inner(g, 100)
	assert_lte(g.pieces.size(), 40)
	var h: IceField = _full_field(_cap40())
	_inner(h, 10)
	h.calve_now()
	assert_lte(h.pieces.size(), 40)
	assert_lte(h.brash.size(), _cfg.max_brash)
	_inner(h, 600)
	assert_lte(h.pieces.size(), 40)


## The room a calving needs at the cap is made over many steps (IceRoom), never more than a piece a
## step, and it takes the pieces a single trim would: the smallest growlers, else the smallest bergy
## bits.
func test_room_for_a_calving_at_the_cap_is_made_over_many_steps() -> void:
	var cfg: IceConfig = _cfg.duplicate() as IceConfig
	cfg.max_pieces = 40
	var f: IceField = _field(1.0, cfg)
	f.set_focus(Vector2(8000.0, 8000.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 40:
		var kind: IcePiece.Kind = IcePiece.Kind.GROWLER if i % 2 == 0 else IcePiece.Kind.BERGY
		var p: IcePiece = IcePiece.make(kind, cfg, rng, Vector2(float(i) * 30.0, -50.0))
		p.diam0_m = 5.0 + float((i * 7) % 40) * 0.37  # all different
		p.set_scale(1.0)
		p.life_s = 1e7
		f.pieces.append(p)
	f.step(0.0)
	var orig: Array[IcePiece] = f.pieces.duplicate()
	f.calve_next_step()
	var most_gone_at_once: int = 0
	for i: int in 700:
		var before: int = f.pieces.size()
		Clock.advance(DT)
		f.step(DT)
		most_gone_at_once = maxi(most_gone_at_once, before - f.pieces.size())
		assert_lte(f.pieces.size(), cfg.max_pieces)
		if i == 0:
			assert_eq(f.pieces.size(), 40, "nothing is cut in the first step")
	assert_lte(most_gone_at_once, 1, "the room is made a piece at a time")
	var gone: Array[IcePiece] = []
	var kept: Array[IcePiece] = []
	for p: IcePiece in orig:
		(kept if f.pieces.has(p) else gone).append(p)
	assert_gt(gone.size(), 0, "the calving made room")
	for g: IcePiece in gone:
		for k: IcePiece in kept:
			var kept_is_worse: bool = k.kind > g.kind or (k.kind == g.kind and k.diam_m < g.diam_m)
			assert_false(kept_is_worse, "what is cut is never better than what is kept")


func test_a_calving_of_nothing_still_draws_the_next_gap() -> void:
	var cfg: IceConfig = _cfg.duplicate() as IceConfig
	cfg.calving_bergy = Vector2i(0, 0)
	cfg.calving_growlers = Vector2i(0, 0)
	cfg.calving_brash = Vector2i(0, 0)
	var f: IceField = _field(1.0, cfg)
	f.set_focus(Vector2(8000.0, 8000.0))
	f.calve_next_step()
	_inner(f, 5)  # it must not loop in the step
	assert_eq(f.pieces.size() + f.brash.size(), 0)
	assert_gt(f.next_calving_s(), 0.0, "the next gap was drawn")
	assert_eq(_calved.size(), 1, "and the calving was announced once")


## The contact pieces' positions at the moment each is born, over a calving's 900 inner steps.
func _birth_spots(f: IceField) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var seen: int = 0
	for i: int in 900:
		Clock.advance(DT)
		f.step(DT)
		while seen < f.pieces.size():
			out.append(f.pieces[seen].pos)
			seen += 1
	return out


## A boat lying at the glacier face (a piece born where its hull is): the newborn is moved aside,
## the way the AI shove does it, and nothing else about the calving changes (same draws, same count).
func test_a_newborn_is_not_born_on_the_players_hull() -> void:
	var a: IceField = _calving_field()
	var spots_a: Array[Vector2] = _birth_spots(a)
	var spot := Vector2.INF
	for p: IcePiece in a.pieces:
		if p.kind == IcePiece.Kind.BERGY:
			spot = spots_a[a.pieces.find(p)]
			break
	assert_true(spot.is_finite(), "a bergy bit was born")
	var boat := BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	boat.pos = spot
	var b: IceField = _calving_field()
	b.boat = boat
	var spots_b: Array[Vector2] = _birth_spots(b)
	assert_eq(b.pieces.size(), a.pieces.size(), "the same count")
	assert_eq(b.brash.size(), a.brash.size())
	var hull: float = HullOutline.radius(BoatTypes.of_physics(boat).outline)
	var moved: int = 0
	for i: int in b.pieces.size():
		var p: IcePiece = b.pieces[i]
		assert_eq(p.diam0_m, a.pieces[i].diam0_m, "the same draws")
		assert_gte(spots_b[i].distance_to(boat.pos), hull + p.diam0_m * 0.5 - 0.01, "clear")
		if spots_b[i].distance_to(spots_a[i]) > 0.01:
			moved += 1
	assert_gt(moved, 0, "the piece on the hull was moved")
	for i: int in b.pieces.size():
		if spots_b[i].distance_to(spots_a[i]) <= 0.01:
			assert_eq(b.pieces[i].kind, a.pieces[i].kind)
