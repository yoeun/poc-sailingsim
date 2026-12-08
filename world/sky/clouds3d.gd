class_name Clouds3D
extends Node3D
## Low-poly 3D cloud puffs (ticket 15): 40 clusters of 3-7 flat shaded icospheres (2
## subdivisions), one MultiMesh draw call, wrapped around the camera within +-900 m (a cluster
## leaving the box re-enters on the other side, shrunk to nothing at the edge so it never pops),
## 600-1,200 m up, 80-250 m across, drifting with the wind. The visible cluster count is
## round(max_clusters x cloud cover); a cluster fades in and out by scale as the cover changes.
## Lit colours come from SkyController (sun colour, time of day, overcast, darkness).

const CLUSTERS: int = 40
const BOX_M: float = 900.0
const EDGE_FADE_M: float = 150.0
const HEIGHT_MIN_M: float = 600.0
const HEIGHT_MAX_M: float = 1200.0
const SIZE_MIN_M: float = 80.0
const SIZE_MAX_M: float = 250.0
const PUFFS_MIN: int = 3
const PUFFS_MAX: int = 7
const FLATTEN: float = 0.6  # puff height / width
const DRIFT_FACTOR: float = 0.5  # of the 10 m wind (they move slower than the sea level wind)
const SEED_VALUE: int = 15
const SHADER: Shader = preload("res://shaders/clouds3d.gdshader")

## Settings presets (ticket 52) cap the visible clusters: 20, 30, 40 or 30.
var max_clusters: int = CLUSTERS

var _mmi: MultiMeshInstance3D
var _mm: MultiMesh
var _mat: ShaderMaterial
var _base: PackedVector2Array = PackedVector2Array()  # cluster centre xz (box coordinates)
var _height: PackedFloat32Array = PackedFloat32Array()
var _first: PackedInt32Array = PackedInt32Array()  # first puff of each cluster
var _count: PackedInt32Array = PackedInt32Array()
var _puff_pos: PackedVector3Array = PackedVector3Array()  # offset from the cluster centre
var _puff_size: PackedFloat32Array = PackedFloat32Array()  # radius
var _drift: Vector2 = Vector2.ZERO
var _cover: float = 0.0


func _ready() -> void:
	_build()
	_apply_setting()
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.disconnect(_on_settings_changed)


func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "graphics":
		_apply_setting()


## Settings graphics/clouds (ticket 52): the most clusters shown.
func _apply_setting() -> void:
	max_clusters = clampi(int(Settings.get_value("graphics", "clouds", CLUSTERS)), 0, CLUSTERS)


## Cluster count that is fully visible at this cloud cover.
func visible_clusters(cover: float) -> int:
	return clampi(roundi(float(max_clusters) * cover), 0, mini(max_clusters, CLUSTERS))


func set_cover(cover: float) -> void:
	_cover = clampf(cover, 0.0, 1.0)


## Colours and the sun direction for the shader.
func set_light(lit: Color, shade: Color, rim: Color, sun_dir: Vector3) -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("lit_color", lit)
	_mat.set_shader_parameter("shade_color", shade)
	_mat.set_shader_parameter("rim_color", rim)
	_mat.set_shader_parameter("sun_dir", sun_dir)


## Moves the clusters with the wind (m/s, xz) and wraps them around the camera.
func advance(dt: float, wind: Vector2, cam: Vector3) -> void:
	_drift += wind * DRIFT_FACTOR * dt
	_place(cam)


## Where cluster i is now, relative to the camera on the ground plane: always inside the box.
func cluster_rel(i: int, cam: Vector3) -> Vector2:
	return Vector2(
		wrapf(_base[i].x + _drift.x - cam.x + BOX_M, 0.0, 2.0 * BOX_M) - BOX_M,
		wrapf(_base[i].y + _drift.y - cam.z + BOX_M, 0.0, 2.0 * BOX_M) - BOX_M
	)


## Height of cluster i, metres.
func cluster_height(i: int) -> float:
	return _height[i]


## Number of instances drawn now (tests).
func drawn_instances() -> int:
	return _mm.visible_instance_count if _mm != null else 0


func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED_VALUE
	var total: int = 0
	for _i in CLUSTERS:
		_base.append(Vector2(rng.randf_range(-BOX_M, BOX_M), rng.randf_range(-BOX_M, BOX_M)))
		_height.append(rng.randf_range(HEIGHT_MIN_M, HEIGHT_MAX_M))
		var size: float = rng.randf_range(SIZE_MIN_M, SIZE_MAX_M)
		var n: int = rng.randi_range(PUFFS_MIN, PUFFS_MAX)
		_first.append(total)
		_count.append(n)
		for j in n:
			var a: float = rng.randf() * TAU
			var r: float = size * 0.5 * sqrt(rng.randf())
			if j == 0:
				r = 0.0
			_puff_pos.append(Vector3(cos(a) * r, rng.randf_range(-0.1, 0.12) * size, sin(a) * r))
			_puff_size.append(size * rng.randf_range(0.22, 0.4) * (1.0 if j == 0 else 0.85))
		total += n
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = icosphere(2)
	_mm.instance_count = total
	_mm.visible_instance_count = 0
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Puffs"
	_mmi.multimesh = _mm
	_mmi.material_override = _mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.extra_cull_margin = 16384.0
	_mmi.top_level = true
	add_child(_mmi)
	_place(Vector3.ZERO)


func _place(cam: Vector3) -> void:
	if _mm == null:
		return
	var target: float = float(max_clusters) * _cover
	var i: int = 0
	var puffs: int = 0
	while i < CLUSTERS and float(i) < target and i < max_clusters:
		var presence: float = clampf(target - float(i), 0.0, 1.0)
		var rel: Vector2 = cluster_rel(i, cam)
		var edge: float = clampf((BOX_M - maxf(absf(rel.x), absf(rel.y))) / EDGE_FADE_M, 0.0, 1.0)
		var s: float = smoothstep(0.0, 1.0, presence) * smoothstep(0.0, 1.0, edge)
		for j in _count[i]:
			var k: int = _first[i] + j
			var size: float = maxf(_puff_size[k] * s, 0.001)
			var basis := Basis.from_scale(Vector3(size, size * FLATTEN, size))
			var o: Vector3 = _puff_pos[k] * s
			_mm.set_instance_transform(
				puffs,
				Transform3D(
					basis, Vector3(cam.x + rel.x + o.x, _height[i] + o.y, cam.z + rel.y + o.z)
				)
			)
			puffs += 1
		i += 1
	_mm.visible_instance_count = puffs


## A unit icosphere with flat (per face) normals.
static func icosphere(subdivisions: int) -> ArrayMesh:
	var t: float = (1.0 + sqrt(5.0)) * 0.5
	var v: Array[Vector3] = [
		Vector3(-1, t, 0),
		Vector3(1, t, 0),
		Vector3(-1, -t, 0),
		Vector3(1, -t, 0),
		Vector3(0, -1, t),
		Vector3(0, 1, t),
		Vector3(0, -1, -t),
		Vector3(0, 1, -t),
		Vector3(t, 0, -1),
		Vector3(t, 0, 1),
		Vector3(-t, 0, -1),
		Vector3(-t, 0, 1),
	]
	for i in v.size():
		v[i] = v[i].normalized()
	var f: Array[int] = [
		0,
		11,
		5,
		0,
		5,
		1,
		0,
		1,
		7,
		0,
		7,
		10,
		0,
		10,
		11,
		1,
		5,
		9,
		5,
		11,
		4,
		11,
		10,
		2,
		10,
		7,
		6,
		7,
		1,
		8,
		3,
		9,
		4,
		3,
		4,
		2,
		3,
		2,
		6,
		3,
		6,
		8,
		3,
		8,
		9,
		4,
		9,
		5,
		2,
		4,
		11,
		6,
		2,
		10,
		8,
		6,
		7,
		9,
		8,
		1,
	]
	for _s in subdivisions:
		var nf: Array[int] = []
		var cache: Dictionary = {}
		for i in range(0, f.size(), 3):
			var a: int = f[i]
			var b: int = f[i + 1]
			var c: int = f[i + 2]
			var ab: int = _mid(v, cache, a, b)
			var bc: int = _mid(v, cache, b, c)
			var ca: int = _mid(v, cache, c, a)
			nf.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		f = nf
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in range(0, f.size(), 3):
		var p0: Vector3 = v[f[i]]
		var p1: Vector3 = v[f[i + 1]]
		var p2: Vector3 = v[f[i + 2]]
		var n: Vector3 = ((p1 - p0).cross(p2 - p0)).normalized()
		if n.dot(p0 + p1 + p2) < 0.0:
			n = -n  # the outward face normal
		if ((p1 - p0).cross(p2 - p0)).dot(n) > 0.0:  # Godot's front faces are clockwise
			var tmp: Vector3 = p1
			p1 = p2
			p2 = tmp
		verts.append_array([p0, p1, p2])
		norms.append_array([n, n, n])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _mid(v: Array[Vector3], cache: Dictionary, a: int, b: int) -> int:
	var key: int = mini(a, b) * 100000 + maxi(a, b)
	if cache.has(key):
		return cache[key]
	v.append(((v[a] + v[b]) * 0.5).normalized())
	cache[key] = v.size() - 1
	return v.size() - 1
