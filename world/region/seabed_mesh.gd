class_name SeabedMesh
extends Node3D
## The visible sea floor (ticket 54), built from Seabed's depth and bottom images at load so it
## matches Seabed exactly: 500 m chunks, each a grid at 10 m with LOD grids at 20 m and 40 m
## (switched at 400 m and 1,200 m from the camera). Chunks deeper than 30 m everywhere are
## skipped (never seen through the water). Flat shaded, coloured by bottom type, no shadows.
## Later diving and fishing build on this mesh and on Seabed.

signal built

const SHADER: Shader = preload("res://shaders/seabed.gdshader")
const CHUNK_M: float = 500.0
const SPACING_M: Array[float] = [10.0, 20.0, 40.0]
const LOD_SWITCH_M: Array[float] = [400.0, 1200.0]
const SKIP_DEPTH_M: float = 30.0
const LAND_Y: float = -0.2  # land and the shallowest water sit this far below the island mesh
const SKIRT_M: float = 4.0
const CORAL_NOISE: float = 0.1  # ± brightness per triangle
const C_SAND := Color("#e3d3a0")
const C_MUD := Color("#8a7a5a")
const C_CORAL := Color("#c98a7a")
const C_ROCK := Color("#6f6a64")
const C_WEED := Color("#5e7d4a")

var build_ms: float = 0.0  # wall time of the last build (worker + main thread)
var chunk_count: int = 0  # chunks drawn (not skipped)

var _task: int = -1
var _arrays: Array = []  # per chunk: [centre: Vector3, lod arrays: Array[Array]]
var _t0: int = 0


## Starts the build on a worker thread; `built` fires when the meshes are in.
func build_async() -> void:
	_t0 = Time.get_ticks_msec()
	_task = WorkerThreadPool.add_task(_compute, false, "SeabedMesh")
	set_process(true)


## Builds on this thread (tests and tools).
func build_now() -> void:
	_t0 = Time.get_ticks_msec()
	_compute()
	_finish()


func is_built() -> bool:
	return _task == -1 and chunk_count > 0


func _ready() -> void:
	set_process(_task != -1)


func _process(_delta: float) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		set_process(false)
		_finish()


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Vertex height at world point p: −(depth below MSL at tide 0), land clamped to LAND_Y.
static func vertex_y(p: Vector2) -> float:
	return minf(-(Seabed.depth_below_lat(p) + Seabed.datum_m()), LAND_Y)


static func bottom_color(code: int) -> Color:
	match code:
		Seabed.CODE_MUD:
			return C_MUD
		Seabed.CODE_CORAL:
			return C_CORAL
		Seabed.CODE_ROCK:
			return C_ROCK
		Seabed.CODE_WEED:
			return C_WEED
	return C_SAND


func _compute() -> void:
	_arrays = []
	if not Seabed.has_region():
		return
	var r: Rect2 = Seabed.rect()
	var nx: int = ceili(r.size.x / CHUNK_M)
	var ny: int = ceili(r.size.y / CHUNK_M)
	var n0: int = roundi(CHUNK_M / SPACING_M[0]) + 1
	for cy: int in ny:
		for cx: int in nx:
			var o: Vector2 = r.position + Vector2(cx, cy) * CHUNK_M
			var ys := PackedFloat32Array()
			ys.resize(n0 * n0)
			var shallow: bool = false
			for j: int in n0:
				for i: int in n0:
					var y: float = vertex_y(o + Vector2(i, j) * SPACING_M[0])
					ys[j * n0 + i] = y
					if y > -SKIP_DEPTH_M:
						shallow = true
			if not shallow:
				continue
			var centre := Vector3(o.x + CHUNK_M * 0.5, 0.0, o.y + CHUNK_M * 0.5)
			var lods: Array = []
			for k: int in SPACING_M.size():
				lods.append(_grid_arrays(o, centre, ys, n0, k, cy * nx + cx))
			_arrays.append([centre, lods])


## One LOD grid (k = 0: the 10 m grid's own heights; coarser LODs sample Seabed at their own
## spacing, which divides the chunk evenly), coloured by the bottom under each cell. The
## triangles share vertices; the shader shades them flat (face normal, provoking-vertex colour).
func _grid_arrays(
	o: Vector2, centre: Vector3, ys: PackedFloat32Array, n0: int, k: int, seed: int
) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7 + k
	var n: int = n0 if k == 0 else roundi(CHUNK_M / SPACING_M[k]) + 1
	var sp: float = CHUNK_M / (n - 1)
	var verts := PackedVector3Array()
	verts.resize(n * n)
	var cols := PackedColorArray()
	cols.resize(n * n)
	for j: int in n:
		for i: int in n:
			var x: float = o.x + i * sp
			var z: float = o.y + j * sp
			var y: float = ys[j * n0 + i] if k == 0 else vertex_y(Vector2(x, z))
			verts[j * n + i] = Vector3(x - centre.x, y, z - centre.z)
			var code: int = Seabed.bottom_code(Vector2(x + sp * 0.5, z + sp * 0.5))
			var col: Color = bottom_color(code)
			if code == Seabed.CODE_CORAL:
				var f: float = 1.0 + rng.randf_range(-CORAL_NOISE, CORAL_NOISE)
				col = Color(col.r * f, col.g * f, col.b * f)
			cols[j * n + i] = col
	for e: int in _perimeter(n):  # skirt: hides cracks where neighbouring LODs differ
		verts.append(verts[e] + Vector3.DOWN * SKIRT_M)
		cols.append(cols[e])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = _indices(n)
	return arr


## Two triangles per cell, the diagonal alternating, the cell's own corner first (it is the
## provoking vertex that colours the triangle).
static func _indices(n: int) -> PackedInt32Array:
	var idx := PackedInt32Array()
	idx.resize((n - 1) * (n - 1) * 6)
	var k: int = 0
	for j: int in n - 1:
		for i: int in n - 1:
			var a: int = j * n + i
			var b: int = a + 1
			var c: int = a + n
			var d: int = c + 1
			var tri: PackedInt32Array = [a, c, b, d, b, c]
			if (i + j) % 2 == 1:
				tri = [a, c, d, b, a, d]
			for t: int in 6:
				idx[k + t] = tri[t]
			k += 6
	var per: PackedInt32Array = _perimeter(n)
	var m: int = per.size()
	for e: int in m:
		var a: int = per[e]
		var b: int = per[(e + 1) % m]
		var a2: int = n * n + e
		var b2: int = n * n + (e + 1) % m
		idx.append_array(PackedInt32Array([a, b, b2, a, b2, a2]))
	return idx


## Grid indices around the edge: top row west to east, east column north to south, bottom row
## east to west, west column south to north.
static func _perimeter(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i: int in n - 1:
		out.append(i)
	for j: int in n - 1:
		out.append(j * n + n - 1)
	for i: int in range(n - 1, 0, -1):
		out.append((n - 1) * n + i)
	for j: int in range(n - 1, 0, -1):
		out.append(j * n)
	return out


func _finish() -> void:
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	chunk_count = 0
	for entry: Array in _arrays:
		var centre: Vector3 = entry[0]
		var lods: Array = entry[1]
		for k: int in lods.size():
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lods[k])
			var mi := MeshInstance3D.new()
			mi.name = "Chunk%d_LOD%d" % [chunk_count, k]
			mi.mesh = mesh
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = centre
			mi.visibility_range_begin = 0.0 if k == 0 else LOD_SWITCH_M[k - 1]
			mi.visibility_range_end = LOD_SWITCH_M[k] if k < LOD_SWITCH_M.size() else 0.0
			add_child(mi)
		chunk_count += 1
	_arrays = []
	build_ms = Time.get_ticks_msec() - _t0
	built.emit()
