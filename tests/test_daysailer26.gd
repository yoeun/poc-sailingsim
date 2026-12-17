extends GutTest
## Issue #7: the Day sailer 26. Its data (particulars, price, rig, tiller, polar) and the boat
## built from it. Sailing, motoring, anchoring, docking, mooring and the save round trip are in
## test_boat_types.gd, shared with the Cruiser 40.

const WORLD_SCENE: String = "res://world/world.tscn"
const ID: StringName = &"daysailer26"
const KN: float = 0.514444

var _mode: StringName
var _clock: Dictionary


func before_each() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)


func after_each() -> void:
	Seabed.depth_override = Callable()
	Game.pending_load = {}
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false
	Wind.main = null


func test_data() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	assert_eq(t.id, ID)
	assert_eq(tr(t.name_key), "Day sailer 26")
	assert_eq(t.price, 18000, "about $18,000 for #9")
	assert_eq(BoatTypes.main().ids.find(ID), 1, "listed after the Sloop 32")
	var p: BoatConfig = t.physics
	assert_eq([p.loa_m, p.lwl_m, p.beam_m, p.draft_m], [7.9, 6.9, 2.6, 1.3])
	assert_eq(p.mass_kg, 1800.0)
	assert_eq([p.main_area_m2, p.jib_area_m2], [14.0, 10.0])
	assert_eq(p.reef_area_factor.size(), 3, "two reefs, as the Sloop")
	assert_eq(t.steering, &"tiller")
	assert_eq(t.berth_length_m(), 7.9)
	assert_eq(t.berth_beam_m(), 2.6)
	assert_eq(t.berth_draft_m(), 1.3)
	assert_almost_eq(t.stem_z(), -3.95, 1e-4)
	assert_almost_eq(t.transom_z(), 3.95, 1e-4)
	assert_eq(t.grounding.keel_draft, p.draft_m)
	assert_almost_eq(t.motor.tank_l, 25.0, 1e-6)
	assert_lt(t.motor.thrust_ahead_n, BoatTypes.default_type().motor.thrust_ahead_n)
	assert_lt(t.outline[0].x, BoatTypes.default_type().outline[0].x, "a smaller contact outline")
	assert_not_null(t.default_livery)


func test_polar_is_a_small_lively_boat() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	var sloop: BoatType = BoatTypes.default_type()
	var hull_speed_kn: float = 6.4
	for tws: float in [6.0, 8.0, 10.0, 12.0, 16.0, 20.0, 25.0]:
		for twa: float in [60.0, 90.0, 120.0, 150.0, 180.0]:
			var v: float = t.polar.speed_kn(tws, twa)
			assert_lte(v, hull_speed_kn + 0.2, "TWS %d TWA %d: %.2f kn" % [tws, twa, v])
			assert_lt(v, sloop.polar.speed_kn(tws, twa) + 0.01, "slower than the Sloop")
	var up: float = t.polar.best_upwind_twa(12.0)
	assert_between(up, 40.0, 50.0, "beat angle %.0f" % up)
	var auto: AutoConfig = t.auto_config(load(Autopilot.CONFIG_PATH) as AutoConfig)
	assert_eq(auto.reef1_kn, 14.0, "first reef at about 14 kn")
	assert_lt(auto.reef2_kn, load(Autopilot.CONFIG_PATH).reef2_kn, "reefs earlier than the Sloop")


func test_builds_with_a_tiller() -> void:
	var w: Node = _world(&"", true)
	var boat: PlayerBoat = w.call("boat")
	var t: BoatType = BoatTypes.get_type(ID)
	assert_eq(boat.boat_type, t)
	assert_eq(boat.physics.cfg, t.physics)
	assert_eq(boat.motor.cfg, t.motor)
	assert_eq(boat.anchor.cfg, t.anchor)
	assert_eq(boat.autopilot.polar, t.polar)
	assert_eq(boat.autopilot.cfg.reef1_kn, 14.0)
	var hull := boat.get_node(^"Hull") as MeshInstance3D
	assert_almost_eq(hull.mesh.get_aabb().size.z, 7.9, 0.02, "LOA")
	assert_almost_eq(hull.mesh.get_aabb().size.x, 2.6, 0.1, "beam")
	var tiller := boat.get_node(^"Wheel") as Wheel
	assert_not_null(tiller.get_node_or_null(^"Tiller"), "a tiller, not a wheel")
	assert_null(tiller.get_node_or_null(^"Wheel"), "no wheel")
	tiller.set_rudder(deg_to_rad(20.0))
	assert_almost_eq(tiller.wheel_angle(), -deg_to_rad(20.0), 1e-5)
	assert_lt(tiller.get_node(^"Tiller").position.z, boat.boat_type.transom_z())
	# First person: the eye is at the tiller, forward of the rudder head.
	var rig := FirstPersonRig.new()
	rig.boat = boat
	add_child_autofree(rig)
	var eye: Vector3 = rig.eye_local()
	assert_lt(eye.z, t.pedestal_z, "forward of the rudder head")
	assert_gt(eye.z, t.cockpit_z.x, "inside the cockpit")
	# The masthead light, cleat and outline follow the type.
	assert_almost_eq(boat.nav_lights.lamp(&"anchor").position.y, t.mast_top_y + 0.0, 1.0)
	assert_eq(boat.props.bow_cleat(), t.bow_cleat)
	assert_eq((w.get("hull_contact") as HullContact).outline, t.outline)


func _world(region: StringName, open: bool) -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	if open:
		Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
		w.set("region_path", "")
	else:
		w.set(
			"region_path",
			RegionIndex.path_for(region) if region != &"" else RegionIndex.default_path()
		)
	(w.get_node(^"PlayerBoat") as PlayerBoat).setup(BoatTypes.get_type(ID), null)
	add_child_autofree(w)
	w.set_physics_process(false)
	Wind.main.set_now(0.0, 8.0 * KN, 0.0)
	return w
