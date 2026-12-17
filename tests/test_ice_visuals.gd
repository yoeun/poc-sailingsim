extends GutTest
## Issue #18: the ice meshes (triangle limits, variants) and IceVisuals: at most five
## MultiMeshInstances, the LOD and culling by camera distance, the buffer (position, heading, bob
## on the waves), the fade, brash only without contact, nothing drawn for an empty field.

const NORTH_ID: StringName = &"northwest"
const FLOATS: int = IceVisuals.FLOATS_PER_INSTANCE
const DT: float = 1.0 / 60.0
## The bob sums the sea's own waves at the piece's point (see IceVisuals); Waves.height inverts
## the rest point. They differ by the orbit times the slope: a few cm at sea_scale 2.
const SEA_TOL_M: float = 0.06
const LEAN_TOL: float = 0.03
const BIG_SEA_TOL_M: float = 0.15  # the cheap surface against Waves.height in a 30 m sea

var _cfg: IceConfig
var _fields: Array[IceField] = []
var _sea_scale_was: float = 1.0
var _time_was: float = 0.0


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig


func before_each() -> void:
	_sea_scale_was = Waves.sea_scale
	_time_was = Waves.time
	Waves.sea_scale = 0.0  # flat water unless a test asks for chop
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND


func after_each() -> void:
	Waves.sea_scale = _sea_scale_was
	Waves.time = _time_was
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	for f: IceField in _fields:
		f.free()
	_fields.clear()


func after_all() -> void:
	RegionLoader.clear()


func _field(contact: bool = true) -> IceField:
	var d := IslandData.new()
	d.id = &"stub_fjord"
	d.type = IslandData.Type.FJORD
	d.radius_m = 1500.0
	d.calving = 1.0
	d.seed = 11
	var r := RegionData.new()
	r.islands = [d] as Array[IslandData]
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = contact
	_fields.append(f)
	return f


func _vis(f: IceField, cam: Vector3 = Vector3.ZERO) -> IceVisuals:
	var v := IceVisuals.new()
	add_child_autofree(v)
	v.set_process(false)
	v.setup(f)
	v.set_camera_position(cam)
	return v


func _piece(
	f: IceField, kind: IcePiece.Kind, at: Vector2, diam: float = 8.0, free: float = 2.0
) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5 + f.pieces.size() + f.brash.size()
	var p: IcePiece = IcePiece.make(kind, _cfg, rng, at, 0.7)
	p.diam0_m = diam
	p.freeboard0_m = free
	p.set_scale(1.0)
	p.stamp = f.sim_time()
	if kind == IcePiece.Kind.BRASH:
		f.brash.append(p)
	else:
		f.pieces.append(p)
	return p


## The 16 floats of instance i of a slot.
func _rec(v: IceVisuals, slot: int, i: int) -> PackedFloat32Array:
	return v.instance_buffer(slot).slice(i * FLOATS, (i + 1) * FLOATS)


func _origin(r: PackedFloat32Array) -> Vector3:
	return Vector3(r[3], r[7], r[11])


func _axis(r: PackedFloat32Array, col: int) -> Vector3:
	return Vector3(r[col], r[4 + col], r[8 + col])


# --- the meshes ---


func test_triangle_counts_stay_in_the_limits() -> void:
	var near_b: int = LowPoly.triangle_count(IceMeshes.bergy(false))
	var far_b: int = LowPoly.triangle_count(IceMeshes.bergy(true))
	var near_g: int = LowPoly.triangle_count(IceMeshes.growler(false))
	var far_g: int = LowPoly.triangle_count(IceMeshes.growler(true))
	var brash: int = LowPoly.triangle_count(IceMeshes.brash())
	gut.p(
		(
			"triangles: bergy %d / %d, growler %d / %d, brash %d"
			% [near_b, far_b, near_g, far_g, brash]
		)
	)
	assert_lte(near_b, 200)
	assert_lte(far_b, 24)
	assert_lte(near_g, 80)
	assert_lte(far_g, 12)
	assert_gt(near_b, 100, "a near bergy bit has a real shape")
	assert_gt(near_g, 50)
	assert_gt(far_b, 12)
	assert_gt(far_g, 6)
	assert_gt(near_b, far_b)
	assert_gt(near_g, far_g)
	assert_gt(brash, 8)
	assert_lte(brash, 24)


func test_the_meshes_have_a_waterline_at_y_zero_and_unit_extent() -> void:
	for far: bool in [false, true]:
		for m: Mesh in [IceMeshes.bergy(far), IceMeshes.growler(far)]:
			var bb: AABB = m.get_aabb()
			assert_almost_eq(bb.position.y, -1.0, 0.001, "bottom at -1 (the draft)")
			assert_almost_eq(bb.end.y, 1.0, 0.001, "top at +1 (the freeboard)")
			assert_lte(bb.size.x, 2.2)
			assert_lte(bb.size.z, 2.2)


func test_there_are_six_bergy_four_growler_and_four_brash_variants() -> void:
	assert_eq(IceMeshes.variant_count(IcePiece.Kind.BERGY), 6)
	assert_eq(IceMeshes.variant_count(IcePiece.Kind.GROWLER), 4)
	assert_eq(IceMeshes.variant_count(IcePiece.Kind.BRASH), 4)
	for k: int in 3:
		var n: int = IceMeshes.variant_count(k as IcePiece.Kind)
		assert_eq(n, IcePiece.VARIANTS[k], "IcePiece draws as many variants as there are shapes")
		var rows: Dictionary = {}
		var t: PackedVector4Array = IceMeshes.shape_table(k as IcePiece.Kind)
		assert_eq(
			t.size(), IceMeshes.TABLE_ROWS * 2, "two vec4 per variant, padded to the shader's table"
		)
		for v: int in n:
			rows[[t[v], t[IceMeshes.TABLE_ROWS + v]]] = true
		assert_eq(rows.size(), n, "every variant of kind %d is its own shape" % k)


func test_the_shader_loads_and_every_material_carries_the_tables() -> void:
	for k: int in 3:
		var m: ShaderMaterial = IceMeshes.material(k as IcePiece.Kind)
		assert_not_null(m.shader)
		assert_eq(
			(m.get_shader_parameter("shape_a") as PackedVector4Array).size(), IceMeshes.TABLE_ROWS
		)
		assert_eq(
			(m.get_shader_parameter("shape_b") as PackedVector4Array).size(), IceMeshes.TABLE_ROWS
		)


func test_growlers_are_lumpy_domes_not_discs_and_the_bergy_tops_are_stepped() -> void:
	var rings: Array[Vector3] = IceMeshes.GROWLER_NEAR_RINGS
	assert_lte(
		rings[rings.size() - 1].y, 0.6, "the dome closes to a small top: no flat top, no rim"
	)
	assert_lt(rings[0].y, 0.7, "under the water it narrows: the waterline is met at an angle")
	var a: Array[Vector4] = IceMeshes.GROWLER_A
	var b: Array[Vector4] = IceMeshes.GROWLER_B
	for v: int in 4:
		assert_gt(
			maxf(absf(b[v].z), absf(b[v].w)), 0.05, "variant %d: the high point is off centre" % v
		)
		assert_gt(a[v].y, 0.1, "variant %d: an uneven outline" % v)
	var c: PackedVector4Array = IceMeshes.shape_c_table(IcePiece.Kind.BERGY)
	assert_eq(c.size(), IceMeshes.TABLE_ROWS)
	var steps: Dictionary = {}
	for v: int in IceMeshes.TABLE_ROWS:
		steps[c[v].y] = true
		assert_gt(c[v].x, 0.0, "bergy variant %d has uneven heights" % v)
	assert_gt(steps.size(), 3, "the bergy bits' steps differ")
	assert_eq(
		(
			(
				IceMeshes.material(IcePiece.Kind.GROWLER).get_shader_parameter("shape_c")
				as PackedVector4Array
			)
			. size()
		),
		IceMeshes.TABLE_ROWS
	)


func test_brash_stays_small_and_low_unlike_a_growler() -> void:
	var cfg := IceConfig.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	assert_lte(cfg.brash_diam_m.y, 2.2 + 1e-5, "brash is harmless and must not look like a growler")
	assert_lt(cfg.brash_diam_m.y, cfg.growler_diam_m.x * 1.5)
	for i: int in 30:
		var p: IcePiece = IcePiece.make(IcePiece.Kind.BRASH, cfg, rng, Vector2.ZERO)
		assert_lte(p.freeboard0_m, 0.3 + 1e-6)
		assert_between(p.diam0_m, cfg.brash_diam_m.x, cfg.brash_diam_m.y)


# --- the instances ---


func test_at_most_five_multimesh_instances_and_shadows_only_from_near_bergy_bits() -> void:
	var v: IceVisuals = _vis(_field())
	var n: int = 0
	for c: Node in v.get_children():
		if c is MultiMeshInstance3D:
			n += 1
	assert_eq(n, 5)
	for slot: int in IceVisuals.SLOT_COUNT:
		var shadows: int = v.mmi(slot).cast_shadow
		if slot == IceVisuals.Slot.BERGY_NEAR:
			assert_ne(shadows, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		else:
			assert_eq(shadows, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "slot %d" % slot)


func test_instances_go_to_the_lod_and_cull_distance_of_their_kind() -> void:
	var f: IceField = _field()
	_piece(f, IcePiece.Kind.BERGY, Vector2(100.0, 0.0))  # near
	_piece(f, IcePiece.Kind.BERGY, Vector2(400.0, 0.0))  # far
	_piece(f, IcePiece.Kind.BERGY, Vector2(3100.0, 0.0))  # culled (3000 m)
	_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 100.0), 3.0, 0.4)  # near
	_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 400.0), 3.0, 0.4)  # far
	_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 1000.0), 3.0, 0.4)  # culled (900 m)
	_piece(f, IcePiece.Kind.BRASH, Vector2(-100.0, 0.0), 1.0, 0.2)
	_piece(f, IcePiece.Kind.BRASH, Vector2(-700.0, 0.0), 1.0, 0.2)  # culled (600 m)
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_NEAR), 1)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_FAR), 1)
	assert_eq(v.drawn(IceVisuals.Slot.GROWLER_NEAR), 1)
	assert_eq(v.drawn(IceVisuals.Slot.GROWLER_FAR), 1)
	assert_eq(v.drawn(IceVisuals.Slot.BRASH), 1)
	for slot: int in IceVisuals.SLOT_COUNT:
		var mm: MultiMesh = v.mmi(slot).multimesh
		assert_eq(mm.visible_instance_count, v.drawn(slot), "slot %d visible_instance_count" % slot)
		assert_gte(mm.instance_count, v.drawn(slot))
		assert_eq(
			mm.buffer.size(), mm.instance_count * FLOATS, "one bulk buffer of the whole table"
		)
	assert_eq(v.drawn_total(), 5)


func test_the_lod_follows_the_camera_not_the_boat() -> void:
	var f: IceField = _field()
	_piece(f, IcePiece.Kind.BERGY, Vector2(0.0, 0.0))
	var v: IceVisuals = _vis(f)
	v.update(Vector3(100.0, 5.0, 0.0), DT)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_NEAR), 1)
	v.update(Vector3(300.0, 5.0, 0.0), DT)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_NEAR), 0)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_FAR), 1)
	v.update(Vector3(3500.0, 5.0, 0.0), DT)
	assert_eq(v.drawn_total(), 0)


func test_a_bergy_bit_that_melts_into_a_growler_changes_slot_and_wraps_its_variant() -> void:
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(50.0, 0.0))
	p.variant = 5
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_NEAR), 1)
	p.kind = IcePiece.Kind.GROWLER
	p.ice_kind = &"growler"
	v.update(Vector3.ZERO, DT)
	assert_eq(v.drawn(IceVisuals.Slot.BERGY_NEAR), 0)
	assert_eq(v.drawn(IceVisuals.Slot.GROWLER_NEAR), 1)
	var r: PackedFloat32Array = _rec(v, IceVisuals.Slot.GROWLER_NEAR, 0)
	assert_lt(int(r[12]), IceMeshes.variant_count(IcePiece.Kind.GROWLER), "variant 5 -> 1")


func test_brash_only_when_contact_is_off() -> void:
	var f: IceField = _field(false)
	_piece(f, IcePiece.Kind.BERGY, Vector2(60.0, 0.0))
	_piece(f, IcePiece.Kind.GROWLER, Vector2(0.0, 60.0), 3.0, 0.4)
	_piece(f, IcePiece.Kind.BRASH, Vector2(-60.0, 0.0), 1.0, 0.2)
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	assert_eq(v.drawn(IceVisuals.Slot.BRASH), 1)
	assert_eq(v.drawn_total(), 1, "no bergy bit or growler without contact_on")
	f.contact_on = true
	v.update(Vector3.ZERO, DT)
	assert_eq(v.drawn_total(), 3)


func test_an_empty_field_draws_nothing() -> void:
	var f: IceField = _field()
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	assert_eq(v.drawn_total(), 0)
	for slot: int in IceVisuals.SLOT_COUNT:
		assert_eq(v.mmi(slot).multimesh.visible_instance_count, 0)
		assert_false(v.mmi(slot).visible, "slot %d hidden" % slot)
	var none := IceVisuals.new()
	add_child_autofree(none)
	none.update(Vector3.ZERO, DT)  # no field set: nothing, no error
	assert_eq(none.drawn_total(), 0)


# --- the buffer ---


func test_the_buffer_holds_piece_pos_the_heading_and_the_wave_height() -> void:
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(40.0, -30.0), 10.0, 3.0)
	p.vel = Vector2(0.4, 0.1)
	p.tgt = p.vel  # a steady drift: the line is straight
	p.yaw_rate = 0.02
	p.stamp = f.sim_time() - 3.0  # last stepped 3 s ago: drawn carried on from there
	Waves.tide_m = 0.8
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	var r: PackedFloat32Array = _rec(v, IceVisuals.Slot.BERGY_NEAR, 0)
	var at: Vector2 = f.piece_pos(p)
	assert_almost_eq(at.x, 40.0 + 0.4 * 3.0, 1e-4)
	assert_almost_eq(_origin(r).x, at.x, 1e-3)
	assert_almost_eq(_origin(r).z, at.y, 1e-3)
	assert_almost_eq(
		_origin(r).y, Waves.height(at), 1e-6, "flat water: the waterline at the surface"
	)
	var hd: float = p.heading + p.yaw_rate * 3.0
	var fwd: Vector3 = _axis(r, 2).normalized()
	assert_almost_eq(fwd.x, sin(hd), 1e-4, "heading carried on by the yaw rate")
	assert_almost_eq(fwd.z, -cos(hd), 1e-4)
	assert_almost_eq(_axis(r, 1).normalized().y, 1.0, 1e-4, "flat water: upright")
	assert_almost_eq(_axis(r, 0).length(), p.diam_m * 0.5, 1e-3, "scaled to the waterline radius")
	assert_almost_eq(r[13], p.freeboard_m / (p.diam_m * 0.5), 1e-4)
	assert_almost_eq(r[14], p.draft_m / (p.diam_m * 0.5), 1e-4)
	assert_almost_eq(r[15], 1.0, 1e-4, "not fading")
	Waves.tide_m = 0.0


func test_the_piece_leans_with_the_wave_normal_less_when_big() -> void:
	Waves.sea_scale = 2.0
	Waves.time = 12.0
	var f: IceField = _field()
	var small: IcePiece = _piece(f, IcePiece.Kind.GROWLER, Vector2(20.0, 5.0), 2.0, 0.3)
	var big: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(-20.0, 5.0), 14.0, 4.0)
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	var tilts: Array[float] = []
	for s: Array in [[IceVisuals.Slot.GROWLER_NEAR, small], [IceVisuals.Slot.BERGY_NEAR, big]]:
		var p: IcePiece = s[1]
		var r: PackedFloat32Array = _rec(v, s[0], 0)
		var n: Vector3 = Waves.normal(p.pos)
		var k: float = 1.0 / (1.0 + p.diam_m / 5.0)
		var want := Vector3(n.x * k, n.y, n.z * k).normalized()
		var up: Vector3 = _axis(r, 1).normalized()
		assert_almost_eq(up.x, want.x, LEAN_TOL)
		assert_almost_eq(up.z, want.z, LEAN_TOL)
		var wy: float = Waves.height(p.pos)
		assert_between(
			_origin(r).y,
			wy - p.freeboard_m - 0.3 - SEA_TOL_M,
			wy + 0.5 * p.draft_m + SEA_TOL_M,
			"the waterline near the surface"
		)
		tilts.append(acos(clampf(up.y, -1.0, 1.0)))
		# a proper rotation: the three axes stay at right angles
		assert_almost_eq(_axis(r, 0).normalized().dot(up), 0.0, 1e-4)
		assert_almost_eq(_axis(r, 2).normalized().dot(up), 0.0, 1e-4)
	assert_gt(tilts[0], 0.01, "the sea is up")
	assert_lt(tilts[1], tilts[0], "the big bergy bit leans less than the growler")


func test_the_bob_never_floats_above_the_water_or_sinks_through_it() -> void:
	Waves.sea_scale = 2.0
	var f: IceField = _field()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i: int in 24:
		var k: IcePiece.Kind = IcePiece.Kind.BERGY if i % 2 == 0 else IcePiece.Kind.GROWLER
		var diam: float = rng.randf_range(2.0, 14.0)
		var at := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		_piece(f, k, at, diam, 2.0 + diam * 0.1 if k == IcePiece.Kind.BERGY else diam * 0.1)
	var v: IceVisuals = _vis(f)
	var bergy_top: float = INF
	var growler_top: float = INF
	var worst_below: float = INF
	for frame: int in 40:
		Waves.time = 5.0 + float(frame) * 0.4
		v.update(Vector3.ZERO, DT)
		for slot: int in [IceVisuals.Slot.BERGY_NEAR, IceVisuals.Slot.GROWLER_NEAR]:
			for i: int in v.drawn(slot):
				var r: PackedFloat32Array = _rec(v, slot, i)
				var o: Vector3 = _origin(r)
				var up: Vector3 = _axis(r, 1).normalized()
				var r_m: float = _axis(r, 0).length()
				var top: Vector3 = o + up * (r[13] * r_m)
				var bottom: Vector3 = o - up * (r[14] * r_m)
				var w: float = Waves.height(Vector2(o.x, o.z))
				if slot == IceVisuals.Slot.BERGY_NEAR:
					bergy_top = minf(bergy_top, top.y - w)
				else:
					growler_top = minf(growler_top, top.y - w)
				worst_below = minf(worst_below, w - bottom.y)
	assert_gt(bergy_top, 0.0, "a bergy bit's top always stands out of the water")
	assert_gt(
		growler_top, -(IceVisuals.WASH_M + SEA_TOL_M), "a crest washes a growler by at most WASH_M"
	)
	assert_gt(worst_below, 0.0, "the bottom is never above the surface")
	gut.p(
		(
			"margins: bergy top %.2f, growler top %.2f, bottom %.2f m"
			% [bergy_top, growler_top, worst_below]
		)
	)


## Issue #118: in the biggest sea (a hurricane's 100 ft, sea floor out of the way) a piece still
## stands out of the water or is washed by at most WASH_M, never floats above it or sinks through,
## and its bob stays inside the waves' own range.
func test_in_the_biggest_sea_ice_floats_with_the_water_and_is_washed_not_lost() -> void:
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(1234 + Game.RNG_WEATHER)
	Waves.start_swell(w, 1)
	w.locked = true
	w.set_kind_now(&"hurricane", 90.0)
	Waves.sea_scale = Swell.wind_sea_scale(w.target.wind_kn)
	Waves.update_swell(0.0, w)
	var f: IceField = _field()
	var rng := RandomNumberGenerator.new()
	rng.seed = 18
	for i: int in 24:
		var k: IcePiece.Kind = IcePiece.Kind.BERGY if i % 2 == 0 else IcePiece.Kind.GROWLER
		var diam: float = rng.randf_range(2.0, 14.0)
		var at := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		_piece(f, k, at, diam, 2.0 + diam * 0.1 if k == IcePiece.Kind.BERGY else diam * 0.1)
	var v: IceVisuals = _vis(f)
	var bergy_top: float = INF
	var growler_top: float = INF
	var worst_below: float = INF
	var lo: float = INF
	var hi: float = -INF
	for frame: int in 120:
		Waves.time = 5.0 + float(frame) * 1.5
		v.update(Vector3.ZERO, DT)
		for slot: int in [IceVisuals.Slot.BERGY_NEAR, IceVisuals.Slot.GROWLER_NEAR]:
			for i: int in v.drawn(slot):
				var r: PackedFloat32Array = _rec(v, slot, i)
				var o: Vector3 = _origin(r)
				var up: Vector3 = _axis(r, 1).normalized()
				var r_m: float = _axis(r, 0).length()
				var top: Vector3 = o + up * (r[13] * r_m)
				var bottom: Vector3 = o - up * (r[14] * r_m)
				var wy: float = Waves.height(Vector2(o.x, o.z))
				if slot == IceVisuals.Slot.BERGY_NEAR:
					bergy_top = minf(bergy_top, top.y - wy)
				else:
					growler_top = minf(growler_top, top.y - wy)
				worst_below = minf(worst_below, wy - bottom.y)
				lo = minf(lo, o.y)
				hi = maxf(hi, o.y)
	assert_gt(v.drawn(IceVisuals.Slot.BERGY_NEAR), 0)
	assert_gt(v.drawn(IceVisuals.Slot.GROWLER_NEAR), 0)
	var washed: float = -(IceVisuals.WASH_M + BIG_SEA_TOL_M)
	assert_gt(bergy_top, washed, "a bergy bit is washed by at most WASH_M")
	assert_gt(growler_top, washed, "a growler is washed, not lost")
	assert_gt(worst_below, -BIG_SEA_TOL_M, "the bottom is never above the surface")
	assert_between(lo, -17.0, 0.0, "the troughs of a 30 m sea")
	assert_between(hi, 0.0, 17.0, "and its crests bound the bob")
	gut.p(
		(
			"big sea: bergy top %.2f growler top %.2f bottom %.2f, y %.1f..%.1f"
			% [bergy_top, growler_top, worst_below, lo, hi]
		)
	)
	Waves.stop_swell()


func test_far_from_the_camera_ice_rides_the_long_waves_alone() -> void:
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(1234 + Game.RNG_WEATHER)
	Waves.start_swell(w, 1)
	w.locked = true
	w.set_kind_now(&"stormy", 90.0)
	Waves.update_swell(0.0, w)
	Waves.view_centre = Vector2(5000.0, 5000.0)
	var f: IceField = _field()
	_piece(f, IcePiece.Kind.BERGY, Vector2(40.0, 30.0), 10.0, 3.0)
	var v: IceVisuals = _vis(f)
	Waves.time = 77.0
	v.update(Vector3.ZERO, DT)
	var r: PackedFloat32Array = _rec(v, IceVisuals.Slot.BERGY_NEAR, 0)
	assert_almost_eq(r[7], Waves.swell_height(Vector2(r[3], r[11])), 1e-3, "on the long waves")
	assert_almost_eq(_axis(r, 1).normalized().y, 1.0, 1e-3, "and level")
	Waves.view_centre = Vector2.INF
	Waves.stop_swell()


func test_a_low_growler_is_washed_over_by_crests_in_chop() -> void:
	Waves.sea_scale = 1.75  # 18 kn
	var f: IceField = _field()
	_piece(f, IcePiece.Kind.GROWLER, Vector2(30.0, 10.0), 2.0, 0.12)
	var v: IceVisuals = _vis(f)
	var washed: int = 0
	for frame: int in 240:
		Waves.time = 1.0 + float(frame) * 0.1
		v.update(Vector3.ZERO, DT)
		var r: PackedFloat32Array = _rec(v, IceVisuals.Slot.GROWLER_NEAR, 0)
		var up: Vector3 = _axis(r, 1).normalized()
		var top: float = r[7] + up.y * r[13] * _axis(r, 0).length()
		if top < Waves.height(Vector2(r[3], r[11])) - 0.02:
			washed += 1
	assert_gt(washed, 10, "the water stands over its top in some frames")
	assert_lt(washed, 200, "and not always")


func test_damping_zero_follows_every_wave_and_damping_one_less() -> void:
	Waves.sea_scale = 2.0
	var spread: Array[float] = []
	for zeta: float in [0.0, 1.0]:
		var cfg: IceConfig = _cfg.duplicate() as IceConfig
		cfg.heave_damping = zeta
		var f: IceField = _field()
		f.config = cfg
		var p: IcePiece = _piece(f, IcePiece.Kind.GROWLER, Vector2(30.0, 10.0), 3.0, 0.4)
		var v: IceVisuals = _vis(f)
		var lo: float = INF
		var hi: float = -INF
		for frame: int in 200:
			Waves.time = 1.0 + float(frame) * 0.1
			v.update(Vector3.ZERO, DT)
			var y: float = _origin(_rec(v, IceVisuals.Slot.GROWLER_NEAR, 0)).y
			lo = minf(lo, y)
			hi = maxf(hi, y)
		spread.append(hi - lo)
		assert_not_null(p)
	assert_lt(spread[1], spread[0] * 0.9, "damped: it heaves less than the sea")


func test_near_pieces_bob_every_frame_and_far_ones_round_robin() -> void:
	Waves.sea_scale = 2.0
	var f: IceField = _field()
	var near: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(60.0, 0.0), 10.0, 3.0)
	var far: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(500.0, 0.0), 10.0, 3.0)
	var v: IceVisuals = _vis(f)
	var every: int = _cfg.bob_far_every
	var near_y: Array[float] = []
	var far_y: Array[float] = []
	for frame: int in every * 3:
		Waves.time = 2.0 + float(frame) * 0.35
		v.update(Vector3.ZERO, DT)
		near_y.append(_origin(_rec(v, IceVisuals.Slot.BERGY_NEAR, 0)).y)
		far_y.append(_origin(_rec(v, IceVisuals.Slot.BERGY_FAR, 0)).y)
	var near_changes: int = 0
	var far_changes: int = 0
	for i: int in range(1, near_y.size()):
		if not is_equal_approx(near_y[i], near_y[i - 1]):
			near_changes += 1
		if not is_equal_approx(far_y[i], far_y[i - 1]):
			far_changes += 1
	assert_gte(near_changes, near_y.size() - 3, "near: every frame")
	assert_between(far_changes, 2, 4, "far: once per %d frames over %d frames" % [every, every * 3])
	assert_not_null(near)
	assert_not_null(far)


func test_nothing_snaps_when_a_far_piece_steps() -> void:
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.GROWLER, Vector2(500.0, 0.0), 3.0, 0.4)
	p.vel = Vector2(0.3, 0.0)
	p.tgt = p.vel  # a steady drift: the line is straight
	var v: IceVisuals = _vis(f, Vector3(0.0, 4.0, 0.0))
	var xs: Array[float] = []
	for i: int in 16:
		v.update(Vector3(0.0, 4.0, 0.0), DT)
		xs.append(_origin(_rec(v, IceVisuals.Slot.GROWLER_FAR, 0)).x)
	# The piece steps: its position jumps 1.2 m (its velocity changed), the stamp moves on.
	p.pos += Vector2(1.2, 0.0)
	p.stamp += 1.0
	var before: float = xs[xs.size() - 1]
	var largest: float = 0.0
	for i: int in 240:
		v.update(Vector3(0.0, 4.0, 0.0), DT)
		var x: float = _origin(_rec(v, IceVisuals.Slot.GROWLER_FAR, 0)).x
		largest = maxf(largest, absf(x - before))
		xs.append(x)
		before = x
	assert_lt(largest, 0.35, "no single frame moves it more than 0.35 m (a 1.2 m step is absorbed)")
	var want: float = f.piece_pos(p).x
	assert_almost_eq(xs[xs.size() - 1], want, 0.05, "and it ends where it really is")


func test_a_fading_piece_sinks_half_a_metre_and_fades_over_fade_s() -> void:
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(50.0, 0.0), 6.0, 2.0)
	p.life_s = 1000.0
	var v: IceVisuals = _vis(f)
	var checks: Array = [
		[200.0, 1.0, 0.0], [_cfg.fade_s, 1.0, 0.0], [_cfg.fade_s * 0.5, 0.5, 0.25], [0.0, 0.0, 0.5]
	]
	for c: Array in checks:
		p.age_s = p.life_s - float(c[0]) * p.melt_rate
		v.update(Vector3.ZERO, DT)
		var r: PackedFloat32Array = _rec(v, IceVisuals.Slot.BERGY_NEAR, 0)
		assert_almost_eq(r[15], float(c[1]), 1e-3, "alpha with %.0f s left" % c[0])
		assert_almost_eq(Waves.height(Vector2(50.0, 0.0)) - _origin(r).y, float(c[2]), 1e-3, "sink")
	p.age_s = p.life_s + 10.0  # past its life, not yet removed by the field: nothing negative
	v.update(Vector3.ZERO, DT)
	assert_between(_rec(v, IceVisuals.Slot.BERGY_NEAR, 0)[15], 0.0, 1.0)


func test_the_custom_aabb_covers_every_drawn_instance() -> void:
	var f: IceField = _field()
	_piece(f, IcePiece.Kind.BERGY, Vector2(100.0, -80.0))
	_piece(f, IcePiece.Kind.BERGY, Vector2(-900.0, 1200.0))
	_piece(f, IcePiece.Kind.GROWLER, Vector2(300.0, 300.0), 3.0, 0.4)
	_piece(f, IcePiece.Kind.BRASH, Vector2(-200.0, 100.0), 1.0, 0.2)
	var v: IceVisuals = _vis(f, Vector3(0.0, 5.0, 0.0))
	v.update(Vector3(0.0, 5.0, 0.0), DT)
	for slot: int in IceVisuals.SLOT_COUNT:
		var mm: MultiMesh = v.mmi(slot).multimesh
		for i: int in v.drawn(slot):
			var o: Vector3 = _origin(_rec(v, slot, i))
			assert_true(
				mm.custom_aabb.has_point(o), "slot %d instance %d inside the AABB" % [slot, i]
			)


func test_a_second_update_with_the_same_field_allocates_no_new_buffer() -> void:
	var f: IceField = _field()
	for i: int in 30:
		_piece(f, IcePiece.Kind.GROWLER, Vector2(float(i) * 7.0, 20.0), 3.0, 0.4)
	var v: IceVisuals = _vis(f)
	v.update(Vector3.ZERO, DT)
	var cap: int = v.mmi(IceVisuals.Slot.GROWLER_NEAR).multimesh.instance_count
	for i: int in 20:
		v.update(Vector3.ZERO, DT)
	assert_eq(v.mmi(IceVisuals.Slot.GROWLER_NEAR).multimesh.instance_count, cap, "capacity stays")
	assert_eq(v.drawn(IceVisuals.Slot.GROWLER_NEAR), 30)


func test_a_culled_piece_is_drawn_where_it_is_when_the_view_turns_back() -> void:
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.GROWLER, Vector2(400.0, 0.0), 3.0, 0.4)
	p.vel = Vector2(0.4, 0.0)
	p.tgt = p.vel  # a steady drift: the line is straight
	var v: IceVisuals = _vis(f)
	var cam := Vector3(0.0, 4.0, 0.0)
	var fwd := Vector3(1.0, 0.0, 0.0)
	v.update(cam, DT, fwd)
	assert_eq(v.drawn(IceVisuals.Slot.GROWLER_FAR), 1)
	# The camera turns away: the piece is behind it for 20 s of sim time, and drifts on.
	for i: int in 29:  # so that the frame back is not a round-robin frame
		v.update(cam, DT, -fwd)
	assert_eq(v.drawn_total(), 0, "behind the camera")
	p.pos += Vector2(8.0, 0.0)  # 20 s at 0.4 m/s, stepped by the field meanwhile
	p.stamp = f.sim_time()
	v.update(cam, DT, fwd)
	var o: Vector3 = _origin(_rec(v, IceVisuals.Slot.GROWLER_FAR, 0))
	assert_almost_eq(o.x, f.piece_pos(p).x, 0.01, "its first frame back is where it is")
	for i: int in 20:
		v.update(cam, DT, fwd)
	assert_almost_eq(_origin(_rec(v, IceVisuals.Slot.GROWLER_FAR, 0)).x, f.piece_pos(p).x, 0.05)


# --- the sea query ---


func _surface_tol() -> Array[float]:
	## The horizontal orbit left out moves the point by at most the sum of the wave amplitudes (a
	## wave's orbit is capped at its amplitude); the height changes by at most the largest slope
	## times that, the slope by the largest curvature times that (shelter and shallow water only
	## make these smaller).
	var amp: float = 0.0
	var slope: float = 0.0
	var curv: float = 0.0
	for c: Vector4 in Waves.components_now():
		if c.z > 0.0 and c.w > 0.0:
			var k: float = TAU / c.w
			amp += c.z
			slope += c.z * k
			curv += c.z * k * k
	return [slope * amp + 0.002, curv * amp + 0.002]


func test_surface_at_matches_height_and_normal_in_shallow_and_deep_water_with_shelter() -> void:
	var worst_shallow_gap: float = 0.0
	for scale: float in [1.0, 2.0]:
		Waves.sea_scale = scale
		for shelter: float in [1.0, 0.5]:
			Waves.shelter_fn = func(_p: Vector2) -> float: return shelter
			for depth: float in [6.0, 50.0]:
				Seabed.depth_override = func(_p: Vector2) -> float: return depth
				Waves.time = 3.0
				Waves.surface_prepare()
				var tol: Array[float] = _surface_tol()
				for i: int in 12:
					var p := Vector2(float(i) * 13.7, float(i) * -9.1)
					var s: Vector4 = Waves.surface_at(p)
					var h: float = Waves.height(p)
					var n: Vector3 = Waves.normal(p)
					var what: String = (
						"scale %.0f shelter %.1f depth %.0f point %d" % [scale, shelter, depth, i]
					)
					assert_almost_eq(s.x, h, tol[0], "height: " + what)
					assert_almost_eq(s.w, s.x, 1e-9, "no response: both heights are the same")
					assert_almost_eq(s.y, -n.x / n.y, tol[1], "slope x: " + what)
					assert_almost_eq(s.z, -n.z / n.y, tol[1], "slope z: " + what)
					if depth < 10.0:
						Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
						worst_shallow_gap = maxf(worst_shallow_gap, absf(Waves.height(p) - h))
						Seabed.depth_override = func(_p: Vector2) -> float: return depth
	Waves.shelter_fn = Callable()
	assert_gt(worst_shallow_gap, 0.05, "the test would notice a missing shallow-water factor")
	gut.p("shallow vs deep sea differ by up to %.2f m in this test" % worst_shallow_gap)


func test_surface_at_scales_each_wave_by_its_response_and_adds_the_tide() -> void:
	Waves.sea_scale = 1.5
	Waves.tide_m = 1.25
	Waves.time = 2.0
	Waves.surface_prepare()
	var om: PackedFloat64Array = Waves.surface_omegas()
	assert_eq(om.size(), Waves.components_now().size())
	var none := PackedFloat64Array()
	none.resize(om.size() * 2)
	var p := Vector2(10.0, 20.0)
	var s: Vector4 = Waves.surface_at(p, none)
	assert_almost_eq(s.x, 1.25, 1e-9, "all waves off: the tide only")
	assert_almost_eq(s.w, Waves.surface_at(p).x, 1e-9, "the full height is unchanged")
	Waves.tide_m = 0.0


func test_surface_at_prepares_again_when_the_wave_clock_has_moved() -> void:
	Waves.sea_scale = 1.5
	var p := Vector2(31.0, -17.0)
	Waves.time = 3.0
	Waves.surface_prepare()
	var before: Vector4 = Waves.surface_at(p)
	Waves.time = 8.4  # no surface_prepare(): the stored phases are of t = 3.0
	var moved: Vector4 = Waves.surface_at(p)
	Waves.surface_prepare()
	var fresh: Vector4 = Waves.surface_at(p)
	assert_ne(before, fresh, "the sea moved between the two times")
	assert_eq(moved, fresh, "a stale prepare is renewed, not used")


func test_surface_at_in_is_surface_at_with_the_lookups_given() -> void:
	Waves.sea_scale = 1.5
	Waves.shelter_fn = func(_p: Vector2) -> float: return 0.7
	Seabed.depth_override = func(_p: Vector2) -> float: return 7.0
	Waves.time = 4.0
	Waves.surface_prepare()
	var om: PackedFloat64Array = Waves.surface_omegas()
	var resp := PackedFloat64Array()
	resp.resize(om.size() * 2)
	for i: int in om.size():
		resp[i] = 0.6
		resp[om.size() + i] = -0.2
	for i: int in 6:
		var p := Vector2(float(i) * 21.0, float(i) * -5.5)
		assert_eq(Waves.surface_at_in(p, 0.7, 7.0), Waves.surface_at(p), "no response")
		assert_eq(Waves.surface_at_in(p, 0.7, 7.0, resp), Waves.surface_at(p, resp), "response")
	assert_ne(Waves.surface_at_in(Vector2(5.0, 5.0), 0.2, 7.0), Waves.surface_at(Vector2(5.0, 5.0)))
	Waves.shelter_fn = Callable()


func test_shelter_and_depth_are_read_again_after_5_m_or_a_second_not_every_frame() -> void:
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.GROWLER, Vector2(30.0, 40.0), 4.0, 0.4)
	var reads: Array[int] = [0, 0]
	Waves.shelter_fn = func(_q: Vector2) -> float:
		reads[0] += 1
		return 1.0
	Seabed.depth_override = func(_q: Vector2) -> float:
		reads[1] += 1
		return 50.0
	var v: IceVisuals = _vis(f)
	for i: int in 10:  # half a second of frames, the piece still
		v.update(Vector3.ZERO, 0.05)
	assert_eq(reads, [1, 1], "one reading of each for ten frames")
	p.pos += Vector2(3.0, 0.0)  # under 5 m
	for i: int in 4:
		v.update(Vector3.ZERO, 0.05)
	assert_eq(reads, [1, 1], "a move of 3 m does not ask again")
	p.pos += Vector2(3.0, 0.0)  # 6 m from where it was read
	v.update(Vector3.ZERO, 0.05)
	assert_eq(reads, [2, 2], "a move of 6 m does")
	for i: int in 20:  # a second of frames
		v.update(Vector3.ZERO, 0.05)
	assert_gte(reads[0], 3, "after a second it does, still")
	assert_lte(reads[0], 4, "and not every frame")
	Waves.shelter_fn = Callable()


func test_a_cached_heave_response_gives_what_a_fresh_one_does_until_the_draft_changes() -> void:
	Waves.sea_scale = 2.0
	var f: IceField = _field()
	var p: IcePiece = _piece(f, IcePiece.Kind.BERGY, Vector2(20.0, 15.0), 9.0, 3.0)
	var v: IceVisuals = _vis(f)
	Waves.time = 6.0
	v.update(Vector3.ZERO, DT)
	var first: PackedFloat32Array = _rec(v, IceVisuals.Slot.BERGY_NEAR, 0)
	Waves.time = 6.5
	v.update(Vector3.ZERO, DT)  # cached response, new waves
	var cached: PackedFloat32Array = _rec(v, IceVisuals.Slot.BERGY_NEAR, 0)
	p.vis_gen = -1  # forget what the piece kept: everything is worked out anew
	p.vis_sok = false
	var fresh: IceVisuals = _vis(f)
	fresh.update(Vector3.ZERO, DT)
	assert_eq(_rec(fresh, IceVisuals.Slot.BERGY_NEAR, 0), cached, "the same as with no cache")
	assert_ne(first, cached, "the sea moved")
	p.diam0_m = 3.0  # a smaller piece: another draft, another response
	p.set_scale(1.0)
	v.update(Vector3.ZERO, DT)
	var smaller: PackedFloat32Array = _rec(v, IceVisuals.Slot.BERGY_NEAR, 0)
	p.vis_gen = -1
	p.vis_sok = false
	var fresh2: IceVisuals = _vis(f)
	fresh2.update(Vector3.ZERO, DT)
	assert_eq(_rec(fresh2, IceVisuals.Slot.BERGY_NEAR, 0), smaller, "a new draft is answered anew")


# --- the glacier ---


func test_the_glacier_is_a_calving_source_in_the_northern_sound() -> void:
	var real: RegionData = load(RegionIndex.path_for(NORTH_ID)) as RegionData
	var src: Array[IslandData] = IceField.sources(real)
	assert_eq(src.size(), 1)
	assert_almost_eq(src[0].calving, 1.0, 1e-9)
	assert_eq(src[0].type, IslandData.Type.FJORD)


func test_the_old_decorative_ice_is_gone_from_the_fjord_builder() -> void:
	for path: String in ["res://world/island/fjord_builder.gd", "res://world/island/shapes.gd"]:
		var src: String = FileAccess.get_file_as_string(path)
		assert_false(src.contains("_add_ice"), path)
		assert_false(src.contains("ICE_CHUNKS"), path)
		assert_false(src.contains("ICE_FAR_M"), path)
		assert_false(src.contains("ICE_FIELD_M"), path)
	assert_false(
		FileAccess.get_file_as_string("res://world/island/island.gd").contains("func add_floating")
	)


func test_visuals_read_neither_time_nor_ticks() -> void:
	for path: String in ["res://world/ice/ice_visuals.gd", "res://world/ice/ice_meshes.gd"]:
		var src: String = FileAccess.get_file_as_string(path)
		assert_false(src.contains("Time."), path)
		assert_false(src.contains("get_ticks"), path)
