extends GutTest
## Issue #79: the default region file (Calder Islands), its baked maps and the harbour/anchorage layout.

const NM: float = 1852.0
const OPEN_SEA := Vector2(3800.0, -3800.0)  # nothing within 2 km upwind

var _r: RegionData


func before_all() -> void:
	_r = RegionLoader.load_region(RegionIndex.default_path())


func after_all() -> void:
	RegionLoader.clear()
	Waves.sea_scale = 1.0


func test_region_loads() -> void:
	assert_not_null(_r)
	assert_true(Seabed.has_region())
	assert_eq(_r.id, RegionIndex.default_id())
	assert_eq(_r.islands.size(), 11)
	assert_gte(_r.docks.size(), 4)
	assert_eq(_r.anchorages.size(), 7, "#91 added Calder Roads by Port Calder")
	assert_eq(_r.generator_version, IslandShapes.VERSION, "re-bake: tools/bake_region.gd")
	assert_almost_eq(_r.datum_m(), 0.47, 1e-6)
	assert_true(Waves.shelter_fn.is_valid())


func test_island_table() -> void:
	# #114: every centre 0.6 x its first position (the default region's plan in tools/layout_plans/).
	var expect: Dictionary = {
		&"port_calder": [IslandData.Type.MARINA, Vector2(0, 0), 350.0],
		&"palm_cay": [IslandData.Type.HARBOR, Vector2(1560, -1080), 120.0],
		&"isla_verde": [IslandData.Type.HARBOR, Vector2(-1620, -1320), 150.0],
		&"coral_bay": [IslandData.Type.HARBOR, Vector2(-1440, 1380), 110.0],
		&"saltwind": [IslandData.Type.HARBOR, Vector2(1620, 1440), 100.0],
		&"mount_ashby": [IslandData.Type.HIGH, Vector2(-360, -1860), 600.0],
		&"blue_lagoon": [IslandData.Type.ATOLL, Vector2(1980, 120), 450.0],
		&"turtle_reef": [IslandData.Type.ATOLL, Vector2(-1980, 180), 380.0],
		&"cay_a": [IslandData.Type.CAY, Vector2(720, -600), 40.0],
		&"cay_b": [IslandData.Type.CAY, Vector2(-660, 780), 35.0],
		&"cay_c": [IslandData.Type.CAY, Vector2(540, 1740), 45.0],
	}
	for id: StringName in expect:
		var d: IslandData = _r.island(id)
		assert_not_null(d, str(id))
		if d == null:
			continue
		assert_eq(d.type, expect[id][0], str(id))
		assert_lt(d.position.distance_to(expect[id][1]), 0.01, str(id))
		assert_eq(d.radius_m, expect[id][2], str(id))
	assert_false(_r.island(&"saltwind").village)
	assert_true(_r.island(&"mount_ashby").dock_ids.is_empty())
	assert_almost_eq(_r.island(&"mount_ashby").peak_height_m, 110.0, 1e-6)


func test_island_centres_are_land() -> void:
	for d: IslandData in _r.islands:
		if d.type == IslandData.Type.ATOLL:
			assert_gt(Seabed.depth(d.position), 4.0, "%s lagoon" % d.id)
		else:
			assert_true(Seabed.is_land(d.position), str(d.id))


func test_anchorages_are_sand_4_to_8_m() -> void:
	for a: AnchorageData in _r.anchorages:
		assert_eq(Seabed.bottom(a.position), Seabed.Bottom.SAND, str(a.id))
		var d: float = Seabed.depth(a.position)
		assert_between(d, 4.0, 8.0, "%s depth %.2f" % [a.id, d])
		assert_eq(a.radius_m, 150.0)


func test_docks_deep_and_near_an_anchorage() -> void:
	var harbour: int = 0
	for dd: DockData in _r.docks:
		var isl: IslandData = _r.island(dd.island_id)
		assert_not_null(isl, str(dd.id))
		if isl.type == IslandData.Type.HARBOR:
			harbour += 1
			assert_eq(dd.id, StringName(str(isl.id) + "_dock"))
			assert_true(dd.services.has("cargo") and dd.services.has("market"), str(dd.id))
		var d: float = Seabed.depth(dd.position)
		assert_gte(d, 3.8, "%s T-head depth %.2f" % [dd.id, d])
		var best: float = INF
		for a: AnchorageData in _r.anchorages:
			best = minf(best, a.position.distance_to(dd.position))
		assert_lte(best, 926.0, "%s nearest anchorage %.0f m" % [dd.id, best])
	assert_eq(harbour, 4)


func test_harbour_docks_1_to_3_nm_from_another() -> void:
	for a: DockData in _r.docks:
		var ok: bool = false
		for b: DockData in _r.docks:
			if a != b:
				var dist: float = a.position.distance_to(b.position)
				ok = ok or (dist >= NM and dist <= 3.0 * NM)
		assert_true(ok, str(a.id))


func test_docks_match_the_island_builder() -> void:
	for dd: DockData in _r.docks:
		var isl := Island.new()
		isl.data = _r.island(dd.island_id)
		isl.build()
		var built: DockData = null
		for b: DockData in isl.docks():
			if b.id == dd.id:
				built = b
		assert_not_null(built, str(dd.id))
		if built != null:
			assert_lt(built.position.distance_to(dd.position), 0.01, str(dd.id))
			assert_almost_eq(isl.height_at(dd.position), _shape_h(dd), 1e-6)
		isl.free()


func _shape_h(dd: DockData) -> float:
	var d: IslandData = _r.island(dd.island_id)
	return IslandShapes.height(d.type, d, dd.position)


func test_lagoon_shelter() -> void:
	var lagoon: Vector2 = _r.island(&"blue_lagoon").position
	assert_lte(Seabed.shelter(lagoon), 0.2)
	assert_eq(Seabed.shelter(OPEN_SEA), 1.0)


## Spec: a lagoon behind a reef shows < 0.15 m waves when the open sea shows 1 m.
func test_lagoon_waves() -> void:
	var lagoon: Vector2 = _r.island(&"blue_lagoon").position
	Waves.sea_scale = 1.0
	Waves.sea_scale = 1.0 / _amp_sum(OPEN_SEA)
	assert_almost_eq(_amp_sum(OPEN_SEA), 1.0, 1e-3)
	var inside: float = _amp_sum(lagoon)
	assert_lt(inside, 0.15, "lagoon amplitude %.3f m" % inside)


func _amp_sum(p: Vector2) -> float:
	var s: float = 0.0
	for w: Vector4 in Waves.components_now():
		s += w.z * Waves.shelter_at(p) * Waves.shallow_factor(Seabed.depth(p), w.w)
	return s


func test_shapes_version_and_reef_bottoms() -> void:
	# Blue Lagoon: coral on the ring, sand in the lagoon, the pass open to the sea.
	var d: IslandData = _r.island(&"blue_lagoon")
	var a: float = deg_to_rad(d.dock_angle_deg)
	var out := Vector2(sin(a), -cos(a))
	var side := Vector2(-out.y, out.x)
	var ring: Vector2 = d.position + side * d.radius_m  # a quarter turn from the pass
	var found_coral: bool = false
	for k: int in 40:
		var p: Vector2 = d.position + side * (d.radius_m - 30.0 + k * 1.5)
		found_coral = found_coral or Seabed.bottom(p) == Seabed.Bottom.CORAL
	assert_true(found_coral, "coral on the reef ring near %s" % ring)
	var mouth: Vector2 = d.position + out * d.radius_m
	assert_gt(Seabed.depth(mouth), 3.0, "the pass is navigable")
	assert_eq(Seabed.bottom(_r.anchorage(&"blue_lagoon_inside").position), Seabed.Bottom.SAND)
	# The marina basin is mud.
	var pc: IslandShapes.MarinaShape = (
		IslandShapes.shape(_r.island(&"port_calder")) as IslandShapes.MarinaShape
	)
	var basin: Vector3 = pc.world * Vector3(pc.from_ab(90.0, 20.0).x, 0.0, pc.from_ab(90.0, 20.0).y)
	assert_eq(Seabed.bottom(Vector2(basin.x, basin.z)), Seabed.Bottom.MUD)
	assert_between(Seabed.depth(Vector2(basin.x, basin.z)), 3.5, 6.0)


func test_world_starts_in_the_region() -> void:
	var w: Node = (load("res://world/world.tscn") as PackedScene).instantiate()
	add_child(w)
	var islands: Array[Island] = w.get("islands")
	assert_eq(islands.size(), 11)
	for isl: Island in islands:
		assert_eq(Vector2(isl.position.x, isl.position.z), isl.data.position, str(isl.data.id))
	var boat: PlayerBoat = w.call("boat")
	assert_eq(boat.physics.pos, _r.start_position)
	assert_gt(Seabed.depth(boat.physics.pos), 5.0, "the start is in open water")
	assert_almost_eq(Wind.main.base_from, deg_to_rad(_r.prevailing_from_deg), 1e-6)
	assert_true(w.get("seabed_mesh") is SeabedMesh)
	remove_child(w)
	w.free()
	assert_false(Seabed.has_region(), "a freed World leaves a clean Seabed")
	_r = RegionLoader.load_region(RegionIndex.default_path())


## Issue #126: every region's "Under sail" start is in clear water with room to sail on, on a
## heading well off the prevailing wind.
func test_sea_starts_are_clear_and_sailable() -> void:
	for id: StringName in RegionIndex.main().ids():
		var r: RegionData = RegionLoader.load_region(RegionIndex.path_for(id))
		assert_ne(r.sea_start_position, Vector2.ZERO, "%s has a sea start" % id)
		var s: Dictionary = SeaStart.spot(r)
		var p: Vector2 = s["pos"]
		var h: float = deg_to_rad(float(s["heading_deg"]))
		var ahead := Vector2(sin(h), -cos(h))
		var side := Vector2(-ahead.y, ahead.x)
		var shallowest: float = INF
		# Depth at mean sea level: Seabed.depth adds the tide at whatever time an earlier test left
		# the clock, so the check would depend on the test order.
		var tide: float = Seabed.tide_m()
		for a: int in 16:
			for rr: float in [0.0, 150.0, 300.0]:
				shallowest = minf(
					shallowest, Seabed.depth(p + Vector2.from_angle(a * TAU / 16.0) * rr) - tide
				)
		for i: int in 41:
			for w: float in [-100.0, 0.0, 100.0]:
				shallowest = minf(shallowest, Seabed.depth(p + ahead * 25.0 * i + side * w) - tide)
		assert_gt(
			shallowest, 8.0, "%s: water around the start and 1 km ahead (%.2f m)" % [id, shallowest]
		)
		var off: float = absf(angle_difference(h, deg_to_rad(r.prevailing_from_deg)))
		assert_gt(rad_to_deg(off), 60.0, "%s: the start heading is not close to the wind" % id)
	_r = RegionLoader.load_region(RegionIndex.default_path())
