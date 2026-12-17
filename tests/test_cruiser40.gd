extends GutTest
## Issue #8: the Cruiser 40. Its data (particulars, price, rig, wheel, polar, hold), the boat built
## from it, the berths too small for it and the hold. Sailing, motoring, anchoring, docking,
## mooring and the save round trip are in test_boat_types.gd, shared with the Day sailer 26.

const WORLD_SCENE: String = "res://world/world.tscn"
const ID: StringName = &"cruiser40"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0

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
	var sloop: BoatType = BoatTypes.default_type()
	assert_eq(t.id, ID)
	assert_eq(tr(t.name_key), "Cruiser 40")
	assert_eq(t.price, 120000, "about $120,000 for #9")
	assert_eq(BoatTypes.main().ids.find(ID), 2, "listed after the Day sailer 26")
	var p: BoatConfig = t.physics
	assert_eq([p.loa_m, p.lwl_m, p.beam_m, p.draft_m], [12.2, 10.6, 4.0, 1.9])
	assert_eq(p.mass_kg, 9500.0)
	assert_eq([p.main_area_m2, p.jib_area_m2], [34.0, 42.0])
	assert_gte(p.reef_area_factor.size(), 3, "area factors: two reef points, as the Sloop")
	assert_eq(t.steering, &"wheel")
	assert_eq(t.berth_length_m(), 12.2)
	assert_eq(t.berth_beam_m(), 4.0)
	assert_eq(t.berth_draft_m(), 1.9)
	assert_almost_eq(t.stem_z(), -6.125, 1e-4)
	assert_almost_eq(t.transom_z(), 6.1, 0.05)
	assert_eq(t.grounding.keel_draft, p.draft_m)
	assert_almost_eq(t.motor.tank_l, 150.0, 1e-6)
	assert_gt(t.motor.thrust_ahead_n, sloop.motor.thrust_ahead_n, "about 40 hp")
	assert_gt(t.anchor.windlass_mps, 0.0, "electric windlass")
	assert_gt(t.outline[0].x, sloop.outline[0].x, "a bigger contact outline")
	assert_ne(t.dodger_size, Vector3.ZERO, "dodger")
	assert_ne(t.bimini_size, Vector3.ZERO, "bimini")
	assert_not_null(t.default_livery)
	assert_gt(p.yaw_inertia, sloop.physics.yaw_inertia, "slower to turn")


func test_polar_is_a_steady_heavy_boat() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	var sloop: BoatType = BoatTypes.default_type()
	var hull_speed_kn: float = 7.9
	var faster: bool = false
	for tws: float in [6.0, 8.0, 10.0, 12.0, 16.0, 20.0, 25.0]:
		for twa: float in [60.0, 90.0, 120.0, 150.0, 180.0]:
			var v: float = t.polar.speed_kn(tws, twa)
			assert_lte(v, hull_speed_kn + 0.4, "TWS %d TWA %d: %.2f kn" % [tws, twa, v])
			faster = faster or v > sloop.polar.speed_kn(tws, twa) + 0.2
	assert_true(faster, "a higher top speed than the Sloop")
	assert_gt(t.polar.speed_kn(20.0, 120.0), sloop.polar.speed_kn(20.0, 120.0))
	assert_lt(t.polar.speed_kn(6.0, 90.0), sloop.polar.speed_kn(6.0, 90.0), "slower in light air")
	var up: float = t.polar.best_upwind_twa(12.0)
	assert_between(up, 40.0, 50.0, "beat angle %.0f" % up)
	var auto: AutoConfig = t.auto_config(load(Autopilot.CONFIG_PATH) as AutoConfig)
	assert_eq(auto.reef1_kn, 18.0, "stands up to 18 kn before the first reef")
	assert_gt(auto.reef1_kn, load(Autopilot.CONFIG_PATH).reef1_kn, "reefs later than the Sloop")


func test_builds_with_a_wheel() -> void:
	var w: Node = _world(&"", true)
	var boat: PlayerBoat = w.call("boat")
	var t: BoatType = BoatTypes.get_type(ID)
	assert_eq(boat.boat_type, t)
	assert_eq(boat.physics.cfg, t.physics)
	assert_eq(boat.motor.cfg, t.motor)
	assert_eq(boat.anchor.cfg, t.anchor)
	assert_eq(boat.autopilot.polar, t.polar)
	assert_eq(boat.autopilot.cfg.reef1_kn, 18.0)
	var hull := boat.get_node(^"Hull") as MeshInstance3D
	assert_almost_eq(hull.mesh.get_aabb().size.z, 12.2, 0.05, "LOA")
	assert_almost_eq(hull.mesh.get_aabb().size.x, 4.0, 0.1, "beam")
	assert_not_null(boat.get_node_or_null(^"Dodger"), "dodger")
	assert_not_null(boat.get_node_or_null(^"Bimini"), "bimini")
	var wheel := boat.get_node(^"Wheel") as Wheel
	assert_null(wheel.get_node_or_null(^"Tiller"), "a wheel, not a tiller")
	assert_eq(boat.props.bow_cleat(), t.bow_cleat)
	assert_eq((w.get("hull_contact") as HullContact).outline, t.outline)
	# The Sloop has neither dodger nor bimini.
	var s: Node3D = Node3D.new()
	add_child_autofree(s)
	HullMesh.build(s, BoatTypes.default_type())
	assert_null(s.get_node_or_null(^"Dodger"))
	assert_null(s.get_node_or_null(^"Bimini"))


func test_berths_too_small_are_not_offered() -> void:
	for region: StringName in [&"", &"northwest"]:
		var w: Node = _world(region, false)
		var seq: DockingSequence = w.get("docking")
		var offered: int = 0
		var skipped: int = 0
		for d: DockData in seq.docks:
			assert_eq(d.berth_max.size(), d.berths.size(), "%s: limits for every berth" % d.id)
			var fit: Array[int] = seq.fitting_berths(d)
			var free: Array[int] = seq.free_berths(d)
			offered += fit.size()
			skipped += free.size() - fit.size()
			if d.id.ends_with("_visitor"):
				assert_true(fit.is_empty(), "%s: the slips are too small" % d.id)
				assert_eq(seq.best_berth(d), -1)
				var msgs: Array[String] = []
				var on_msg: Callable = func(text: String, _k: StringName) -> void: msgs.append(text)
				Events.message.connect(on_msg)
				assert_false(seq.dock_at_best(d))
				Events.message.disconnect(on_msg)
				assert_eq(msgs, [tr("MSG_DOCK_TOO_SMALL")] as Array[String])
				seq.start_docking(d, 0)  # refused: too small
				assert_eq(seq.state, DockingSequence.State.NONE)
			elif d.berths.size() > 0 and not fit.is_empty():
				assert_gte(seq.best_berth(d), 0, "%s: a berth that fits" % d.id)
		assert_gt(offered, 0, "%s: some berths offered" % region)
		w.queue_free()
		await get_tree().process_frame
	# The Sloop 32 keeps every berth.
	var w2: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w2.set("region_path", RegionIndex.default_path())
	add_child_autofree(w2)
	w2.set_physics_process(false)
	var seq2: DockingSequence = w2.get("docking")
	for d: DockData in seq2.docks:
		assert_eq(seq2.fitting_berths(d), seq2.free_berths(d), "%s: all fit the Sloop" % d.id)
	# Dock data limits.
	var dd := DockData.new()
	dd.berth_max = [Vector3(11.0, 4.4, 3.0), Vector3.ZERO] as Array[Vector3]
	assert_true(dd.berth_fits(0, 9.75, 3.56, 1.7))
	assert_false(dd.berth_fits(0, 12.2, 4.0, 1.9), "too long")
	assert_false(dd.berth_fits(0, 9.0, 4.6, 1.9), "too wide")
	assert_false(dd.berth_fits(0, 9.0, 3.0, 3.2), "too deep")
	assert_true(dd.berth_fits(1, 40.0, 10.0, 9.0), "no limit")
	assert_true(dd.berth_fits(5, 40.0, 10.0, 9.0), "no entry, no limit")


func test_every_fuel_dock_has_a_berth_the_cruiser_fits() -> void:
	var sloop: BoatType = BoatTypes.default_type()
	var ds: BoatType = BoatTypes.get_type(&"daysailer26")
	for region: StringName in [&"", &"northwest"]:
		var w: Node = _world(region, false)
		var seq: DockingSequence = w.get("docking")
		var fuel_docks: int = 0
		for d: DockData in seq.docks:
			if not (w.get("region") as RegionData).docks.has(d):
				continue
			if not d.services.has("fuel"):
				continue
			fuel_docks += 1
			assert_false(seq.fitting_berths(d).is_empty(), "%s: a berth the Cruiser fits" % d.id)
			for t: BoatType in [sloop, ds]:
				var ok: bool = false
				for i: int in d.berths.size():
					ok = (
						ok
						or d.berth_fits(i, t.berth_length_m(), t.berth_beam_m(), t.berth_draft_m())
					)
				assert_true(ok, "%s: still a berth for %s" % [d.id, t.id])
			# Boats at their limits in adjacent berths do not overlap.
			for i: int in range(1, d.berths.size()):
				var gap: float = d.berths[i].origin.distance_to(d.berths[i - 1].origin)
				assert_lte(
					(d.berth_max[i].x + d.berth_max[i - 1].x) * 0.5,
					gap + 1e-3,
					"%s: no overlap" % d.id
				)
		assert_gt(fuel_docks, 0, "%s: a fuel dock" % region)
		w.queue_free()
		await get_tree().process_frame


func test_hold_is_2_5_times_the_sloops() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	var sloop: BoatType = BoatTypes.default_type()
	assert_eq(sloop.cargo_capacity_kg, 0.0, "the Sloop keeps the economy config's hold")
	var w: Node = _world(&"", true)
	var econ: Economy = w.get("economy")
	assert_eq(econ.hold_capacity(), Vector2(t.cargo_capacity_kg, t.cargo_capacity_m3))
	var base := Vector2(econ.cfg.hold_kg, econ.cfg.hold_m3)
	assert_almost_eq(econ.hold_capacity().x / base.x, 2.5, 0.05, "weight")
	assert_almost_eq(econ.hold_capacity().y / base.y, 2.5, 0.05, "volume")
	var timber: Good = econ.good(&"timber")  # 40 kg, 0.1 m3
	assert_true(econ.can_fit(timber, 37), "37 x 40 kg = 1480 kg fits")
	assert_false(econ.can_fit(timber, 38), "1520 kg does not")
	econ.physics.boat_type = sloop
	assert_eq(econ.hold_capacity(), base, "the Sloop's hold")
	assert_false(econ.can_fit(timber, 16))
	econ.physics.boat_type = null
	assert_eq(econ.hold_capacity(), base, "no type: the config's hold")


func test_tow_new_game_and_relocate_put_a_big_boat_where_it_fits() -> void:
	var w: Node = _world(&"", false)
	var seq: DockingSequence = w.get("docking")
	var tow: Tow = w.get("tow")
	var boat: PlayerBoat = w.call("boat")
	var start: DockData = seq.dock_by_id(w.get("region").start_dock_id)
	assert_true(seq.fitting_berths(start).is_empty(), "the start dock's slips are too small")
	# New game and relocation: a dock with room, never a slip it does not fit.
	var d: DockData = seq.dock_with_room(start, start.position)
	assert_ne(d, start)
	var i: int = seq.room_berth(d)
	assert_true(seq.fits(d, i), "a berth that fits")
	w.call("_start_new_game", {})
	assert_eq(seq.state, DockingSequence.State.DOCKED, "a new game starts docked")
	assert_true(seq.fits(seq.dock, seq.berth_index), "in a berth that fits")
	seq.cast_off()
	for k: int in 3000:
		w.call("sim_step", DT)
		if seq.state == DockingSequence.State.NONE:
			break
	# Tow: from beside the visitor slips, the nearest dock has a berth that fits.
	boat.physics.pos = start.position
	var td: DockData = tow.nearest_dock()
	assert_true(tow._has_fitting_berth(td), "a dock with room")
	assert_true(seq.fits(td, tow.berth_index_of(td)), "the tow berth fits")
	tow.fade = null
	tow.do_tow()
	assert_eq(seq.state, DockingSequence.State.DOCKED)
	assert_true(seq.fits(seq.dock, seq.berth_index), "towed into a berth that fits")
	# The Sloop is unchanged: it keeps the start dock and the nearest dock.
	boat.boat_type = BoatTypes.default_type()
	boat.physics.boat_type = BoatTypes.default_type()
	assert_eq(seq.dock_with_room(start, start.position), start)
	assert_eq(seq.room_berth(start), seq.free_berths(start)[0])
	var nearest: DockData = null
	var best: float = INF
	for dd: DockData in seq.docks:
		var b: Vector3 = tow.berth_of(dd)
		var dist: float = boat.physics.pos.distance_to(Vector2(b.x, b.y))
		if dist < best:
			best = dist
			nearest = dd
	assert_eq(tow.nearest_dock(), nearest, "the Sloop's tow is the plain nearest dock")
	w.queue_free()
	await get_tree().process_frame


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
