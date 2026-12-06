class_name SquallVisual
extends Node3D
## The look of one squall cell (ticket 17), a child of Squalls placed at the cell's centre at sea
## level: a dark flat cloud base (a low-poly disc, #3b4650, 500 m up, a little wider than the
## cell, soft at its rim) and rain curtains (two lumpy rings of tall quads, at 0.9 and 0.6 of the
## radius, in dark grey streaks from the cloud base to the water). The outlines are lumpy so the
## cell does not read as a cylinder. Neither is fogged, so the cell shows as a dark mass from as
## far as the camera sees (its far plane, 4 km) even in rain fog. Both darken with the light of
## the day (Weather.day_ambient).

const BASE_COLOR := Color("#3b4650")
const BASE_HEIGHT_M: float = 500.0
const BASE_SEGMENTS: int = 28
const BASE_WIDER: float = 1.12  # the cloud base reaches past the rain
const BASE_ALPHA_CENTRE: float = 1.0
const BASE_ALPHA_RIM: float = 0.7
const CURTAIN_QUADS: int = 48
const CURTAIN_RINGS: Array[float] = [0.9, 0.6]  # of the cell's radius
const MIN_TINT: float = 0.25

var base: MeshInstance3D
var curtain: MeshInstance3D

var _base_mat: StandardMaterial3D
var _curtain_mat: ShaderMaterial


## Builds the meshes for a cell of this radius (m).
func build(radius: float) -> void:
	_base_mat = StandardMaterial3D.new()
	_base_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_base_mat.vertex_color_use_as_albedo = true
	_base_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_base_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_base_mat.disable_fog = true
	base = MeshInstance3D.new()
	base.name = "CloudBase"
	base.mesh = _base_mesh(radius * BASE_WIDER)
	base.material_override = _base_mat
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	base.extra_cull_margin = 2000.0
	add_child(base)
	_curtain_mat = ShaderMaterial.new()
	_curtain_mat.shader = preload("res://shaders/squall_curtain.gdshader")
	curtain = MeshInstance3D.new()
	curtain.name = "RainCurtain"
	curtain.mesh = _curtain_mesh(radius)
	curtain.material_override = _curtain_mat
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	curtain.extra_cull_margin = 2000.0
	add_child(curtain)
	_apply_tint()


func _process(_delta: float) -> void:
	_apply_tint()


func _apply_tint() -> void:
	var wx: Weather = Weather.main
	var tint: float = clampf(wx.day_ambient if wx != null else 1.0, MIN_TINT, 1.0)
	_curtain_mat.set_shader_parameter("tint", tint)
	_base_mat.albedo_color = Color(tint, tint, tint, 1.0)


## The outline's radius factor at angle a (radians) for a ring with this phase: 0.78 to 1.2.
static func lump(a: float, phase: float) -> float:
	return (
		1.0 + 0.1 * sin(3.0 * a + phase) + 0.06 * sin(5.0 * a + 2.1 * phase) + 0.04 * sin(9.0 * a)
	)


## A fan of triangles facing down: the centre opaque, the rim soft, the outline lumpy.
static func _base_mesh(radius: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.append(Vector3(0.0, BASE_HEIGHT_M, 0.0))
	cols.append(Color(BASE_COLOR, BASE_ALPHA_CENTRE))
	for i in BASE_SEGMENTS:
		var a: float = TAU * float(i) / float(BASE_SEGMENTS)
		var r: float = radius * lump(a, 0.7)
		verts.append(Vector3(cos(a) * r, BASE_HEIGHT_M, sin(a) * r))
		cols.append(Color(BASE_COLOR, BASE_ALPHA_RIM))
	for i in BASE_SEGMENTS:
		idx.append(0)
		idx.append(1 + (i + 1) % BASE_SEGMENTS)
		idx.append(1 + i)
	return _mesh(verts, idx, cols, PackedVector2Array())


## Rings of vertical quads (UV.x 0..1 once round each ring, UV.y 0 at the top), with outward
## normals so the shader can soften the silhouette.
static func _curtain_mesh(radius: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for ring in CURTAIN_RINGS.size():
		var phase: float = 0.7 + 1.9 * float(ring)
		for i in CURTAIN_QUADS:
			var f0: float = float(i) / float(CURTAIN_QUADS)
			var f1: float = float(i + 1) / float(CURTAIN_QUADS)
			var n0 := Vector3(cos(TAU * f0), 0.0, sin(TAU * f0))
			var n1 := Vector3(cos(TAU * f1), 0.0, sin(TAU * f1))
			var p0: Vector3 = n0 * radius * CURTAIN_RINGS[ring] * lump(TAU * f0, phase)
			var p1: Vector3 = n1 * radius * CURTAIN_RINGS[ring] * lump(TAU * f1, phase)
			var k: int = verts.size()
			verts.append(p0 + Vector3(0.0, BASE_HEIGHT_M, 0.0))
			verts.append(p1 + Vector3(0.0, BASE_HEIGHT_M, 0.0))
			verts.append(p1)
			verts.append(p0)
			var u0: float = f0 + float(ring) * 0.37  # the rings' streaks and patches differ
			var u1: float = f1 + float(ring) * 0.37
			uvs.append(Vector2(u0, 0.0))
			uvs.append(Vector2(u1, 0.0))
			uvs.append(Vector2(u1, 1.0))
			uvs.append(Vector2(u0, 1.0))
			normals.append_array(PackedVector3Array([n0, n1, n1, n0]))
			idx.append_array(PackedInt32Array([k, k + 1, k + 2, k, k + 2, k + 3]))
	return _mesh(verts, idx, PackedColorArray(), uvs, normals)


static func _mesh(
	verts: PackedVector3Array,
	idx: PackedInt32Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array,
	normals: PackedVector3Array = PackedVector3Array()
) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	if not cols.is_empty():
		arrays[Mesh.ARRAY_COLOR] = cols
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not normals.is_empty():
		arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
