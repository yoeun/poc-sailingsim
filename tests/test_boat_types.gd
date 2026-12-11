extends GutTest
## Issue #110: boat types. The index and lookups, the Sloop 32's numbers (unchanged from before
## the move: hull mesh, contact outline), saves without a type id, and a test-only type scaled
## 0.8x that builds, sails, touches and lights without errors.

const WORLD_SCENE: String = "res://world/world.tscn"
const KN: float = 0.514444
const SCALE: float = 0.8
const BOAT_LENGTHS: Array[StringName] = [
	&"lwl_m",
	&"loa_m",
	&"beam_m",
	&"draft_m",
	&"main_ce_height_m",
	&"main_ce_drop_per_reef_m",
	&"jib_ce_height_m",
	&"main_ce_x_m",
	&"jib_ce_x_m",
	&"heel_arm_below_wl_m",
	&"sail_height_m",
	&"keel_x_m",
	&"rudder_x_m",
	&"windage_x_m",
	&"windage_z_m",
	&"main_luff_m",
	&"vis_bow_x_m",
	&"vis_side_y_m",
]
const BOAT_AREAS: Array[StringName] = [
	&"main_area_m2",
	&"jib_area_m2",
	&"keel_area_m2",
	&"rudder_area_m2",
	&"wetted_area_m2",
	&"crossflow_area_m2",
	&"windage_front_m2",
	&"windage_side_m2",
]
## Recorded on main before the move (#110); #111's sheer stripe and cove line add
## vertices on the same topsides (the AABB is unchanged).
const HULL_VERTS: int = 2190
const HULL_AABB := AABB(Vector3(-1.752963, -0.6214815, -4.9), Vector3(3.505926, 1.8414814, 9.75))

var _clock: Dictionary


func before_each() -> void:
	_clock = Clock.to_dict()


func after_each() -> void:
	Clock.from_dict(_clock)
	Seabed.depth_override = Callable()


func test_index_lists_the_sloop() -> void:
	assert_eq(BoatTypes.main().ids, [&"sloop32", &"daysailer26", &"cruiser40"] as Array[StringName])
	var t: BoatType = BoatTypes.get_type(&"sloop32")
	assert_not_null(t)
	assert_eq(t.id, &"sloop32")
	assert_eq(BoatTypes.default_type(), t)
	assert_eq(BoatTypes.get_type(&"no_such_boat"), t, "an unknown id gives the default")
	assert_eq(BoatTypes.all().size(), 3)
	assert_eq(tr(t.name_key), "Sloop 32")
	for r: Resource in [t.physics, t.motor, t.anchor, t.grounding, t.polar]:
		assert_not_null(r)


func test_sloop_particulars() -> void:
	var t: BoatType = BoatTypes.default_type()
	assert_eq(t.physics.loa_m, 9.75)
	assert_eq(t.physics.beam_m, 3.56)
	assert_eq(t.physics.draft_m, 1.70)
	assert_eq(t.berth_length_m(), 9.75)
	assert_eq(t.grounding.keel_draft, t.physics.draft_m)
	assert_eq(t.polar, Polars.table())
	assert_almost_eq(Polars.speed_kn(12.0, 90.0), 6.7, 1e-9)


## Recorded on main before the move (#110): the hull mesh and the contact outline.
func test_hull_and_outline_unchanged() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	HullMesh.build(root, BoatTypes.default_type())
	var hull := root.get_child(0) as MeshInstance3D
	var n: int = 0
	for sfc in hull.mesh.get_surface_count():
		n += (hull.mesh.surface_get_arrays(sfc)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	assert_eq(n, HULL_VERTS)
	var aabb: AABB = hull.mesh.get_aabb()
	assert_almost_eq(aabb.position, HULL_AABB.position, Vector3.ONE * 1e-5)
	assert_almost_eq(aabb.size, HULL_AABB.size, Vector3.ONE * 1e-5)
	var o: PackedVector2Array = BoatTypes.default_type().outline
	assert_eq(o.size(), 12)
	assert_eq(o[0], Vector2(4.87, 0.0))
	assert_eq(o[3], Vector2(0.0, 1.78))
	assert_eq(o[9], Vector2(0.0, -1.78))
	assert_eq(BoatTypes.default_type().bow_x, 4.87)


func test_save_without_type_loads_the_sloop() -> void:
	assert_eq(SaveGame.boat_type_id({}), &"sloop32")
	assert_eq(SaveGame.boat_type_id({"boat_type": ""}), &"sloop32")
	assert_eq(SaveGame.boat_type_id({"boat_type": "sloop32"}), &"sloop32")
	assert_eq(SaveGame.SAVE_VERSION, 4)  # #110: 2, #111: 3, #114: 4


func test_capture_saves_the_type() -> void:
	var w: Node = _add_world(null)
	var d: Dictionary = SaveGame.capture(w)
	assert_eq(d.get("boat_type"), "sloop32")


## A type 0.8x the Sloop 32 (test only): the boat builds from it, sails 60 s under auto-sail,
## its contact outline, lights and fittings follow the type, and nothing reports an error.
func test_scaled_type_builds_and_sails() -> void:
	var t: BoatType = scaled_type(BoatTypes.default_type(), SCALE)
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	var w: Node = _add_world(t)
	var boat: PlayerBoat = w.call("boat")
	assert_eq(boat.boat_type, t)
	assert_eq(boat.physics.cfg, t.physics)
	assert_eq(boat.physics.boat_type, t)
	assert_eq(boat.motor.cfg, t.motor)
	assert_eq(boat.anchor.cfg, t.anchor)
	assert_eq(BoatTypes.of(boat.nav_lights), t)
	# Hull and rig.
	var hull := boat.get_node(^"Hull") as MeshInstance3D
	var aabb: AABB = hull.mesh.get_aabb()
	assert_almost_eq(aabb.size.z, HULL_AABB.size.z * SCALE, 0.02, "hull length scaled")
	var mast := boat.find_child("Mast", true, false) as MeshInstance3D
	assert_almost_eq(mast.position.z, -0.9 * SCALE, 1e-4)
	# Contact outline and the masthead light.
	var hc: HullContact = w.get("hull_contact")
	assert_almost_eq(hc.outline[0].x, 4.87 * SCALE, 1e-4)
	assert_almost_eq(
		boat.nav_lights.lamp(&"anchor").position.y,
		14.2 * SCALE + NavLights.ANCHOR_ABOVE_MAST_M,
		1e-4,
		"anchor light on the scaled masthead"
	)
	assert_almost_eq(boat.props.bow_cleat().z, -4.5 * SCALE, 1e-4)
	# Sail 60 s on auto-sail toward a point 1 nm away on a beam reach.
	Wind.main.set_now(0.0, 12.0 * KN, 0.0)
	boat.physics.heading = PI * 0.5
	boat.snap_visual()
	if not boat.autopilot.enabled:
		boat.autopilot.toggle()
	var start: Vector2 = boat.physics.pos
	boat.autopilot.set_destination(start + Vector2(1852.0, 0.0), &"point", &"test")
	SimRunner.new(w).run_for(60.0)
	var p: BoatPhysics = boat.physics
	assert_gt(p.pos.distance_to(start), 60.0, "it sails")
	assert_false(is_nan(p.pos.x) or is_nan(p.heading), "no NaN")
	assert_lt(absf(rad_to_deg(p.heel)), 45.0)
	assert_eq(hc.outline, t.outline)


func _add_world(t: BoatType) -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	if t != null:
		(w.get_node(^"PlayerBoat") as PlayerBoat).setup(t, null)
	add_child_autofree(w)
	return w


## A copy of src scaled by k: lengths x k, areas x k^2, mass x k^3, inertias x k^5.
static func scaled_type(src: BoatType, k: float) -> BoatType:
	var t: BoatType = src.duplicate() as BoatType
	t.id = &"test_scaled"
	for prop: Dictionary in t.get_property_list():
		if not (int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var n: StringName = prop["name"]
		if n in [&"price", &"spreader_share", &"flare", &"rake"]:
			continue
		t.set(n, _scale_value(t.get(n), k))
	t.physics = _scaled_res(src.physics, k, BOAT_LENGTHS, BOAT_AREAS) as BoatConfig
	t.physics.mass_kg = src.physics.mass_kg * k * k * k
	t.physics.yaw_inertia = src.physics.yaw_inertia * pow(k, 5.0)
	t.physics.roll_inertia = src.physics.roll_inertia * pow(k, 5.0)
	t.motor = _scaled_res(src.motor, k, [&"prop_x_m"], []) as MotorConfig
	t.anchor = _scaled_res(src.anchor, k, [&"bow_x_m", &"bow_height_m"], []) as AnchorConfig
	t.grounding = (
		_scaled_res(
			src.grounding,
			k,
			[&"keel_x", &"keel_draft", &"bow_x", &"bow_draft", &"rudder_x", &"rudder_draft"],
			[]
		)
		as GroundingConfig
	)
	return t


static func _scale_value(v: Variant, k: float) -> Variant:
	match typeof(v):
		TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4:
			return v * k
		TYPE_PACKED_VECTOR2_ARRAY:
			var out := PackedVector2Array()
			for p: Vector2 in v:
				out.append(p * k)
			return out
		TYPE_ARRAY:
			var a: Array = (v as Array).duplicate()
			for i: int in a.size():
				a[i] = _scale_value(a[i], k)
			return a
		TYPE_DICTIONARY:
			var d: Dictionary = (v as Dictionary).duplicate()
			for key: Variant in d:
				d[key] = _scale_value(d[key], k)
			return d
	return v


static func _scaled_res(src: Resource, k: float, lengths: Array, areas: Array) -> Resource:
	var r: Resource = src.duplicate()
	for n: StringName in lengths:
		r.set(n, float(src.get(n)) * k)
	for n: StringName in areas:
		r.set(n, float(src.get(n)) * k * k)
	return r
