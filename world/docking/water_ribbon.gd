class_name WaterRibbon
extends MeshInstance3D
## A thin flat ribbon along a polyline whose vertices ride the water (Waves.height), drawn with
## shaders/dock_ring.gdshader (ticket 23): the dock zone ring, the marina gate line, the docking
## path and the berth outline. Parts over land are hidden (vertex alpha 0). rebuild() every
## frame while visible.

const SHADER := preload("res://shaders/dock_ring.gdshader")
const LIFT_M: float = 0.06  # above the water surface

var points: PackedVector2Array = PackedVector2Array()
var closed: bool = false
var width: float = 1.2
## UV.x per metre: dash periods per metre of ribbon (or set dashes for a closed ring).
var dash_per_m: float = 1.0 / 3.0
var dashes: int = 0  # > 0: exactly this many dash periods around a closed ring

var _mat: ShaderMaterial
var _mesh := ArrayMesh.new()


func _init() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	mesh = _mesh
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func set_color(c: Color) -> void:
	_mat.set_shader_parameter(&"color", c)


func set_alpha(a: float) -> void:
	_mat.set_shader_parameter(&"alpha", a)


func set_duty(d: float) -> void:
	_mat.set_shader_parameter(&"duty", d)


## Rebuilds the ribbon on the water as it is now (world space: keep this node at the origin).
func rebuild() -> void:
	_mesh.clear_surfaces()
	var n: int = points.size()
	if n < 2:
		return
	var total: float = 0.0
	var cum := PackedFloat32Array()
	cum.resize(n + (1 if closed else 0))
	for i: int in range(1, cum.size()):
		total += points[i % n].distance_to(points[i - 1])
		cum[i] = total
	var uv_scale: float = dash_per_m
	if dashes > 0 and total > 0.0:
		uv_scale = float(dashes) / total
	var land: bool = Seabed.has_region()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var count: int = cum.size()
	for i: int in count:
		var p: Vector2 = points[i % n]
		var a: Vector2 = points[(i - 1 + n) % n] if (closed or i > 0) else p
		var b: Vector2 = points[(i + 1) % n] if (closed or i < n - 1) else p
		var t: Vector2 = (b - a).normalized()
		var side := Vector2(-t.y, t.x) * width * 0.5
		var y: float = Waves.height(p) + LIFT_M
		var c := Color(1, 1, 1, 0.0 if land and Seabed.is_land(p) else 1.0)
		verts.append(Vector3(p.x - side.x, y, p.y - side.y))
		verts.append(Vector3(p.x + side.x, y, p.y + side.y))
		uvs.append(Vector2(cum[i] * uv_scale, 0.0))
		uvs.append(Vector2(cum[i] * uv_scale, 1.0))
		cols.append(c)
		cols.append(c)
	var idx := PackedInt32Array()
	for i: int in count - 1:
		var k: int = i * 2
		idx.append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Evenly spaced points on a circle (world x, z).
static func circle(center: Vector2, radius: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in n:
		var a: float = TAU * float(i) / float(n)
		out.append(center + Vector2(sin(a), -cos(a)) * radius)
	return out


## A small white float (low-poly ball) for rings and gate lines.
static func make_float() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.22
	s.height = 0.44
	s.radial_segments = 8
	s.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.96, 0.96, 0.94)
	mat.roughness = 0.6
	s.material = mat
	m.mesh = s
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


## Floats grow with distance beyond float_min_scale_m so they stay a few pixels big.
static func far_scale(cam: Camera3D, at: Vector3, c: DockingConfig) -> float:
	if cam == null:
		return 1.0
	return maxf(1.0, cam.global_position.distance_to(at) / maxf(c.float_min_scale_m, 1.0))


## The zone label's scale: at least label_min_px tall on screen (0.6 m text up close).
static func label_scale(cam: Camera3D, at: Vector3, c: DockingConfig) -> float:
	if cam == null:
		return 1.0
	var d: float = cam.global_position.distance_to(at)
	var vh: float = cam.get_viewport().get_visible_rect().size.y
	var m_per_px: float = 2.0 * d * tan(deg_to_rad(cam.fov) * 0.5) / maxf(vh, 1.0)
	return maxf(1.0, c.label_min_px * m_per_px / maxf(c.label_text_m, 1e-3))
