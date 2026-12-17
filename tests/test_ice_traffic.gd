extends GutTest
## Issue #18: AI boats in the ice. An AI boat in or just ahead of the zone is held to ai_ice_kn
## (fog's cap still wins when lower, the old cap comes back outside), and the contact pieces
## round its hull are moved out radially and given half its sideways speed (kinematic: no damage,
## no contact physics). Pieces are never shoved onto land, into water under their draft, into the
## player's hull or into a harbour pocket. Stub fields over flat 50 m water, a Traffic with an
## AiBoat on a straight run; the real encounter sloop through the Northern Sound's zone is in
## test_ice_autosail.

const BOAT_CONFIG: String = "res://data/boats/sloop32_physics.tres"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0

var _ice_cfg: IceConfig
var _fields: Array[IceField] = []
var _boat: BoatPhysics
var _t: Traffic
var _amp_saved: float = 0.0
var _mode_saved: StringName = &"cruise"
var _land_at: Callable = Callable()


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_ice_cfg = load("res://data/ice_config.tres") as IceConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 0.0
	Waves.tide_m = 0.0
	Waves.current_fn = Callable()
	Wind.main = Wind.new(3, 0.0, 10.0 * KN, 0.0)
	Seabed.unload()
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(p: Vector2) -> Seabed.Bottom:
		if _land_at.is_valid() and bool(_land_at.call(p)):
			return Seabed.Bottom.LAND
		return Seabed.Bottom.SAND
	ContactWorld.clear()
	_mode_saved = Game.mode
	Game.mode = &"cruise"
	_land_at = Callable()
	_boat = BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)
	_boat.pos = Vector2(0.0, 5000.0)  # far from everything
	_t = Traffic.new()
	add_child_autofree(_t)
	_t.player_fn = _vessel
	_t.cfg = _t.cfg.duplicate() as TrafficConfig
	_t.cfg.encounter_despawn_m = 1.0e9  # the test boats run far from the player


func after_each() -> void:
	for f: IceField in _fields:
		if is_instance_valid(f):
			f.free()
	_fields.clear()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	Seabed.unload()
	ContactWorld.clear()
	Game.mode = _mode_saved
	Waves.current_fn = Callable()


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.sea_scale = 1.0
	Wind.main = null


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


## A field with no sources over flat 50 m water, contact on; docks at `docks`.
func _field(docks: Array[Vector2] = []) -> IceField:
	var r := RegionData.new()
	for p: Vector2 in docks:
		var d := DockData.new()
		d.position = p
		r.docks.append(d)
	var f := IceField.new()
	f.setup(r, _ice_cfg)
	f.contact_on = true
	f.boat = _boat
	_fields.append(f)
	return f


## The zone as the cells of `rect` (metres).
func _set_zone(f: IceField, rect: Rect2) -> void:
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


## A bergy bit or growler at `at`, diameter d (m), freeboard 1 m, not moving.
func _piece(at: Vector2, d: float = 4.0, kind: IcePiece.Kind = IcePiece.Kind.BERGY) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var p: IcePiece = IcePiece.make(kind, _ice_cfg, rng, at)
	p.diam0_m = d
	p.freeboard0_m = 1.0
	p.set_scale(1.0)
	p.vel = Vector2.ZERO
	p.stamp = 0.0
	return p


## Adds p to the field the way a step would find it: in the hash, with the zone round the origin.
func _add_piece(f: IceField, p: IcePiece) -> IcePiece:
	f.pieces.append(p)
	f._rebuild_schedule(false, 0.0)
	if f.zone.is_empty():
		_set_zone(f, Rect2(-1000.0, -1000.0, 2000.0, 2000.0))
	return p


## An AI sloop on a straight run from `at` along `heading` (rad) at `kn`, in _t.
func _ai(at: Vector2, heading: float, kn: float) -> AiBoat:
	var b: AiBoat = _t.spawn_encounter(
		&"crossing_clear",
		{"distance_m": 800.0, "angle_deg": 40.0, "speed_kn": 6.0, "miss_m": 250.0}
	)
	assert_not_null(b, "an encounter boat")
	b.start_run(at, heading, kn, 6000.0)
	return b


# --- the speed cap ---


func test_the_cap_is_ai_ice_kn_in_the_zone() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	var cap: float = _ice_cfg.ai_ice_kn * KN
	assert_almost_eq(f.ai_cap_mps(Vector2(1200.0, 0.0), 0.0), cap, 1e-6, "inside")
	assert_true(is_inf(f.ai_cap_mps(Vector2(0.0, 0.0), 0.0)), "outside, none")
	var b: AiBoat = _ai(Vector2(1200.0, 0.0), 0.0, 6.0)
	_t.tick(DT)
	assert_almost_eq(b.speed_cap, cap, 1e-6, "the boat's cap is the ice cap in the zone")


func test_a_point_100_m_ahead_in_the_zone_counts() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	var east: float = PI * 0.5
	var cap: float = _ice_cfg.ai_ice_kn * KN
	# The zone's west edge is at x = 1000; heading east, 90 m short: the point 100 m ahead is in.
	assert_almost_eq(f.ai_cap_mps(Vector2(910.0, 0.0), east), cap, 1e-6, "90 m short, heading in")
	assert_true(is_inf(f.ai_cap_mps(Vector2(890.0, 0.0), east)), "110 m short: not yet")
	assert_true(is_inf(f.ai_cap_mps(Vector2(910.0, 0.0), -east)), "90 m short, heading away")
	var b: AiBoat = _ai(Vector2(910.0, 0.0), east, 6.0)
	_t.tick(DT)
	assert_almost_eq(b.speed_cap, cap, 1e-6)


func test_fog_cap_wins_when_lower_and_the_old_cap_comes_back() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	var b: AiBoat = _ai(Vector2(1200.0, 0.0), 0.0, 6.0)
	_t.speed_cap_mps = 2.0 * KN
	_t.tick(DT)
	assert_almost_eq(b.speed_cap, 2.0 * KN, 1e-6, "fog 2 kn is lower than the ice 3 kn")
	_t.speed_cap_mps = 5.0 * KN
	_t.tick(DT)
	assert_almost_eq(b.speed_cap, 3.0 * KN, 1e-6, "fog 5 kn: the ice cap wins")
	b.pos = Vector2(0.0, 0.0)  # out of the zone
	for i: int in 4:  # an AI boat looks at the ice every 4th step (Traffic.ICE_LOOK_S)
		_t.tick(DT)
	assert_almost_eq(b.speed_cap, 5.0 * KN, 1e-6, "outside: fog's cap is back within 4 steps")
	_t.speed_cap_mps = INF
	_t.tick(DT)
	assert_true(is_inf(b.speed_cap), "and with no fog, no cap")


func test_an_ai_boat_looks_at_the_ice_every_fourth_step_and_the_phase_is_saved() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	var b: AiBoat = _ai(Vector2(1200.0, 0.0), 0.0, 6.0)
	_t.tick(DT)  # its first step looks
	assert_almost_eq(b.speed_cap, 3.0 * KN, 1e-6, "slowed at once")
	b.pos = Vector2(0.0, 0.0)  # out of the zone
	_t.tick(DT)
	assert_almost_eq(b.speed_cap, 3.0 * KN, 1e-6, "no look yet: the cap stands")
	var d: Dictionary = JSON.parse_string(JSON.stringify(b.to_dict())) as Dictionary
	assert_true(bool(d["ice_slow"]))
	assert_almost_eq(float(d["ice_t"]), DT, 1e-9)
	b.ice_t = 1.0
	b.ice_slow = false
	b.from_dict(d)
	assert_true(b.ice_slow)
	assert_almost_eq(b.ice_t, DT, 1e-9, "the phase comes back")
	for i: int in 3:
		_t.tick(DT)
	assert_true(is_inf(b.speed_cap), "the fourth step after the look sees the open water")


func test_no_field_or_contact_off_leaves_the_cap_alone() -> void:
	var b: AiBoat = _ai(Vector2(1200.0, 0.0), 0.0, 6.0)
	_t.tick(DT)
	assert_true(is_inf(b.speed_cap), "no field")
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	f.contact_on = false
	_t.tick(DT)
	assert_true(is_inf(b.speed_cap), "contact off")
	f.contact_on = true
	_t.tick(DT)
	assert_almost_eq(b.speed_cap, 3.0 * KN, 1e-6)


func test_an_ai_boat_slows_to_the_ice_speed_in_the_zone() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	var east: float = PI * 0.5
	var b: AiBoat = _ai(Vector2(700.0, 0.0), east, 6.0)
	var fastest_in: float = 0.0
	var slowest_in: float = INF
	var samples: int = 0
	for i: int in 60 * 400:
		_t.tick(DT)
		if not is_instance_valid(b) or b.pos.x > 1500.0:
			break
		if f.zone.contains(b.pos) and b.pos.x > 1060.0:
			fastest_in = maxf(fastest_in, b.vel.length() / KN)
			slowest_in = minf(slowest_in, b.vel.length() / KN)
			samples += 1
	gut.p("AI in the zone: %.2f to %.2f kn, %d samples" % [slowest_in, fastest_in, samples])
	assert_gt(samples, 100, "the boat really crossed the zone")
	assert_lt(fastest_in, 3.3, "no faster than ai_ice_kn + 0.3 in the zone")
	assert_gt(slowest_in, 2.7, "and not stopped")


# --- the shove ---


func test_a_piece_in_reach_on_either_side_is_moved_out_radially_with_half_the_sideways_speed(
) -> void:
	var f: IceField = _field()
	var at := Vector2(0.0, 0.0)
	var vel := Vector2(0.0, -3.0)  # heading north, 3 m/s
	var hull_r: float = 5.0
	var p: IcePiece = _add_piece(f, _piece(Vector2(6.0, -2.0), 4.0))  # on the starboard side
	var radial: Vector2 = (p.pos - at).normalized()
	var want: float = hull_r + p.diam_m * 0.5 + _ice_cfg.ai_shove_m
	var n: int = f.shove_aside(at, vel, hull_r)
	assert_eq(n, 1, "starboard: one piece moved")
	assert_almost_eq(
		p.pos.distance_to(at), want, 1e-4, "starboard: out to hull + its radius + ai_shove_m"
	)
	assert_almost_eq((p.pos - at).normalized().dot(radial), 1.0, 1e-5, "starboard: radially")
	assert_almost_eq(
		p.vel.dot(Vector2(1.0, 0.0)), 0.5 * 3.0, 1e-5, "starboard: half the boat's speed, abeam"
	)
	assert_gt(p.vel.x, 0.0, "starboard: to its own side")
	# A piece on the other side is given the other way.
	var g: IceField = _field()
	var q: IcePiece = _add_piece(g, _piece(Vector2(-6.0, -2.0), 4.0))
	g.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	assert_lt(q.vel.x, 0.0, "port: to port")
	assert_almost_eq(absf(q.vel.x), 1.5, 1e-5, "port: half the boat's speed")


func test_a_piece_out_of_reach_is_left_alone() -> void:
	var f: IceField = _field()
	var p: IcePiece = _add_piece(f, _piece(Vector2(20.0, 0.0), 4.0))
	var at: Vector2 = p.pos
	assert_eq(f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0), 0)
	assert_eq(p.pos, at)
	assert_eq(p.vel, Vector2.ZERO)


func test_the_velocity_is_set_not_stacked() -> void:
	var f: IceField = _field()
	var p: IcePiece = _add_piece(f, _piece(Vector2(6.0, 0.0), 4.0))
	for i: int in 50:
		f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	assert_almost_eq(p.vel.x, 1.5, 1e-5, "50 steps in reach: still half the speed")


func test_no_damage_and_no_contact_physics() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(-500.0, -500.0, 1000.0, 1000.0))
	_add_piece(f, _piece(Vector2(8.0, -30.0), 4.0))
	var b: AiBoat = _ai(Vector2(0.0, 0.0), 0.0, 3.0)
	for i: int in 60 * 20:
		_t.tick(DT)
	assert_gt(f.shove_queries(), 100, "the boat really sailed through the ice")
	assert_eq(b.contacts, 0, "no contact episode with the AI boat")
	assert_false(
		ContactWorld.moving.any(func(o: Variant) -> bool: return o is IcePiece), "no ice in moving"
	)
	assert_gt(b.pos.distance_to(Vector2.ZERO), 30.0, "it sailed on, not held")


func test_a_piece_is_not_shoved_onto_land() -> void:
	var f: IceField = _field()
	var p: IcePiece = _add_piece(f, _piece(Vector2(6.0, 0.0), 4.0))
	# land on the east side: the radial target and the sectors round it are not all land
	_land_at = func(q: Vector2) -> bool: return q.x > 8.0 and absf(q.y) < 6.0
	f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	assert_false(Seabed.is_land(p.pos), "not on land")
	assert_gt(p.pos.length(), 5.0 + 2.0, "still clear of the hull")
	# land all round: the piece stays where it was, no matter what
	_land_at = func(q: Vector2) -> bool: return q.length() > 8.0
	var q: IcePiece = _add_piece(f, _piece(Vector2(0.0, 6.0), 4.0))
	var before: Vector2 = q.pos
	f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	assert_eq(q.pos, before, "nowhere to go: left alone")


func test_a_piece_is_not_shoved_into_water_under_its_draft() -> void:
	var f: IceField = _field()
	var p: IcePiece = _add_piece(f, _piece(Vector2(6.0, 0.0), 4.0))  # draft 4 m
	Seabed.depth_override = func(q: Vector2) -> float: return 2.0 if q.x > 8.0 else 50.0
	f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	assert_gte(Seabed.depth(p.pos), p.draft_m, "in water deep enough")
	assert_gt(p.pos.length(), 7.0)


func test_a_piece_is_not_shoved_into_the_players_hull() -> void:
	var f: IceField = _field()
	_boat.pos = Vector2(14.0, 0.0)  # the player's hull lies where the radial push would go
	var p: IcePiece = _add_piece(f, _piece(Vector2(6.0, 0.0), 4.0))
	f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	var r_player: float = HullOutline.radius(BoatTypes.of_physics(_boat).outline)
	assert_gte(
		p.pos.distance_to(_boat.pos), r_player + p.diam_m * 0.5, "clear of the player's hull"
	)
	assert_gt(p.pos.length(), 5.0 + 2.0, "and of the AI boat's")


func test_a_piece_is_not_shoved_into_a_harbour_pocket() -> void:
	var dock := Vector2(40.0, 0.0)
	var f: IceField = _field([dock])
	var clear: float = _ice_cfg.harbour_clear_m
	# a piece just outside the pocket's edge, the boat on its inner side pushing it toward it
	var p: IcePiece = _add_piece(f, _piece(dock + Vector2(clear + 2.0, 0.0), 4.0))
	var at: Vector2 = p.pos + Vector2(8.0, 0.0)  # the boat on the far side: the push is dockward
	f.shove_aside(at, Vector2(0.0, -3.0), 5.0)
	assert_gte(p.pos.distance_to(dock), clear, "still out of the pocket")
	assert_gt(p.pos.distance_to(at), 5.0 + 2.0, "and clear of the hull")


func test_a_piece_already_in_a_pocket_may_be_shoved_further_out_only() -> void:
	var dock := Vector2(0.0, 0.0)
	var f: IceField = _field([dock])
	var p: IcePiece = _add_piece(f, _piece(Vector2(60.0, 0.0), 4.0))
	var d0: float = p.pos.distance_to(dock)
	f.shove_aside(Vector2(52.0, 0.0), Vector2(0.0, -3.0), 5.0)
	assert_gte(p.pos.distance_to(dock), d0 - 1e-6, "never deeper into the pocket")


func test_grounded_piece_is_lifted_only_into_water_it_floats_in() -> void:
	var f: IceField = _field()
	var p: IcePiece = _add_piece(f, _piece(Vector2(6.0, 0.0), 4.0))
	p.grounded = true
	f.shove_aside(Vector2.ZERO, Vector2(0.0, -3.0), 5.0)
	assert_false(p.grounded, "moved into deep water: afloat")


func test_the_hash_follows_a_shoved_piece() -> void:
	var f: IceField = _field()
	f.advance(120.0)  # builds the schedule and hash
	var p: IcePiece = _add_piece(f, _piece(Vector2(1000.0, 1000.0), 4.0))
	f.step(DT)  # the field takes the new piece in
	var at := Vector2(1000.0 - 6.0, 1000.0)
	f.shove_aside(at, Vector2(0.0, -3.0), 5.0)
	assert_true(f.pieces_within(p.pos, 1.0).has(p), "found where it is now")
	assert_false(f.pieces_within(Vector2(1000.0, 1000.0), 1.0).has(p), "not where it was")


func test_the_result_does_not_depend_on_the_order_of_the_pieces() -> void:
	var runs: Array = []
	for rev: bool in [false, true]:
		var f: IceField = _field()
		var list: Array[IcePiece] = []
		for k: int in 12:
			var a: float = TAU * k / 12.0
			list.append(_piece(Vector2.from_angle(a) * (4.0 + 0.5 * k), 3.0 + 0.3 * k))
		if rev:
			list.reverse()
		for p: IcePiece in list:
			_add_piece(f, p)
		for i: int in 40:
			f.shove_aside(Vector2(0.0, -0.1 * i), Vector2(0.0, -3.0), 5.0)
		var out: Array = []
		for p: IcePiece in f.pieces:
			out.append([p.diam0_m, p.pos, p.vel])
		out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		runs.append(out)
	assert_eq(runs[0], runs[1], "the same pieces end in the same places")
	var moved: int = 0
	for e: Array in runs[0]:
		if (e[2] as Vector2) != Vector2.ZERO:
			moved += 1
	gut.p("order test: %d of 12 pieces were shoved" % moved)
	assert_gt(moved, 3, "pieces really were shoved")


func test_a_save_and_load_gives_the_same_pieces_after_more_shoving() -> void:
	var a: IceField = _field()
	for k: int in 10:
		var p: IcePiece = _piece(Vector2(-30.0 + 6.0 * k, -40.0 + 1.5 * k), 3.0 + 0.4 * k)
		p.vel = Vector2(0.05, 0.02)
		a.pieces.append(p)
	a.advance(120.0)  # a schedule, stamps and a zone
	a.contact_on = true
	for i: int in 30:
		a.shove_aside(Vector2(0.0, -1.0 * i), Vector2(0.0, -3.0), 5.0)
		a.step(DT)
	var text: String = JSON.stringify(a.to_dict(), "", false, true)
	var b: IceField = _field()
	b.from_dict(JSON.parse_string(text) as Dictionary)
	for i: int in range(30, 90):
		a.shove_aside(Vector2(0.0, -1.0 * i), Vector2(0.0, -3.0), 5.0)
		a.step(DT)
		b.shove_aside(Vector2(0.0, -1.0 * i), Vector2(0.0, -3.0), 5.0)
		b.step(DT)
	assert_eq(a.pieces.size(), b.pieces.size())
	var sideways: int = 0
	for p: IcePiece in a.pieces:
		if p.vel.x != 0.05 or p.vel.y != 0.02:
			sideways += 1
	gut.p("save test: %d of %d pieces were shoved" % [sideways, a.pieces.size()])
	assert_gt(sideways, 2, "pieces really were shoved before and after the save")
	for k: int in mini(a.pieces.size(), b.pieces.size()):
		assert_eq(a.pieces[k].to_array(), b.pieces[k].to_array(), "piece %d" % k)


# --- cost and bit-identity ---


func test_no_piece_query_while_no_ai_boat_is_in_the_zone() -> void:
	var f: IceField = _field()
	_t.ice = f
	_set_zone(f, Rect2(1000.0, -500.0, 600.0, 1000.0))
	_add_piece(f, _piece(Vector2(1100.0, 0.0), 4.0))
	var b: AiBoat = _ai(Vector2(0.0, 0.0), 0.0, 6.0)  # north, away from the zone
	for i: int in 600:
		_t.tick(DT)
	assert_eq(f.shove_queries(), 0, "no hash query with the boat outside the zone")
	b.pos = Vector2(1100.0, 400.0)
	_t.tick(DT)
	assert_gt(f.shove_queries(), 0, "one once it is in")


func _run_ai(use_field: bool, contact: bool, zone_far: bool) -> Array:
	var f: IceField = null
	if use_field:
		f = _field()
		f.contact_on = contact
		_t.ice = f
		if contact:
			_set_zone(
				f,
				(
					Rect2(20000.0, 20000.0, 200.0, 200.0)
					if zone_far
					else Rect2(-200.0, -3000.0, 400.0, 1000.0)
				)
			)
			_add_piece(
				f, _piece(Vector2(20100.0, 20100.0) if zone_far else Vector2(0.0, -1500.0), 4.0)
			)
	var b: AiBoat = _ai(Vector2(0.0, 0.0), 0.0, 6.0)
	var out: Array = []
	for i: int in 60 * 30:
		_t.tick(DT)
		if i % 120 == 0:
			out.append([b.pos, b.heading, b.speed])
	_t.remove_boat(b)
	return out


func test_without_a_field_or_contact_the_traffic_is_bit_identical() -> void:
	var plain: Array = _run_ai(false, false, true)
	assert_eq(_run_ai(true, false, true), plain, "a field with contact off")
	assert_eq(_run_ai(true, true, true), plain, "contact on, the AI boat far from the zone")
