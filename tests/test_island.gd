extends GutTest
## Issue #50: island kit, docks and the island's height function.

var _islands: Array[Island] = []


func after_each() -> void:
	for isl: Island in _islands:
		isl.free()
	_islands.clear()


func _data(type: IslandData.Type, seed: int = 7) -> IslandData:
	var d := IslandData.new()
	d.id = &"test_island"
	d.type = type
	d.seed = seed
	d.position = Vector2(250.0, -400.0)
	d.rotation_deg = 35.0
	d.dock_angle_deg = 20.0
	match type:
		IslandData.Type.HIGH:
			d.radius_m = 150.0
			d.peak_height_m = 90.0
			d.palm_count = 20
			d.dock_ids = [&"high_dock"]
		IslandData.Type.CAY:
			d.radius_m = 30.0
			d.peak_height_m = 3.0
			d.palm_count = 16
	return d


func _island(d: IslandData) -> Island:
	var isl := Island.new()
	isl.data = d
	isl.build()
	_islands.append(isl)
	return isl


func _vertex_counts(isl: Island) -> Array[int]:
	var out: Array[int] = []
	for c: Node in isl.get_children():
		if c is MeshInstance3D:
			out.append(LowPoly.triangle_count((c as MeshInstance3D).mesh))
		elif c is MultiMeshInstance3D:
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			out.append(LowPoly.triangle_count(mm.mesh) * 1000 + mm.instance_count)
	return out


func _samples() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i: int in 50:
		out.append(
			Vector2(250.0, -400.0) + Vector2(rng.randf_range(-150, 150), rng.randf_range(-150, 150))
		)
	return out


func test_same_data_builds_same_island() -> void:
	var a: Island = _island(_data(IslandData.Type.HARBOR))
	var b: Island = _island(_data(IslandData.Type.HARBOR))
	var c: Island = _island(_data(IslandData.Type.HARBOR, 8))
	assert_eq(_vertex_counts(a), _vertex_counts(b))
	var differs: int = 0
	for p: Vector2 in _samples():
		assert_eq(a.height_at(p), b.height_at(p))
		if absf(a.height_at(p) - c.height_at(p)) > 0.01:
			differs += 1
	assert_gt(differs, 25, "a different seed gives a different shape")


func test_dock_depth_and_deck_height() -> void:
	for type: IslandData.Type in [IslandData.Type.HARBOR, IslandData.Type.HIGH]:
		var isl: Island = _island(_data(type))
		assert_eq(isl.docks().size(), 1)
		var dd: DockData = isl.docks()[0]
		assert_gte(-isl.height_at(dd.position), 3.8, "depth at the T-head")
		var dock: MeshInstance3D = isl.get_node(^"Dock") as MeshInstance3D
		var arr: Array = dock.mesh.surface_get_arrays(0)  # deck planking
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var top: float = -INF
		for i: int in verts.size():
			if normals[i].y > 0.9:
				top = maxf(top, verts[i].y)
				assert_almost_eq(verts[i].y, 1.3, 0.01, "deck top")
		assert_almost_eq(top, 1.3, 0.01)


func test_dock_data() -> void:
	var isl: Island = _island(_data(IslandData.Type.HARBOR))
	var dd: DockData = isl.docks()[0]
	assert_eq(dd.island_id, &"test_island")
	assert_almost_eq(dd.heading_deg, 55.0, 1e-4)
	var h: float = deg_to_rad(dd.heading_deg)
	var out := Vector2(sin(h), -cos(h))
	assert_almost_eq(dd.approach_point.distance_to(dd.position + out * 30.0), 0.0, 1e-3)
	var centre := Vector2(250.0, -400.0)
	assert_gt(dd.position.distance_to(centre), isl.shore_radius_at(h), "T-head is off the shore")


func test_berths() -> void:
	var isl: Island = _island(_data(IslandData.Type.HARBOR))
	var dd: DockData = isl.docks()[0]
	assert_eq(dd.berths.size(), 2, "2 berths per T-head")
	var markers: int = 0
	for c: Node in isl.get_children():
		if c is Marker3D and String(c.name).begins_with("Berth"):
			markers += 1
	assert_eq(markers, 2, "berth markers")
	var h: float = deg_to_rad(dd.heading_deg)
	var out := Vector3(sin(h), 0.0, -cos(h))  # across the T-head
	var head := Vector3(dd.position.x, 0.0, dd.position.y)
	var sides: Array[float] = []
	for b: Transform3D in dd.berths:
		var bow: Vector3 = -b.basis.z.normalized()
		assert_almost_eq(bow.dot(out), 0.0, 1e-4, "bow along the T-head")
		assert_almost_eq(bow.y, 0.0, 1e-4)
		var across: float = (b.origin - head).dot(out)
		assert_almost_eq(absf(across), DockBuilder.HEAD_D * 0.5 + 2.2, 1e-3, "2.2 m off the edge")
		assert_almost_eq(b.origin.y, 0.0, 1e-4)
		sides.append(signf(across))
	assert_ne(sides[0], sides[1], "one berth on each side")


func test_height_sign_and_shore_radius() -> void:
	for type: IslandData.Type in [
		IslandData.Type.HARBOR, IslandData.Type.CAY, IslandData.Type.HIGH
	]:
		var isl: Island = _island(_data(type))
		var c := Vector2(250.0, -400.0)
		for k: int in 36:
			var th: float = TAU * k / 36.0
			var dir := Vector2(sin(th), -cos(th))
			var r: float = isl.shore_radius_at(th)
			for f: float in [0.05, 0.3, 0.6, 0.9]:
				assert_gt(isl.height_at(c + dir * r * f), 0.0, "land inside the shore")
			assert_gt(isl.height_at(c + dir * (r - 1.0)), 0.0)
			for f: float in [1.1, 1.4, 1.8]:
				assert_lt(isl.height_at(c + dir * r * f), 0.0, "water outside the shore")
			assert_lt(isl.height_at(c + dir * (r + 1.0)), 0.0)


func test_shelf() -> void:
	var isl: Island = _island(_data(IslandData.Type.CAY))
	var c := Vector2(250.0, -400.0)
	var r: float = isl.shore_radius_at(1.0)
	var dir := Vector2(sin(1.0), -cos(1.0))
	assert_almost_eq(isl.height_at(c + dir * r * 1.3), -6.0, 0.5)
	assert_almost_eq(isl.height_at(c + dir * r * 1.8), -20.0, 0.5)


func test_triangle_budget() -> void:
	for type: IslandData.Type in [
		IslandData.Type.HARBOR, IslandData.Type.CAY, IslandData.Type.HIGH
	]:
		var isl: Island = _island(_data(type))
		assert_lte(isl.terrain_triangle_count(), 6000, "terrain")
		assert_lte(isl.triangle_count(), 60000, "whole island at High")
		gut.p(
			(
				"type %d: terrain %d, island %d"
				% [type, isl.terrain_triangle_count(), isl.triangle_count()]
			)
		)


func test_palm_lod_triangles() -> void:
	var hi: int = LowPoly.triangle_count(Flora.palm_mesh(5, 0.3, false))
	var lo: int = LowPoly.triangle_count(Flora.palm_mesh(5, 0.3, true))
	assert_lte(float(lo), hi * 0.4, "far palm has ≤ 40% of the triangles")


func test_types() -> void:
	var cay: Island = _island(_data(IslandData.Type.CAY))
	assert_eq(cay.docks().size(), 0, "a cay has no dock")
	assert_null(cay.get_node_or_null(^"Buildings"))
	var quiet_data: IslandData = _data(IslandData.Type.HARBOR)
	quiet_data.village = false
	var quiet: Island = _island(quiet_data)
	assert_eq(quiet.docks().size(), 1)
	assert_null(quiet.get_node_or_null(^"MooredBoat1"), "no moorings without a village")
	var harbor: Island = _island(_data(IslandData.Type.HARBOR))
	assert_not_null(harbor.get_node_or_null(^"MooredBoat1"), "a village harbour has a moored boat")
	var high_data: IslandData = _data(IslandData.Type.HIGH)
	high_data.dock_ids = []
	var high: Island = _island(high_data)
	assert_eq(high.docks().size(), 0, "a high island's dock is optional")
	var peak: float = -INF
	for x: int in range(-150, 151, 10):
		for z: int in range(-150, 151, 10):
			peak = maxf(peak, high.height_at(Vector2(250.0 + x, -400.0 + z)))
	assert_between(peak, 50.0, 125.0, "volcanic peak")


func test_moored_boats_off_the_dock() -> void:
	var isl: Island = _island(_data(IslandData.Type.HARBOR))
	var dd: DockData = isl.docks()[0]
	var head := Vector3(dd.position.x, 0.0, dd.position.y)
	var n: int = 0
	for c: Node in isl.get_children():
		if String(c.name).begins_with("MooringBuoy"):
			n += 1
			var w: Vector3 = isl.transform * (c as Node3D).position
			var d: float = Vector2(w.x - head.x, w.z - head.z).length()
			assert_between(d, 40.0, 80.0, "mooring 40–80 m off the dock")
	assert_between(n, 1, 2)


func test_no_collision_nodes() -> void:
	for type: IslandData.Type in [
		IslandData.Type.HARBOR, IslandData.Type.CAY, IslandData.Type.HIGH
	]:
		var isl: Island = _island(_data(type))
		assert_eq(_physics_nodes(isl), 0)


func _physics_nodes(n: Node) -> int:
	var count: int = 1 if (n is CollisionShape3D or n is PhysicsBody3D) else 0
	for c: Node in n.get_children():
		count += _physics_nodes(c)
	return count
