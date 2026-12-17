extends GutTest
## Issue #110: boat types. The index and lookups, the Sloop 32's numbers (unchanged from before
## the move: hull mesh, contact outline), saves without a type id, and a test-only type scaled
## 0.8x that builds, sails, touches and lights without errors. Then, for each new type (the Day
## sailer 26, #7, and the Cruiser 40, #8): sailing, motoring, anchoring, docking, mooring and
## casting off headless in both regions, and a save round trip with the type.

const WORLD_SCENE: String = "res://world/world.tscn"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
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
const HULL_VERTS: int = 2562  # #6: + the cockpit well cut into the deck (outside unchanged)
const HULL_AABB := AABB(Vector3(-1.752963, -0.6214815, -4.9), Vector3(3.505926, 1.8414814, 9.75))

## Each new type's own values for the shared tests below. motor_s and motor_kn: the full ahead
## run and its speed range; anchor_depth: the test depth; anchor_in_worlds: anchor in a world of
## each region (else once with no world); bow_x: the bow offset for the mooring ball;
## fitting_berth: dock in the first berth that fits (else berth 0 of the first dock with berths);
## livery, hold_kg (0: not checked) and tiller: checked after the save round trip.
const NEW_TYPES: Array[Dictionary] = [
	{
		"id": &"daysailer26",
		"name": "Day sailer 26",
		"motor_s": 60.0,
		"motor_kn": Vector2(4.0, 5.8),
		"anchor_depth": 5.0,
		"anchor_in_worlds": false,
		"bow_x": 3.93,
		"fitting_berth": false,
		"livery": "Little Gull",
		"hold_kg": 0.0,
		"tiller": true,
	},
	{
		"id": &"cruiser40",
		"name": "Cruiser 40",
		"motor_s": 90.0,
		"motor_kn": Vector2(5.5, 7.8),
		"anchor_depth": 6.0,
		"anchor_in_worlds": true,
		"bow_x": 6.088,
		"fitting_berth": true,
		"livery": "Sea Meadow",
		"hold_kg": 1500.0,
		"tiller": false,
	},
]

var _clock: Dictionary
var _mode: StringName
var _contacts: int = 0
var _groundings: int = 0
var _amp_saved: float = 0.0


func before_each() -> void:
	_clock = Clock.to_dict()
	_mode = Game.mode
	_amp_saved = Waves.cfg().amp_scale
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_contacts = 0
	_groundings = 0
	Events.hull_contact.connect(_on_contact)
	Events.grounded.connect(_on_grounded)


func after_each() -> void:
	Events.hull_contact.disconnect(_on_contact)
	Events.grounded.disconnect(_on_grounded)
	Seabed.depth_override = Callable()
	Waves.cfg().amp_scale = _amp_saved
	Game.pending_load = {}
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false
	Wind.main = null


func _on_contact(_speed: float, _hard: bool, _dmg: float) -> void:
	_contacts += 1


func _on_grounded(_severity: float) -> void:
	_groundings += 1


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
	assert_eq(SaveGame.SAVE_VERSION, 5)  # #110: 2, #111: 3, #114: 4, #120: 5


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


func test_each_new_type_sails_in_both_regions() -> void:
	for c: Dictionary in NEW_TYPES:
		for region: StringName in [&"", &"northwest"]:
			var w: Node = _world(c["id"], region, false)
			var boat: PlayerBoat = w.call("boat")
			var p: BoatPhysics = boat.physics
			Wind.main.set_now(deg_to_rad(90.0), 12.0 * KN, 0.0)
			var start: Vector2 = p.pos
			p.heading = deg_to_rad(0.0)
			boat.snap_visual()
			if not boat.autopilot.enabled:
				boat.autopilot.toggle()
			boat.autopilot.set_destination(start + Vector2(0.0, -600.0), &"point", &"test")
			SimRunner.new(w).run_for(60.0)
			var at: String = "%s %s" % [c["id"], region]
			assert_false(is_nan(p.pos.x) or is_nan(p.heading), "%s: no NaN" % at)
			assert_gt(
				p.pos.distance_to(start),
				40.0,
				"%s: sails (%.0f m)" % [at, p.pos.distance_to(start)]
			)
			assert_lt(absf(rad_to_deg(p.heel)), 40.0, "%s: heel" % at)
			w.queue_free()
			await get_tree().process_frame


func test_each_new_type_motor_speed() -> void:
	for c: Dictionary in NEW_TYPES:
		Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
		var w: Node = _world(c["id"], &"", true)
		var boat: PlayerBoat = w.call("boat")
		Wind.main.set_now(0.0, 0.0, 0.0)
		boat.controls.cmd_lower_main(50.0)
		boat.controls.cmd_furl_all()
		boat.physics.main_hoist = 0.0
		boat.physics.jib_furl = 0.0
		boat.motor.cmd_toggle()
		SimRunner.new(w).run_for(4.0)
		assert_eq(boat.motor.state, Motor.State.RUNNING, "%s: motor running" % c["id"])
		boat.motor.cmd_set_step(boat.motor.cfg.steps.size() - 1)
		SimRunner.new(w).run_for(c["motor_s"])
		var kn: float = boat.physics.sog / KN
		var lim: Vector2 = c["motor_kn"]
		gut.p("%s full ahead %.2f kn" % [c["id"], kn])
		assert_between(kn, lim.x, lim.y, "%s: full ahead %.1f kn" % [c["id"], kn])
		w.queue_free()
		await get_tree().process_frame


func test_each_new_type_anchors_and_holds() -> void:
	for c: Dictionary in NEW_TYPES:
		Seabed.depth_override = Callable()
		Waves.cfg().amp_scale = _amp_saved
		if c["anchor_in_worlds"]:
			for region: StringName in [&"", &"northwest"]:
				var w: Node = _world(c["id"], region, false)
				_anchor(c, "%s %s" % [c["id"], region])
				w.queue_free()
				await get_tree().process_frame
		else:
			_anchor(c, String(c["id"]))


func _anchor(c: Dictionary, at: String) -> void:
	var t: BoatType = BoatTypes.get_type(c["id"])
	var depth: float = c["anchor_depth"]
	Seabed.depth_override = func(_p: Vector2) -> float: return depth
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	Wind.main = Wind.new(7, 0.0, 12.0 * KN, 0.0)
	Waves.cfg().amp_scale = 0.0
	var bp := BoatPhysics.new(t.physics)
	bp.boat_type = t
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var a: Anchor = autofree(Anchor.new())
	a.cfg = t.anchor
	a.physics = bp
	bp.u = -0.5
	bp.step(DT)
	a.cmd_tap()
	assert_eq(a.state, Anchor.State.DROPPING, "%s: dropping" % at)
	var set_s: float = -1.0
	for i: int in roundi(240.0 / DT):
		Wind.main.step(DT)
		a.tick(DT)
		bp.step(DT)
		if a.state == Anchor.State.SET:
			set_s = float(i) * DT
			break
	Seabed.bottom_override = Callable()
	assert_gt(set_s, 0.0, "%s: the anchor sets" % at)
	for i: int in roundi(120.0 / DT):
		Wind.main.step(DT)
		a.tick(DT)
		bp.step(DT)
	assert_eq(a.state, Anchor.State.SET, "%s: and holds in 12 kn" % at)
	assert_lt(bp.sog, 0.3, "%s: holding still" % at)


func test_each_new_type_docks_moors_and_casts_off_in_both_regions() -> void:
	for c: Dictionary in NEW_TYPES:
		for region: StringName in [&"", &"northwest"]:
			var at: String = "%s %s" % [c["id"], region]
			var w: Node = _world(c["id"], region, false)
			var seq: DockingSequence = w.get("docking")
			var boat: PlayerBoat = w.call("boat")
			var p: BoatPhysics = boat.physics
			var d: DockData = null
			var berth: int = -1
			for dd: DockData in seq.docks:
				if c["fitting_berth"]:
					var fit: Array[int] = seq.fitting_berths(dd)
					if not fit.is_empty():
						d = dd
						berth = fit[0]
						break
				elif not dd.berths.is_empty():
					d = dd
					berth = 0
					break
			assert_not_null(d, "%s: a dock with a berth" % at)
			for deg: float in [0.0, 180.0]:
				Wind.main.set_now(deg_to_rad(deg), 12.0 * KN, 0.0)
				_contacts = 0
				_groundings = 0
				_auto_on(boat)
				seq.dock_now(d, berth, false)
				assert_eq(seq.state, DockingSequence.State.DOCKED, "%s: docked" % at)
				_step_until(
					w,
					func() -> bool: return boat.controls.main_state == BoatControls.MainState.DOWN,
					60.0
				)
				seq.cast_off()
				var t: float = _step_until(
					w, func() -> bool: return seq.state == DockingSequence.State.NONE, 400.0
				)
				assert_gt(t, 0.0, "%s wind %d: cast off done" % [at, int(deg)])
				_step_until(w, func() -> bool: return false, 90.0)
				assert_eq(_contacts, 0, "%s wind %d: no hull contact" % [at, int(deg)])
				assert_eq(_groundings, 0, "%s wind %d: no grounding" % [at, int(deg)])
				assert_eq(
					boat.controls.main_state,
					BoatControls.MainState.UP,
					"%s wind %d: main up again" % [at, int(deg)]
				)
			# A mooring ball, if the region has one.
			if not seq.pickup.balls.is_empty():
				var ball: MarkData = seq.pickup.balls[0]
				var into: float = deg_to_rad(90.0)
				Wind.main.set_now(into, 12.0 * KN, 0.0)
				p.sleeping = false
				p.pos = (
					ball.position
					- DockPath.heading_vec(into) * (seq.cfg.mooring_bow_off_m + float(c["bow_x"]))
				)
				p.heading = into
				p.u = 0.0
				p.v = 0.0
				p.yaw_rate = 0.0
				boat.snap_visual()
				seq.start_mooring(ball)
				var tm: float = _step_until(
					w, func() -> bool: return seq.state == DockingSequence.State.MOORED, 60.0
				)
				assert_gt(tm, 0.0, "%s: moored to %s" % [at, ball.id])
				seq.cast_off()
				_step_until(w, func() -> bool: return seq.state == DockingSequence.State.NONE, 60.0)
				assert_eq(seq.state, DockingSequence.State.NONE, "%s: off the ball" % at)
			w.queue_free()
			await get_tree().process_frame


func test_each_new_type_survives_a_save_round_trip() -> void:
	for c: Dictionary in NEW_TYPES:
		var id: StringName = c["id"]
		var w: Node = _world(id, &"", true)
		var boat: PlayerBoat = w.call("boat")
		boat.physics.pos = Vector2(120.0, -80.0)
		boat.physics.heading = 1.2
		var d: Dictionary = SaveGame.capture(w)
		assert_eq(d.get("boat_type"), String(id), "%s: saved type" % id)
		assert_eq(SaveGame.boat_type_id(d), id, "%s: type id" % id)
		var parsed: Variant = JSON.parse_string(JSON.stringify(d, "", false, true))
		assert_true(parsed is Dictionary, "%s: parses" % id)
		w.free()
		Game.pending_load = parsed
		var w2: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
		w2.set("region_path", SaveGame.region_path(parsed))
		add_child_autofree(w2)
		w2.set_physics_process(false)
		Game.pending_load = {}
		var b2: PlayerBoat = w2.call("boat")
		assert_eq(b2.boat_type.id, id, "loads the %s with no setup call" % c["name"])
		assert_almost_eq(b2.physics.pos.x, 120.0, 0.01, "%s: position" % id)
		assert_eq(b2.livery.name, c["livery"], "%s: livery" % id)
		if c["hold_kg"] > 0.0:
			assert_eq(w2.get("economy").hold_capacity().x, c["hold_kg"], "%s: its hold" % id)
		if c["tiller"]:
			assert_not_null(b2.get_node(^"Wheel").get_node_or_null(^"Tiller"), "%s: tiller" % id)
		assert_eq(SaveGame.boat_type_id({"boat_type": String(id)}), id, "%s: id lookup" % id)
		w2.queue_free()
		await get_tree().process_frame


func _world(id: StringName, region: StringName, open: bool) -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	if open:
		Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
		w.set("region_path", "")
	else:
		w.set(
			"region_path",
			RegionIndex.path_for(region) if region != &"" else RegionIndex.default_path()
		)
	(w.get_node(^"PlayerBoat") as PlayerBoat).setup(BoatTypes.get_type(id), null)
	add_child_autofree(w)
	w.set_physics_process(false)
	Wind.main.set_now(0.0, 8.0 * KN, 0.0)
	return w


func _auto_on(boat: PlayerBoat) -> void:
	var ap: Autopilot = boat.autopilot
	if ap.enabled:
		ap.toggle()
	ap.clear_destination()
	ap.toggle()


func _step_until(w: Node, cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		w.call("sim_step", DT)
		t += DT
		if bool(cond.call()):
			return t
	return -1.0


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
