extends GutTest
## Issue #18: the boat and the ice. The real BoatPhysics and HullContact against IcePieces in
## ContactWorld.moving (#90's moving path): the damage by impact speed, the messages and events,
## the contact set (which pieces are in `moving`), and the calving splash and cues. Calm water,
## no wind, sails down, flat 50 m water unless a test says otherwise.

const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const DT: float = 1.0 / 60.0
const KN: float = 0.514444
const BOW_X: float = 4.87


## A stand-in for an AI boat in ContactWorld.moving (the ice must never disturb its entry).
class OtherBoat:
	extends RefCounted
	var pos: Vector2 = Vector2(5000.0, 5000.0)
	var heading: float = 0.0
	var vel: Vector2 = Vector2.ZERO
	var outline: PackedVector2Array = BoatTypes.default_type().outline
	var mass: float = 8000.0

	func add_contact_force(_force: Vector2, _at: Vector2) -> void:
		pass


var _cfg: BoatConfig
var _ice_cfg: IceConfig
var _fields: Array[IceField] = []
var _ice: Array[Array] = []  # [kind, speed, damage]
var _boats: Array[Array] = []  # [id, speed]
var _hull: Array[Array] = []  # [speed, hard, damage]
var _msgs: Array[Array] = []  # [text, kind]
var _played: Array[StringName] = []
var _amp_saved: float = 0.0


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig
	_ice_cfg = load("res://data/ice_config.tres") as IceConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 0.0
	Waves.tide_m = 0.0
	Waves.current_fn = Callable()
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	ContactWorld.clear()
	Game.mode = &"cruise"
	_ice.clear()
	_boats.clear()
	_hull.clear()
	_msgs.clear()
	_played.clear()
	Events.ice_contact.connect(_on_ice)
	Events.boat_contact.connect(_on_boat)
	Events.hull_contact.connect(_on_hull)
	Events.message.connect(_on_message)
	Cues.played.connect(_on_played)


func after_each() -> void:
	Events.ice_contact.disconnect(_on_ice)
	Events.boat_contact.disconnect(_on_boat)
	Events.hull_contact.disconnect(_on_hull)
	Events.message.disconnect(_on_message)
	Cues.played.disconnect(_on_played)
	Cues.stop_all()
	for f: IceField in _fields:
		f.free()
	_fields.clear()
	ContactWorld.clear()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	Game.mode = &"cruise"


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.sea_scale = 1.0
	Wind.main = null


func _on_ice(kind: StringName, speed: float, damage: float) -> void:
	_ice.append([kind, speed, damage])


func _on_boat(id: StringName, speed: float) -> void:
	_boats.append([id, speed])


func _on_hull(speed: float, hard: bool, damage: float) -> void:
	_hull.append([speed, hard, damage])


func _on_message(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


func _on_played(n: StringName) -> void:
	_played.append(n)


## A field with no sources (or one stub fjord) over flat 50 m water, contact on, and the boat.
func _field(sources: Array[IslandData] = [], cfg: IceConfig = null) -> IceField:
	var r := RegionData.new()
	r.islands = sources
	var f := IceField.new()
	f.setup(r, cfg if cfg != null else _ice_cfg)
	f.contact_on = true
	_fields.append(f)
	return f


func _fjord(calving: float, at: Vector2 = Vector2(0.0, -20000.0)) -> IslandData:
	var d := IslandData.new()
	d.id = &"stub_fjord"
	d.type = IslandData.Type.FJORD
	d.position = at
	d.radius_m = 1500.0
	d.calving = calving
	d.seed = 11
	return d


## [BoatPhysics, HullContact] at the origin heading north: sails down, no visuals.
func _boat(u: float, cfg: BoatConfig = null) -> Array:
	var bp := BoatPhysics.new(cfg if cfg != null else _cfg)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.pos = Vector2.ZERO
	bp.heading = 0.0
	bp.u = u
	var hc := HullContact.new(bp)
	return [bp, hc]


func _piece(kind: IcePiece.Kind, p: Vector2, diam: float, free: float) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var piece: IcePiece = IcePiece.make(kind, _ice_cfg, rng, p)
	piece.diam0_m = diam
	piece.freeboard0_m = free
	piece.set_scale(1.0)
	return piece


## A piece dead ahead of the boat (heading north), its near edge `gap` m off the bow. `turn` is
## the piece's heading: PI / 8 turns one flat edge of its 8-sided outline square to the bow.
func _ahead(
	kind: IcePiece.Kind, diam: float, free: float, gap: float, turn: float = 0.0
) -> IcePiece:
	var p: IcePiece = _piece(kind, Vector2.ZERO, diam, free)
	p.heading = turn
	var ext: float = 0.0
	for o: Vector2 in p.outline:
		ext = maxf(ext, -o.x * cos(turn) + o.y * sin(turn))  # toward the boat (south, +z)
	p.pos = Vector2(0.0, -(BOW_X + gap + ext))
	return p


## A piece held fast by the bottom: the water is only 1 m deep where it sits.
func _fixed(p: IcePiece) -> void:
	p.grounded = true
	Seabed.depth_override = func(_q: Vector2) -> float: return 1.0


## One head-on hit on a fixed piece at `speed` m/s. Returns the impact speed, the damage
## this hit added and the boat.
func _hit(kind: IcePiece.Kind, speed: float, from: float = 0.0) -> Dictionary:
	var rb: Array = _boat(speed)
	var bp: BoatPhysics = rb[0]
	var hc: HullContact = rb[1]
	bp.hull_damage = from
	var f: IceField = _field()
	f.boat = bp
	var size: Vector2 = Vector2(10.0, 2.5) if kind == IcePiece.Kind.BERGY else Vector2(3.0, 0.4)
	var p: IcePiece = _ahead(kind, size.x, size.y, 0.02, PI / 8.0)
	_fixed(p)
	f.pieces.append(p)
	var hs := HullState.new(bp)
	var tow: Array[int] = [0]
	hs.leak_fast.connect(func() -> void: tow[0] += 1)
	for i: int in 120:
		f.step(DT)
		bp.step(DT)
		hs.tick(DT, false)
	return {"impact": hc.last_impact_mps, "bp": bp, "hc": hc, "piece": p, "hs": hs, "tow": tow}


func _expect(p: IcePiece, impact: float) -> float:
	return maxf(impact - p.damage_from_mps, 0.0) * p.damage_pct_per_mps


# --- damage by impact speed ---


func test_bergy_damage_is_the_formula_of_the_measured_impact_speed() -> void:
	for kn: float in [1.0, 2.0, 4.0, 6.0]:
		_ice.clear()
		_boats.clear()
		var r: Dictionary = _hit(IcePiece.Kind.BERGY, kn * KN)
		var bp: BoatPhysics = r["bp"]
		var impact: float = r["impact"]
		var want: float = _expect(r["piece"], impact)
		gut.p(
			(
				"bergy %.0f kn: impact %.3f m/s, damage %.2f (formula %.2f)"
				% [kn, impact, bp.hull_damage, want]
			)
		)
		assert_almost_eq(impact, kn * KN, 0.05, "impact speed at %.0f kn" % kn)
		assert_almost_eq(bp.hull_damage, want, 0.5, "damage at %.0f kn" % kn)
		assert_eq(_ice.size(), 1, "one ice_contact at %.0f kn" % kn)
		assert_eq(_boats.size(), 0, "no boat_contact")
		if _ice.size() == 1:
			assert_eq(_ice[0][0], &"bergy")
			assert_almost_eq(float(_ice[0][1]), impact, 1e-6)
			assert_almost_eq(float(_ice[0][2]), bp.hull_damage, 1e-6)
		ContactWorld.clear()
		_cleanup_fields()


func test_growler_damage_is_the_formula_of_the_measured_impact_speed() -> void:
	for kn: float in [1.0, 2.0, 4.0, 6.0]:
		_ice.clear()
		var r: Dictionary = _hit(IcePiece.Kind.GROWLER, kn * KN)
		var bp: BoatPhysics = r["bp"]
		var impact: float = r["impact"]
		var want: float = _expect(r["piece"], impact)
		gut.p(
			(
				"growler %.0f kn: impact %.3f m/s, damage %.2f (formula %.2f)"
				% [kn, impact, bp.hull_damage, want]
			)
		)
		assert_almost_eq(bp.hull_damage, want, 0.5, "damage at %.0f kn" % kn)
		assert_eq(_ice.size(), 1)
		if _ice.size() == 1:
			assert_eq(_ice[0][0], &"growler")
		ContactWorld.clear()
		_cleanup_fields()


func test_the_per_piece_numbers_are_the_source() -> void:
	var cfg: IceConfig = _ice_cfg.duplicate() as IceConfig
	cfg.damage_from_mps = {"bergy": 1.0, "growler": 0.4}
	cfg.damage_pct_per_mps = {"bergy": 50.0, "growler": 12.0}
	var rb: Array = _boat(2.0)
	var bp: BoatPhysics = rb[0]
	var hc: HullContact = rb[1]
	var f: IceField = _field([], cfg)
	f.boat = bp
	var p: IcePiece = _ahead(IcePiece.Kind.BERGY, 10.0, 2.5, 0.02)
	p.set_kind_numbers(cfg)
	_fixed(p)
	f.pieces.append(p)
	for i: int in 120:
		f.step(DT)
		bp.step(DT)
	assert_almost_eq(bp.hull_damage, (hc.last_impact_mps - 1.0) * 50.0, 0.5)


func test_the_messages_are_ice_and_struck_ice() -> void:
	var r: Dictionary = _hit(IcePiece.Kind.BERGY, 2.0 * KN)
	var bp: BoatPhysics = r["bp"]
	assert_eq(_msgs.size(), 1)
	if _msgs.size() == 1:
		assert_eq(_msgs[0][0], "Struck ice! Hull damage %d%%" % roundi(bp.hull_damage))
		assert_eq(_msgs[0][1], &"alarm")
	assert_eq(tr("MSG_ICE_DAMAGE"), "Struck ice! Hull damage %d%%")
	assert_eq(tr("MSG_ICE_BUMP"), "Ice!")


func test_the_message_gives_the_total_damage() -> void:
	var r: Dictionary = _hit(IcePiece.Kind.BERGY, 2.0 * KN, 10.0)
	var bp: BoatPhysics = r["bp"]
	assert_gt(bp.hull_damage, 20.0)
	assert_eq(_msgs[0][0], "Struck ice! Hull damage %d%%" % roundi(bp.hull_damage))
	assert_almost_eq(
		float(_ice[0][2]), bp.hull_damage - 10.0, 1e-6, "the event has this hit's damage"
	)


func test_a_hard_touch_without_damage_says_ice() -> void:
	# A growler at 0.35 m/s: over HARD_MPS (0.3) but under its 0.4 m/s damage threshold.
	var r: Dictionary = _hit(IcePiece.Kind.GROWLER, 0.35)
	var bp: BoatPhysics = r["bp"]
	assert_eq(bp.hull_damage, 0.0)
	assert_eq(_msgs, [["Ice!", &"warning"]] as Array[Array])
	assert_eq(_ice.size(), 1)
	if _ice.size() == 1:
		assert_eq(_ice[0][2], 0.0)


func test_under_hard_mps_it_is_a_soft_touch_and_nothing_else() -> void:
	var r: Dictionary = _hit(IcePiece.Kind.BERGY, 0.2)
	var bp: BoatPhysics = r["bp"]
	assert_eq(bp.hull_damage, 0.0)
	assert_true(_msgs.is_empty(), "no message")
	assert_true(_ice.is_empty(), "no ice_contact for a soft touch")
	assert_eq(_boats.size(), 0)
	assert_eq(_hull.size(), 1, "hull_contact as #90 has it")
	if _hull.size() == 1:
		assert_false(_hull[0][1], "soft")
		assert_eq(_hull[0][2], 0.0)


func test_a_hard_ice_hit_is_not_a_hull_bump_and_not_a_boat_contact() -> void:
	_hit(IcePiece.Kind.BERGY, 4.0 * KN)
	assert_eq(_boats.size(), 0, "#66's Learn rule never sees ice")
	assert_eq(_ice.size(), 1)
	assert_true(_hull.is_empty(), "no hard hull_contact, so no hull_bump_hard")


func test_damage_is_clamped_at_100() -> void:
	var r: Dictionary = _hit(IcePiece.Kind.BERGY, 6.0 * KN, 90.0)
	var bp: BoatPhysics = r["bp"]
	assert_eq(bp.hull_damage, 100.0)
	assert_almost_eq(float(_ice[0][2]), 10.0, 1e-6)


func test_slowing_pays_and_the_tow_is_offered_over_70() -> void:
	var h2: Dictionary = _hit(IcePiece.Kind.BERGY, 2.0 * KN)
	var d2: float = (h2["bp"] as BoatPhysics).hull_damage
	_cleanup_fields()
	ContactWorld.clear()
	var h6: Dictionary = _hit(IcePiece.Kind.BERGY, 6.0 * KN)
	var bp6: BoatPhysics = h6["bp"]
	var d6: float = bp6.hull_damage
	gut.p("bergy damage: 2 kn %.2f, 6 kn %.2f, ratio %.2f" % [d2, d6, d6 / d2])
	assert_gte(d6, 3.5 * d2, "slowing pays")
	assert_lt(d6, 70.0, "6 kn is just under 70 %")
	var hs6: HullState = h6["hs"]
	assert_gt(hs6.leak_rate_lps(), 0.0, "leaks after the 6 kn hit")
	assert_eq((h6["tow"] as Array[int])[0], 0, "no tow at 6 kn")
	_cleanup_fields()
	ContactWorld.clear()
	var h65: Dictionary = _hit(IcePiece.Kind.BERGY, 6.5 * KN)
	var bp65: BoatPhysics = h65["bp"]
	gut.p("bergy 6.5 kn: impact %.3f m/s, damage %.2f" % [float(h65["impact"]), bp65.hull_damage])
	assert_gt(bp65.hull_damage, 70.0, "6.5 kn is over 70 %")
	assert_eq((h65["tow"] as Array[int])[0], 1, "6.5 kn offers the tow")


func test_a_glancing_blow_counts_only_its_closing_speed() -> void:
	# 4 kn past a fixed bergy bit's side: the closing speed is a fraction of the boat's.
	var rb: Array = _boat(4.0 * KN)
	var bp: BoatPhysics = rb[0]
	var hc: HullContact = rb[1]
	var f: IceField = _field()
	f.boat = bp
	var p: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(3.9, -8.0), 10.0, 2.5)
	_fixed(p)
	f.pieces.append(p)
	for i: int in 180:
		f.step(DT)
		bp.step(DT)
	gut.p(
		(
			"glancing: impact %.3f m/s of %.3f, damage %.2f"
			% [hc.last_impact_mps, 4.0 * KN, bp.hull_damage]
		)
	)
	assert_lt(hc.last_impact_mps, 4.0 * KN * 0.8, "less than the boat's speed")
	assert_almost_eq(bp.hull_damage, _expect(p, hc.last_impact_mps), 0.5)


func test_a_hit_in_a_marina_pushes_without_damage() -> void:
	var rb: Array = _boat(2.0)
	var bp: BoatPhysics = rb[0]
	var hc: HullContact = rb[1]
	hc.damage_enabled = false
	var f: IceField = _field()
	f.boat = bp
	var p: IcePiece = _ahead(IcePiece.Kind.BERGY, 10.0, 2.5, 0.02)
	_fixed(p)
	f.pieces.append(p)
	for i: int in 120:
		f.step(DT)
		bp.step(DT)
	assert_eq(bp.hull_damage, 0.0)


func test_other_contacts_still_use_the_boat_event() -> void:
	var rb: Array = _boat(0.5)
	var bp: BoatPhysics = rb[0]
	var other := OtherBoat.new()
	other.heading = PI
	other.pos = Vector2(0.0, -(2.0 * BOW_X + 0.05))
	ContactWorld.moving.append(other)
	for i: int in 120:
		bp.step(DT)
	assert_true(_ice.is_empty())


# --- the contact set ---


func _spread(f: IceField, n: int, half_m: float, seed_v: int) -> Array[IcePiece]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var out: Array[IcePiece] = []
	for i: int in n:
		var kind: IcePiece.Kind = (
			IcePiece.Kind.BERGY if rng.randf() < 0.3 else IcePiece.Kind.GROWLER
		)
		var p: IcePiece = IcePiece.make(kind, _ice_cfg, rng, Vector2.ZERO, rng.randf() * TAU)
		p.pos = Vector2(rng.randf_range(-half_m, half_m), rng.randf_range(-half_m, half_m))
		f.pieces.append(p)
		out.append(p)
	return out


func _ice_in_moving() -> Array[IcePiece]:
	var out: Array[IcePiece] = []
	for o: Variant in ContactWorld.moving:
		if o is IcePiece:
			out.append(o as IcePiece)
	return out


func _within(f: IceField, at: Vector2) -> Array[IcePiece]:
	var out: Array[IcePiece] = []
	for p: IcePiece in f.pieces:
		if p.pos.distance_to(at) <= _ice_cfg.contact_m:
			out.append(p)
	return out


func _same_set(a: Array[IcePiece], b: Array[IcePiece]) -> bool:
	if a.size() != b.size():
		return false
	for p: IcePiece in a:
		if not b.has(p):
			return false
	return true


func test_moving_holds_exactly_the_pieces_within_contact_m() -> void:
	var rb: Array = _boat(3.0)
	var bp: BoatPhysics = rb[0]
	var f: IceField = _field()
	f.boat = bp
	_spread(f, 300, 300.0, 77)
	var ai := OtherBoat.new()
	ContactWorld.moving.append(ai)
	var most: int = 0
	var bad: int = 0
	var seen: Dictionary = {}
	for i: int in 1500:
		f.step(DT)
		var want: Array[IcePiece] = _within(f, bp.pos)
		var have: Array[IcePiece] = _ice_in_moving()
		most = maxi(most, have.size())
		for p: IcePiece in have:
			seen[p] = true
		if not _same_set(want, have):
			bad += 1
		assert_eq(ContactWorld.moving.size(), have.size() + 1, "the AI boat's entry is kept")
		assert_true(ContactWorld.moving.has(ai))
		bp.step(DT)
	gut.p(
		(
			"contact set: at most %d ice objects in moving, %d pieces seen, %d mismatching steps"
			% [most, seen.size(), bad]
		)
	)
	assert_eq(bad, 0, "moving holds exactly the pieces within contact_m")
	assert_gt(seen.size(), 2, "the boat did pass pieces")
	assert_lt(most, 40, "never all of them")


func test_ai_boats_added_later_and_their_order_are_undisturbed() -> void:
	var rb: Array = _boat(0.0)
	var bp: BoatPhysics = rb[0]
	var f: IceField = _field()
	f.boat = bp
	var a := OtherBoat.new()
	ContactWorld.moving.append(a)
	var p1: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(30.0, 0.0), 3.0, 0.4)
	f.pieces.append(p1)
	f.step(DT)
	var b := OtherBoat.new()
	ContactWorld.moving.append(b)
	var p2: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(-30.0, 10.0), 8.0, 2.0)
	p2.life_s = p1.life_s + 1.0
	f.pieces.append(p2)
	f.step(DT)
	assert_true(ContactWorld.moving.has(a))
	assert_true(ContactWorld.moving.has(b))
	assert_true(ContactWorld.moving.has(p1))
	assert_true(ContactWorld.moving.has(p2))
	assert_lt(ContactWorld.moving.find(a), ContactWorld.moving.find(b), "AI order kept")
	bp.pos = Vector2(5000.0, 5000.0)
	f.step(DT)
	assert_eq(ContactWorld.moving.size(), 2, "only the two AI boats are left")
	assert_true(ContactWorld.moving.has(a) and ContactWorld.moving.has(b))


func test_nothing_is_added_with_contact_off() -> void:
	var rb: Array = _boat(0.0)
	var bp: BoatPhysics = rb[0]
	var f: IceField = _field()
	f.contact_on = false
	f.boat = bp
	_spread(f, 20, 40.0, 5)
	for i: int in 30:
		f.step(DT)
	assert_true(_ice_in_moving().is_empty())
	f.contact_on = true
	f.step(DT)
	assert_false(_ice_in_moving().is_empty(), "on, they join")
	f.contact_on = false
	f.step(DT)
	assert_true(_ice_in_moving().is_empty(), "off again, they leave")


func test_a_piece_leaves_when_out_of_range() -> void:
	var rb: Array = _boat(0.0)
	var bp: BoatPhysics = rb[0]
	var f: IceField = _field()
	f.boat = bp
	var p: IcePiece = _piece(
		IcePiece.Kind.GROWLER, Vector2(0.0, -_ice_cfg.contact_m + 1.0), 3.0, 0.4
	)
	f.pieces.append(p)
	f.step(DT)
	assert_true(ContactWorld.moving.has(p), "59 m: in")
	bp.pos = Vector2(0.0, 30.0)  # now 91 m away
	f.step(DT)
	assert_false(ContactWorld.moving.has(p), "out of range: gone")


func test_a_melted_piece_leaves() -> void:
	var rb: Array = _boat(0.0)
	var f: IceField = _field()
	f.boat = rb[0]
	var p: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(10.0, 0.0), 3.0, 0.4)
	f.pieces.append(p)
	f.step(DT)
	assert_true(ContactWorld.moving.has(p))
	p.age_s = p.life_s
	f.step(DT)
	assert_false(ContactWorld.moving.has(p), "melted away")
	assert_false(f.pieces.has(p))


func test_a_piece_in_its_last_fade_s_is_not_in_the_set() -> void:
	var rb: Array = _boat(0.0)
	var f: IceField = _field()
	f.boat = rb[0]
	var p: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(10.0, 0.0), 3.0, 0.4)
	f.pieces.append(p)
	f.step(DT)
	assert_true(ContactWorld.moving.has(p), "in while it is whole")
	assert_almost_eq(_ice_cfg.fade_s, 30.0, 1e-6, "the ruling's 30 s is IceConfig.fade_s")
	p.age_s = p.life_s - (_ice_cfg.fade_s - 1.0) * p.melt_rate
	f.step(DT)
	assert_false(ContactWorld.moving.has(p), "29 s of life left: fading, out of the set")
	assert_true(f.pieces.has(p), "still in the field (it melts away, not removed)")
	var q: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(0.0, 10.0), 3.0, 0.4)
	q.age_s = q.life_s - 5.0 * q.melt_rate
	f.pieces.append(q)
	f.step(DT)
	assert_false(ContactWorld.moving.has(q), "a fading piece does not join")
	var w: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(-10.0, 0.0), 3.0, 0.4)
	w.age_s = w.life_s - (_ice_cfg.fade_s + 5.0) * w.melt_rate
	f.pieces.append(w)
	f.step(DT)
	assert_true(ContactWorld.moving.has(w), "35 s left: whole")


func test_a_fading_sliver_does_no_damage() -> void:
	var rb: Array = _boat(3.0 * KN * 2.0)
	var bp: BoatPhysics = rb[0]
	var f: IceField = _field()
	f.boat = bp
	var p: IcePiece = _ahead(IcePiece.Kind.BERGY, 10.0, 2.5, 0.02, PI / 8.0)
	_fixed(p)
	p.age_s = p.life_s - 10.0 * p.melt_rate
	f.pieces.append(p)
	for i: int in 120:
		f.step(DT)
		bp.step(DT)
	assert_true(_ice.is_empty(), "no ice contact event")
	assert_almost_eq(bp.hull_damage, 0.0, 1e-9)


func test_the_contact_order_has_a_third_key() -> void:
	var order: Array[Array] = []
	for flip: int in 2:
		ContactWorld.clear()
		var rb: Array = _boat(0.0)
		var f: IceField = _field()
		f.boat = rb[0]
		var a: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(10.0, 0.0), 3.0, 0.4)
		var b: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(-10.0, 5.0), 3.0, 0.4)
		a.life_s = 9000.0
		b.life_s = 9000.0
		a.yaw_own = 0.1
		b.yaw_own = 0.2
		assert_eq(a.diam0_m, b.diam0_m, "tied on life and size")
		assert_eq(a.freeboard0_m, b.freeboard0_m, "and on freeboard")
		if flip == 0:
			f.pieces.append(a)
			f.pieces.append(b)
		else:
			f.pieces.append(b)
			f.pieces.append(a)
		f.step(DT)
		var ice: Array[IcePiece] = _ice_in_moving()
		order.append([ice[0].yaw_own, ice[1].yaw_own])
	assert_eq(order[0], order[1], "the same order whichever way the list was filled")


func test_a_trimmed_piece_leaves() -> void:
	var cfg: IceConfig = _ice_cfg.duplicate() as IceConfig
	var rb: Array = _boat(0.0)
	var f: IceField = _field([_fjord(1.0)], cfg)
	f.boat = rb[0]
	var p: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(10.0, 0.0), 0.2, 0.05)
	f.pieces.append(p)
	f.step(DT)
	assert_true(ContactWorld.moving.has(p))
	cfg.max_pieces = f.pieces.size()
	f.calve_now()  # more pieces than the cap: the smallest growler goes first
	assert_false(f.pieces.has(p), "it was the smallest growler")
	f.step(DT)
	assert_false(ContactWorld.moving.has(p), "trimmed: gone")


func test_clear_empties_the_ice_in_moving_at_once() -> void:
	var rb: Array = _boat(0.0)
	var f: IceField = _field()
	f.boat = rb[0]
	var ai := OtherBoat.new()
	ContactWorld.moving.append(ai)
	_spread(f, 10, 40.0, 9)
	f.step(DT)
	assert_false(_ice_in_moving().is_empty())
	f.clear()
	assert_true(_ice_in_moving().is_empty(), "no ice in moving after clear()")
	assert_true(ContactWorld.moving.has(ai))
	f.step(DT)
	assert_true(_ice_in_moving().is_empty())


func test_loading_over_replaces_the_ice_in_moving() -> void:
	var rb: Array = _boat(0.0)
	var f: IceField = _field()
	f.boat = rb[0]
	var other: IceField = _field()
	var q: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(-20.0, 5.0), 9.0, 2.0)
	other.pieces.append(q)
	other.boat = rb[0]
	other.step(DT)
	var d: Dictionary = other.to_dict()
	other.clear()
	var mine: Array[IcePiece] = _spread(f, 6, 40.0, 3)
	f.step(DT)
	assert_false(_ice_in_moving().is_empty())
	f.from_dict(d)
	for p: IcePiece in mine:
		assert_false(ContactWorld.moving.has(p), "the old pieces are gone")
	f.step(DT)
	var now: Array[IcePiece] = _ice_in_moving()
	assert_eq(now.size(), 1, "the loaded piece joins")
	if now.size() == 1:
		assert_almost_eq(now[0].pos.x, -20.0, 1.0)


func test_a_freed_field_leaves_no_ice_behind() -> void:
	var rb: Array = _boat(0.0)
	var f: IceField = _field()
	f.boat = rb[0]
	_spread(f, 5, 30.0, 4)
	f.step(DT)
	assert_false(_ice_in_moving().is_empty())
	_fields.erase(f)
	f.free()
	assert_true(_ice_in_moving().is_empty())


func test_a_piece_takes_the_boats_substep() -> void:
	var cfg: BoatConfig = _cfg.duplicate() as BoatConfig
	cfg.substep_hz = 120.0
	var rb: Array = _boat(0.0, cfg)
	var f: IceField = _field()
	f.boat = rb[0]
	var p: IcePiece = _piece(IcePiece.Kind.GROWLER, Vector2(10.0, 0.0), 3.0, 0.4)
	f.pieces.append(p)
	f.step(DT)
	assert_almost_eq(p.substep_h, 1.0 / 120.0, 1e-9)


func test_no_per_step_allocation_when_the_set_is_unchanged() -> void:
	var rb: Array = _boat(0.0)
	var f: IceField = _field()
	f.boat = rb[0]
	_spread(f, 8, 40.0, 12)
	f.step(DT)
	var before: Array = ContactWorld.moving.duplicate()
	for i: int in 50:
		f.step(DT)
	assert_eq(ContactWorld.moving, before, "same objects, same order, nothing churned")


# --- save and load mid-contact ---


## A free 3 m growler ahead of a boat doing 1.5 m/s, stepped `steps` steps; the run can save
## the field through JSON text at `save_at` and load it back into the same field object.
func _push_run(steps: int, save_at: int) -> Dictionary:
	var rb: Array = _boat(1.5)
	var bp: BoatPhysics = rb[0]
	var hc: HullContact = rb[1]
	var f: IceField = _field()
	f.boat = bp
	var p: IcePiece = _ahead(IcePiece.Kind.GROWLER, 3.0, 0.5, 0.5)
	f.pieces.append(p)
	var in_contact_at_save: bool = false
	var touched: bool = false
	for i: int in steps:
		if i == save_at:
			in_contact_at_save = hc.in_contact
			var text: String = JSON.stringify(f.to_dict())
			f.from_dict(JSON.parse_string(text) as Dictionary)
		f.step(DT)
		bp.step(DT)
		touched = touched or hc.in_contact
	var arrays: Array = []
	for q: IcePiece in f.pieces:
		arrays.append(q.to_array())
	return {
		"pos": bp.pos,
		"u": bp.u,
		"v": bp.v,
		"heading": bp.heading,
		"damage": bp.hull_damage,
		"pieces": arrays,
		"contact_at_save": in_contact_at_save,
		"touched": touched,
		"moving": _ice_in_moving().size(),
	}


func test_save_and_load_mid_contact_continues_identically() -> void:
	var base: Dictionary = _push_run(240, -1)
	_cleanup_fields()
	ContactWorld.clear()
	assert_true(base["touched"], "the boat does push the piece")
	var saved: Dictionary = {}
	var at: int = 0
	for k: int in [40, 50, 60, 70]:
		saved = _push_run(240, k)
		_cleanup_fields()
		ContactWorld.clear()
		if saved["contact_at_save"]:
			at = k
			break
	assert_gt(at, 0, "one of the save points is in the middle of the contact")
	assert_eq(saved["pos"], base["pos"], "boat position")
	assert_eq(saved["u"], base["u"], "boat speed")
	assert_eq(saved["v"], base["v"])
	assert_eq(saved["heading"], base["heading"])
	assert_eq(saved["damage"], base["damage"])
	assert_eq(saved["pieces"], base["pieces"], "every piece number")
	assert_eq(saved["moving"], base["moving"])


# --- the calving splash and cue ---


func _face_point(d: IslandData) -> Vector2:
	var shape := IslandShapes.shape(d) as IslandShapes.FjordShape
	var t: float = shape.face_t()
	var w: Vector3 = shape.world * Vector3(shape.centre_x(t), 0.0, shape.half_len - t)
	return Vector2(w.x, w.z)


func test_a_live_calving_near_the_player_splashes_and_signals() -> void:
	var d: IslandData = _fjord(1.0)
	var f: IceField = _field([d])
	var face: Vector2 = _face_point(d)
	f.set_focus(face + Vector2(1500.0, 0.0))
	var fx := MarineFx.new()
	fx.sounds = false
	add_child_autofree(fx)
	f.splash_fx = fx
	var seen: Array[Vector2] = []
	f.calving_seen.connect(func(at: Vector2, _dist: float) -> void: seen.append(at))
	f.calve_now()
	assert_eq(fx.splash_count, 1, "one splash")
	assert_eq(seen.size(), 1)
	if seen.size() == 1:
		assert_almost_eq(seen[0].distance_to(face), 0.0, 1.0, "at the face")


func test_no_splash_beyond_3_km_or_without_a_player_or_in_advance() -> void:
	var d: IslandData = _fjord(1.0)
	var f: IceField = _field([d])
	var face: Vector2 = _face_point(d)
	var fx := MarineFx.new()
	fx.sounds = false
	add_child_autofree(fx)
	f.splash_fx = fx
	var seen: Array[int] = [0]
	f.calving_seen.connect(func(_at: Vector2, _dist: float) -> void: seen[0] += 1)
	f.calve_now()
	assert_eq(fx.splash_count, 0, "no player")
	f.set_focus(face + Vector2(3100.0, 0.0))
	f.calve_now()
	assert_eq(fx.splash_count, 0, "3.1 km away")
	f.set_focus(face + Vector2(1000.0, 0.0))
	f.advance(7200.0)  # many calvings, none of them live
	assert_eq(fx.splash_count, 0, "not in a warm start or a jump")
	assert_eq(seen[0], 0)
	f.set_focus(face + Vector2(2900.0, 0.0))
	f.calve_now()
	assert_eq(fx.splash_count, 1, "2.9 km away")


func test_the_director_plays_the_ice_cues() -> void:
	var p := BoatPhysics.new(_cfg)
	var d := AudioDirector.new()
	d.physics = p
	add_child_autofree(d)
	Events.ice_contact.emit(&"bergy", 2.0, 30.0)
	assert_has(_played, &"ground_crunch")
	assert_does_not_have(_played, &"hull_bump_hard")
	_played.clear()
	var dd: IslandData = _fjord(1.0)
	var f: IceField = _field([dd])
	f.set_focus(_face_point(dd) + Vector2(800.0, 0.0))
	d.set_ice_field(f)
	f.calve_now()
	assert_has(_played, &"thunder", "the calving rumble")
	_played.clear()
	d.set_ice_field(null)
	f.calve_now()
	assert_does_not_have(_played, &"thunder", "disconnected")


# --- helpers ---


func _cleanup_fields() -> void:
	for f: IceField in _fields:
		f.free()
	_fields.clear()


# --- a time jump never leaves ice on the boat ---


## A field and an anchored boat (sails down, no way on) with `near` pieces placed round it
## (5 m to 30 m off the hull) and one far piece. One step first, so the field knows the clock.
func _anchored(near: Array[Vector2]) -> Dictionary:
	var rb: Array = _boat(0.0)
	var bp: BoatPhysics = rb[0]
	var f: IceField = _field()
	f.boat = bp
	var all: Array[IcePiece] = []
	for at: Vector2 in near:
		all.append(_piece(IcePiece.Kind.BERGY, at, 12.0, 3.0))
	var far: IcePiece = _piece(IcePiece.Kind.BERGY, Vector2(400.0, 300.0), 12.0, 3.0)
	for p: IcePiece in all:
		p.stamp = 0.0
		f.pieces.append(p)
	far.stamp = 0.0
	f.pieces.append(far)
	f.step(DT)
	f.step(DT)  # pieces added by hand join the near set at their first wheel bucket (2 steps)
	return {"bp": bp, "hc": rb[1], "f": f, "far": far}


func test_a_time_jump_at_anchor_leaves_no_ice_within_contact_m() -> void:
	var near: Array[Vector2] = [Vector2(7.0, 0.0), Vector2(-9.0, -12.0), Vector2(0.0, 25.0)]
	var s: Dictionary = _anchored(near)
	var bp: BoatPhysics = s["bp"]
	var f: IceField = s["f"]
	var far: IcePiece = s["far"]
	var clock0: float = Clock.game_time
	var age0: float = far.age_s
	assert_gt(f.contact_count(), 0, "before the jump the near ice is in contact")
	Clock.game_time += 8.0 * 3600.0
	f.step(DT)
	f.step(DT)
	Clock.game_time = clock0
	assert_gt(far.age_s, age0 + 100.0, "the field really advanced (the far piece aged)")
	assert_gt(f.pieces.size(), 0)
	assert_eq(f.pieces_within(bp.pos, _ice_cfg.contact_m).size(), 0, "none within contact_m")
	for p: IcePiece in f.pieces:
		assert_gt(p.pos.distance_to(bp.pos), _ice_cfg.contact_m, "piece at %s" % p.pos)
	assert_eq(f.contact_count(), 0, "nothing in the contact set")
	for o: Variant in ContactWorld.moving:
		assert_false(o is IcePiece, "no ice among the moving objects")
	var hull0: float = bp.hull_damage
	for i: int in 240:
		bp.step(DT)
	assert_eq(bp.hull_damage, hull0, "no damage")
	assert_lt(bp.pos.length(), 1.0, "the boat was not thrown")
	assert_true(_ice.is_empty(), "no ice event")


func test_a_time_jump_while_touching_ice_leaves_no_stale_episode() -> void:
	var s: Dictionary = _anchored([Vector2(0.0, -(BOW_X + 3.0))] as Array[Vector2])
	var bp: BoatPhysics = s["bp"]
	var f: IceField = s["f"]
	bp.u = 1.0  # creeps onto the piece: a live contact episode
	for i: int in 60:
		f.step(DT)
		bp.step(DT)
	assert_gt(f.contact_count(), 0, "in contact with the piece")
	var events: int = _ice.size() + _hull.size()
	var clock0: float = Clock.game_time
	Clock.game_time += 8.0 * 3600.0
	f.step(DT)
	Clock.game_time = clock0
	assert_eq(f.contact_count(), 0, "the piece is gone from the set")
	bp.u = 0.0
	var hull0: float = bp.hull_damage
	for i: int in 240:
		f.step(DT)
		bp.step(DT)
	assert_eq(_ice.size() + _hull.size(), events, "no further contact events after the jump")
	assert_eq(bp.hull_damage, hull0, "no damage after the jump")
	assert_lt(bp.pos.length(), 8.0, "and the boat was not thrown")
