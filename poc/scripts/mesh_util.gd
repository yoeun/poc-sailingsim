## Helpers for flat shaded, vertex coloured low poly meshes.
extends RefCounted

static var _material: StandardMaterial3D


## One shared material: vertex colours, double sided, matte.
static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.roughness = 0.85
	return _material


static func solid(color: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Adds one triangle with a face normal (Godot's front faces wind clockwise).
static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_color(color)
		st.add_vertex(v)


static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tri(st, a, b, c, color)
	tri(st, a, c, d, color)


## Rebuilds a primitive mesh (box, cylinder...) with flat faces and one colour.
static func flat(mesh: Mesh, color: Color) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if idx.is_empty():
		for i in range(0, verts.size() - 2, 3):
			tri(st, verts[i], verts[i + 1], verts[i + 2], color)
	else:
		for i in range(0, idx.size() - 2, 3):
			tri(st, verts[idx[i]], verts[idx[i + 1]], verts[idx[i + 2]], color)
	var out := st.commit()
	out.surface_set_material(0, material())
	return out


static func instance(mesh: Mesh, color: Color, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = flat(mesh, color)
	mi.position = pos
	return mi


## Adds a triangle to an ImmediateMesh surface that is already begun.
static func im_tri(im: ImmediateMesh, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	im.surface_set_normal(n)
	im.surface_add_vertex(a)
	im.surface_set_normal(n)
	im.surface_add_vertex(b)
	im.surface_set_normal(n)
	im.surface_add_vertex(c)
