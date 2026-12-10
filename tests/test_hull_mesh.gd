extends GutTest
## Hull mesh (ticket 79): closed, watertight, outward facing, within the physics dimensions.

const MERGE: float = 0.001


func _hull_arrays() -> Dictionary:
	var root := Node3D.new()
	HullMesh.build(root)
	var mi: MeshInstance3D = root.get_node("Hull")
	# Ticket 87: one surface per colour region; the hull is all of them together.
	var all := PackedVector3Array()
	var tris: Array[PackedVector3Array] = []
	for sfc in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(sfc)
		var raw: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		all.append_array(raw)
		var idx := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			idx = arrays[Mesh.ARRAY_INDEX]
		if idx.is_empty():
			for i in range(0, raw.size() - 2, 3):
				tris.append(PackedVector3Array([raw[i], raw[i + 1], raw[i + 2]]))
		else:
			for i in range(0, idx.size() - 2, 3):
				tris.append(PackedVector3Array([raw[idx[i]], raw[idx[i + 1]], raw[idx[i + 2]]]))
	root.free()
	return {"verts": all, "tris": tris}


func _key(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x / MERGE), roundi(v.y / MERGE), roundi(v.z / MERGE))


func test_watertight() -> void:
	var tris: Array = _hull_arrays()["tris"]
	var edges: Dictionary = {}
	for t: PackedVector3Array in tris:
		for e in 3:
			var a: Vector3i = _key(t[e])
			var b: Vector3i = _key(t[(e + 1) % 3])
			var directed: Array = [a, b]
			var rev: Array = [b, a]
			edges[directed] = int(edges.get(directed, 0)) + 1
			if not edges.has(rev):
				edges[rev] = 0
	var bad: int = 0
	for e: Array in edges:
		# A closed oriented surface: each directed edge once, its reverse once.
		if int(edges[e]) != 1 or int(edges[[e[1], e[0]]]) != 1:
			bad += 1
	assert_eq(bad, 0, "edges not shared by exactly two consistently wound triangles")


func test_normals_point_outward() -> void:
	var tris: Array = _hull_arrays()["tris"]
	var volume: float = 0.0
	for t: PackedVector3Array in tris:
		volume += t[0].dot((t[1] - t[0]).cross(t[2] - t[0])) / 6.0
	# Godot front faces are clockwise: outward-facing triangles give negative signed volume.
	assert_lt(volume, 0.0, "hull is wound inside out")
	assert_gt(absf(volume), 8.0, "hull encloses a plausible volume")


func test_bow_closed() -> void:
	var verts: PackedVector3Array = _hull_arrays()["verts"]
	var n: int = 0
	for v in verts:
		if v.z < -4.8:
			n += 1
			assert_lt(absf(v.x), 0.01, "bow vertex off the centreline")
	assert_gt(n, 0)


func test_bounds_and_triangle_count() -> void:
	var data: Dictionary = _hull_arrays()
	var verts: PackedVector3Array = data["verts"]
	var low: float = 100.0
	for v in verts:
		assert_lte(absf(v.x), 1.78)
		assert_gte(v.z, -4.9001)
		assert_lte(v.z, 4.9001)
		low = minf(low, v.y)
	assert_gt(low, -1.0)
	var count: int = (data["tris"] as Array).size()
	assert_between(count, 400, 900)


func test_attachments() -> void:
	var bt: BoatType = BoatTypes.default_type()
	var verts: PackedVector3Array = _hull_arrays()["verts"]
	var best: float = 100.0
	for v in verts:
		best = minf(best, v.distance_to(bt.jib_tack))
	assert_lte(best, 0.05, "jib tack is not at the stemhead")
	# The mast base is inside the deck outline.
	var half: float = 0.0
	for i in bt.stations.size() - 1:
		var a: Vector4 = bt.stations[i]
		var b: Vector4 = bt.stations[i + 1]
		if bt.mast_z >= a.x and bt.mast_z <= b.x:
			half = lerpf(a.y, b.y, (bt.mast_z - a.x) / (b.x - a.x))
	assert_gt(half, 1.0)
