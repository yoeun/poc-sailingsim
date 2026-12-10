extends GutTest
## Issue #91: Port Calder, the marina town (MarinaBuilder): its docks and berths, the basin and
## entrance, floating pontoons on the tide, the atoll and town budgets and determinism, and (the
## hull contact layer's note) every berth's deck above water and its boat clear of every contact
## shape at the highest and the lowest tide in both regions.

const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"

var _r: RegionData
var _cfg: BoatConfig


func before_all() -> void:
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	_r = RegionLoader.load_region(RegionIndex.default_path())
	ContactWorld.clear()
	Waves.tide_m = 0.0


func after_each() -> void:
	Waves.tide_m = 0.0
	ContactWorld.clear()


func after_all() -> void:
	RegionLoader.clear()


func _island(id: StringName, in_tree: bool = true) -> Island:
	var isl := Island.new()
	isl.data = _r.island(id)
	if in_tree:
		add_child_autofree(isl)  # _ready builds it; contact shapes register
	else:
		isl.build()
		autofree(isl)
	return isl


func _dock(isl: Island, id: StringName) -> DockData:
	for dd: DockData in isl.docks():
		if dd.id == id:
			return dd
	return null


func test_port_calder_docks() -> void:
	var isl: Island = _island(&"port_calder")
	assert_eq(isl.docks().size(), 3)
	var cargo: DockData = _dock(isl, &"port_calder_cargo")
	var fuel: DockData = _dock(isl, &"port_calder_fuel")
	var visitor: DockData = _dock(isl, &"port_calder_visitor")
	assert_not_null(cargo)
	assert_not_null(fuel)
	assert_not_null(visitor)
	if visitor == null or cargo == null or fuel == null:
		return
	assert_eq(visitor.berths.size(), 6, "six visitor berths")
	assert_true(cargo.services.has("cargo") and cargo.services.has("market"))
	assert_true(fuel.services.has("fuel") and fuel.services.has("repair"))
	for dd: DockData in isl.docks():
		assert_ne(dd.entrance_point, Vector2.INF, "%s entrance point" % dd.id)
		var region_dd: DockData = null
		for r_dd: DockData in _r.docks:
			if r_dd.id == dd.id:
				region_dd = r_dd
		assert_not_null(region_dd, "%s is in the region file" % dd.id)
		if region_dd != null:
			assert_lt(region_dd.position.distance_to(dd.position), 0.01, "baked = built")
		for b: Transform3D in dd.berths:
			var d: float = Seabed.depth_below_lat(Vector2(b.origin.x, b.origin.z))
			assert_almost_eq(d, 4.0, 0.2, "%s basin at a berth: %.2f m" % [dd.id, d])
		var ap: float = Seabed.depth_below_lat(dd.approach_point)
		assert_almost_eq(ap, 4.0, 0.2, "%s approach point in the basin" % dd.id)
	var ms := IslandShapes.shape(_r.island(&"port_calder")) as IslandShapes.MarinaShape
	var e: Vector2 = ms.world_ab(ms.ENTRANCE.x + ms.ENTRANCE_OUT_M, ms.ENTRANCE.y)
	assert_lt(cargo.entrance_point.distance_to(e), 0.01, "60 m outside the gap")


func test_entrance_40_m_wide_facing_250() -> void:
	var d: IslandData = _r.island(&"port_calder")
	var ms := IslandShapes.shape(d) as IslandShapes.MarinaShape
	var h: Array[Vector2] = ms.heads()
	var a: Vector2 = ms.world_ab(h[0].x, h[0].y)
	var b: Vector2 = ms.world_ab(h[1].x, h[1].y)
	var water: float = 0.0
	var n: int = 2000
	for i: int in n:
		var p: Vector2 = a.lerp(b, (i + 0.5) / n)
		if IslandShapes.height(d.type, d, p) < 0.0:
			water += a.distance_to(b) / n
	assert_almost_eq(water, 40.0, 2.0, "the gap is 40 m of water")
	var o: Vector3 = ms.world.basis * ms.out_dir
	assert_almost_eq(fposmod(rad_to_deg(atan2(o.x, -o.z)), 360.0), 250.0, 0.01, "faces 250")


func test_pontoons_follow_the_tide_and_quays_do_not() -> void:
	var isl: Island = _island(&"port_calder")
	var quay: ContactShape = isl.get_node(^"HarbourContact0") as ContactShape
	var quay_y: float = quay.global_position.y
	Waves.tide_m = 0.0
	isl.update_floating()
	var y0: float = isl.floating_y()
	var float_shape: ContactShape = isl.get_node(^"Floating/FloatContact0") as ContactShape
	var fy0: float = float_shape.global_position.y
	Waves.tide_m = 0.3
	isl.update_floating()
	assert_almost_eq(isl.floating_y() - y0, 0.3, 1e-4, "pontoons +0.3 m")
	assert_almost_eq(float_shape.global_position.y - fy0, 0.3, 1e-4, "their contact shapes follow")
	assert_almost_eq(quay.global_position.y, quay_y, 1e-6, "the cargo quay stays")
	assert_true(float_shape.floats)
	assert_false(quay.floats)


func test_contact_shapes_for_every_structure() -> void:
	_island(&"port_calder")
	var fixed: int = 0
	var floating: int = 0
	var circles: int = 0
	for sh: ContactShape in ContactWorld.all_shapes():
		if sh.kind == ContactShape.Kind.CIRCLE:
			circles += 1
		elif sh.floats:
			floating += 1
		else:
			fixed += 1
	assert_eq(fixed, 6, "cargo quay, town quay wall, four breakwater arms")
	assert_eq(circles, 2, "the breakwater heads")
	# 3 walkways + 20 fingers on each side... + fuel pontoon + 14 slip boats + freighter
	var ms := IslandShapes.shape(_r.island(&"port_calder")) as IslandShapes.MarinaShape
	var want: int = ms.WALKWAYS.size() + ms.fingers().size() + 1 + 14 + 1
	assert_eq(floating, want, "pontoons, fingers, boats and the freighter")


func test_slips() -> void:
	var ms := IslandShapes.shape(_r.island(&"port_calder")) as IslandShapes.MarinaShape
	assert_eq(ms.slips().size(), 20, "20 slips")
	assert_eq(ms.free_slips().size(), 6, "6 free")
	var isl: Island = _island(&"port_calder")
	var boats: int = 0
	for c: Node in isl.get_node(^"Floating").get_children():
		if c is MultiMeshInstance3D:
			boats += (c as MultiMeshInstance3D).multimesh.instance_count
	assert_eq(boats, 14, "14 boats in their slips")


func _checksum(isl: Island) -> Array:
	var verts: int = 0
	var sum: float = 0.0
	for c: Node in isl.find_children("*", "", true, false):
		var mesh: Mesh = null
		if c is MeshInstance3D:
			mesh = (c as MeshInstance3D).mesh
		elif c is MultiMeshInstance3D:
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			for i: int in mm.instance_count:
				sum += mm.get_instance_transform(i).origin.dot(Vector3(1.0, 3.0, 7.0))
		if mesh == null or mesh is PrimitiveMesh:
			continue
		for s: int in mesh.get_surface_count():
			var v: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			verts += v.size()
			for k: int in range(0, v.size(), 7):
				sum += v[k].x + v[k].y * 3.0 + v[k].z * 7.0
	return [verts, snappedf(sum, 0.001)]


func test_same_data_builds_the_same_atoll_and_town() -> void:
	for id: StringName in [&"blue_lagoon", &"port_calder"]:
		var a: Island = _island(id, false)
		var b: Island = _island(id, false)
		assert_eq(_checksum(a), _checksum(b), "%s builds the same twice" % id)


func test_budgets() -> void:
	var atoll: Island = _island(&"blue_lagoon", false)
	var town: Island = _island(&"port_calder", false)
	gut.p("atoll %d, town %d triangles" % [atoll.triangle_count(), town.triangle_count()])
	assert_lte(atoll.triangle_count(), 60000, "atoll at High")
	assert_lte(town.triangle_count(), 120000, "marina town at High")
	assert_not_null(atoll.get_node_or_null(^"Surf"), "a surf band")
	assert_not_null(atoll.get_node_or_null(^"Corals0"), "coral heads")
	assert_not_null(atoll.get_node_or_null(^"Buildings"), "the keeper's hut")
	assert_null(
		_island(&"turtle_reef", false).get_node_or_null(^"Buildings"), "no lighthouse there"
	)


func test_surf_point_on_the_ocean_side() -> void:
	var isl: Island = _island(&"blue_lagoon", false)
	var d: IslandData = _r.island(&"blue_lagoon")
	var east := Vector2(d.position.x + 900.0, d.position.y)
	var q: Vector3 = isl.surf_point(east)
	assert_ne(q, Vector3.INF)
	var r: float = Vector2(q.x, q.z).distance_to(d.position)
	assert_between(r, d.radius_m * 0.9, d.radius_m * 1.1, "on the reef ring")
	assert_lt(Vector2(q.x, q.z).distance_to(east), 500.0)


## Every berth of every dock in both regions, at the highest and the lowest tide: the fixed
## deck next to it is above water and a boat lying there touches nothing.
func test_berths_clear_at_high_and_low_water() -> void:
	for path: String in [RegionIndex.default_path(), RegionIndex.path_for(&"northwest")]:
		var r: RegionData = RegionLoader.load_region(path)
		ContactWorld.clear()
		var root := Node3D.new()
		add_child_autofree(root)
		for d: IslandData in r.islands:
			if d.dock_ids.is_empty():
				continue
			var isl := Island.new()
			isl.trim_below_m = RegionLoader.ISLAND_TRIM_M
			isl.data = d
			root.add_child(isl)
		var berths: int = 0
		for isl: Island in root.get_children():
			for dd: DockData in isl.docks():
				for b: Transform3D in dd.berths:
					berths += 1
					for level: float in [r.datum_m(), -r.datum_m()]:
						_check_berth(r, dd, b, level)
		assert_gt(berths, 10, "%s berths" % r.id)
		Waves.tide_m = 0.0
		root.free()
	RegionLoader.load_region(RegionIndex.default_path())


func _check_berth(r: RegionData, dd: DockData, b: Transform3D, level: float) -> void:
	Waves.tide_m = level
	var p := Vector2(b.origin.x, b.origin.z)
	var near: Array[ContactShape] = ContactWorld.query(Rect2(p - Vector2(6, 6), Vector2(12, 12)))
	var deck: bool = false
	for sh: ContactShape in near:
		if sh.kind == ContactShape.Kind.BOX and sh.reaches_water(level):
			deck = true
		if sh.kind == ContactShape.Kind.BOX and not sh.floats:
			assert_true(sh.reaches_water(level), "%s %s: deck above %.1f m" % [r.id, dd.id, level])
	assert_true(deck, "%s %s: a deck alongside at %.1f m" % [r.id, dd.id, level])
	var bp := BoatPhysics.new(_cfg)
	bp.pos = p
	var fwd: Vector3 = -b.basis.z
	bp.heading = wrapf(atan2(fwd.x, -fwd.z), 0.0, TAU)
	var hc := HullContact.new(bp)
	hc._force(bp, Vector2.ZERO)
	assert_false(
		hc.in_contact, "%s %s: the berth boat touches nothing at %.1f m" % [r.id, dd.id, level]
	)
