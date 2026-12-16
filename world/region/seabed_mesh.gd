class_name SeabedMesh
extends Node3D
## The visible sea floor (#79), built from Seabed's depth and bottom images at load so it
## matches Seabed exactly: 500 m chunks, each a grid at 10 m with LOD grids at 20 m and 40 m
## (switched at 400 m and 1,200 m from the camera). Chunks deeper than 30 m everywhere at
## the lowest tide are skipped: the sea is opaque there (skip_y()). The floor of the others is
## whole, however deep: a low view looks through the shallows far out under the deep (#117); the
## shader gives the pixels under opaque water no colours. Coloured by bottom type, no shadows.
## Later diving and fishing build on this mesh and on Seabed. #73: each seabed patch is
## its own grid at PATCH_SPACING_M (with a skirt); the region grids leave out the cells inside it.
## Issue #106: the shader gets the region's (and each patch's) depth and bottom maps as textures,
## for smooth normals and per-pixel bottom blending (no 10 m grid shows); the vertex colours stay
## as the fallback without maps. RegionData.seabed_look overrides the shader's look knobs.

signal built

const SHADER: Shader = preload("res://shaders/seabed.gdshader")
const CHUNK_M: float = 500.0
const SPACING_M: Array[float] = [10.0, 20.0, 40.0]
const LOD_SWITCH_M: Array[float] = [400.0, 1200.0]
const SKIP_DEPTH_M: float = 30.0  # ocean.gdshader: the sea is opaque from this depth on
const SKIP_MARGIN_M: float = 2.0
const OPAQUE_MARGIN_M: float = 5.0  # for waves that shift where the line of sight enters the water
const TIDE_STEP_M: float = 0.02
const LAND_Y: float = -0.2  # land and the shallowest water sit this far below the island mesh
const SKIRT_M: float = 4.0
const PATCH_SPACING_M: float = 1.0
const CORAL_NOISE: float = 0.1  # ± brightness per triangle
const C_SAND := Color("#e3d3a0")
const C_MUD := Color("#8a7a5a")
const C_CORAL := Color("#c98a7a")
const C_ROCK := Color("#6f6a64")
const C_WEED := Color("#5e7d4a")

static var _index_cache: Dictionary = {}  # n -> PackedInt32Array (_indices)

var build_ms: float = 0.0  # wall time of the last build (worker + main thread)
var chunk_count: int = 0  # chunks drawn (not skipped)
var patch_count: int = 0  # seabed patches drawn (#73)

var _task: int = -1
var _arrays: Array = []  # per chunk: [centre: Vector3, lod arrays: Array[Array]]
var _patches: Array[Rect2] = []
var _maps: Array[Dictionary] = []  # [0]: the region's map, then one per patch (_map_images)
var _look: Dictionary = {}  # RegionData.seabed_look of the region built
var _datum: float = 0.0
var _t0: int = 0
var _mats: Array[ShaderMaterial] = []
var _tide_sent: float = NAN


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


## True while the worker is still computing (#78: the loading screen waits for it).
func is_busy() -> bool:
	return _task != -1


func is_built() -> bool:
	return _task == -1 and chunk_count > 0


func _ready() -> void:
	set_process(_task != -1)


func _process(_delta: float) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_finish()
	if _task == -1 and not absf(Waves.tide_m - _tide_sent) < TIDE_STEP_M:
		_tide_sent = Waves.tide_m
		for m: ShaderMaterial in _mats:
			m.set_shader_parameter(&"tide_m", _tide_sent)


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Vertex height at world point p: −(depth below MSL at tide 0), land clamped to LAND_Y.
static func vertex_y(p: Vector2) -> float:
	return minf(-(Seabed.depth_below_lat(p) + Seabed.datum_m()), LAND_Y)


## A chunk wholly below this height (m, 0 = mean sea level) is not drawn: SKIP_DEPTH_M
## under the lowest tide, plus a margin (#117).
static func skip_y() -> float:
	return -(SKIP_DEPTH_M + Seabed.datum_m() + SKIP_MARGIN_M)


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
	_maps = []
	if not Seabed.has_region():
		return
	var r: Rect2 = Seabed.rect()
	_patches = Seabed.patch_rects()
	# Local copies (another World may clear the Seabed while this thread runs).
	var region: RegionData = Seabed.region
	_look = region.seabed_look if region != null else {}
	_datum = Seabed.datum_m()
	var gs: Vector2i = Seabed.grid_size()
	_maps = [
		_map_images(
			r.position,
			Seabed.grid_px_m(),
			gs,
			SPACING_M[0],
			Seabed.depth_lat_grid(),
			Seabed.bottom_grid()
		)
	]
	for pm: Dictionary in Seabed.patch_maps():
		_maps.append(
			_map_images(
				(pm["rect"] as Rect2).position,
				pm["px"],
				Vector2i(pm["w"], pm["h"]),
				PATCH_SPACING_M,
				pm["depth"],
				pm["bottom"]
			)
		)
	var nx: int = ceili(r.size.x / CHUNK_M)
	var ny: int = ceili(r.size.y / CHUNK_M)
	var n0: int = roundi(CHUNK_M / SPACING_M[0]) + 1
	var limit: float = skip_y()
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
					if y >= limit:
						shallow = true
			if not shallow:
				continue
			var centre := Vector3(o.x + CHUNK_M * 0.5, 0.0, o.y + CHUNK_M * 0.5)
			var lods: Array = []
			for k: int in SPACING_M.size():
				lods.append(_grid_arrays(o, centre, ys, n0, k, cy * nx + cx))
			_arrays.append([centre, lods])
	for k: int in _patches.size():
		_arrays.append(_patch_entry(_patches[k], 100000 + k))


## A map for the shader: depth below LAT (FORMAT_RF) and bottom codes (FORMAT_L8) as images,
## {} when the arrays do not match the size (cleared while this thread ran).
static func _map_images(
	o: Vector2,
	px: float,
	size: Vector2i,
	normal_step: float,
	depth: PackedFloat32Array,
	bottom: PackedByteArray
) -> Dictionary:
	var n: int = size.x * size.y
	if n <= 0 or depth.size() < n or bottom.size() < n:
		return {}
	return {
		"origin": o,
		"px": px,
		"normal_step": normal_step,
		"depth":
		Image.create_from_data(
			size.x, size.y, false, Image.FORMAT_RF, depth.slice(0, n).to_byte_array()
		),
		"bottom":
		Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, bottom.slice(0, n)),
	}


## The floor material for one map ({} : vertex colours and flat normals, as #79).
func _material(m: Dictionary, fine: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	_mats.append(mat)
	for key: Variant in _look:
		mat.set_shader_parameter(StringName(str(key)), _look[key])
	if m.is_empty():
		return mat
	mat.set_shader_parameter(&"has_map", true)
	mat.set_shader_parameter(&"map_depth", ImageTexture.create_from_image(m["depth"]))
	mat.set_shader_parameter(&"map_bottom", ImageTexture.create_from_image(m["bottom"]))
	mat.set_shader_parameter(&"map_origin", m["origin"])
	mat.set_shader_parameter(&"map_px", m["px"])
	mat.set_shader_parameter(&"normal_step_m", m["normal_step"])
	mat.set_shader_parameter(&"datum_m", _datum)
	mat.set_shader_parameter(&"opaque_depth_m", SKIP_DEPTH_M + OPAQUE_MARGIN_M)
	mat.set_shader_parameter(&"land_y", LAND_Y)
	if fine:  # a dive site's map draws its coral heads itself
		mat.set_shader_parameter(&"coral_head_mix", 0.0)
	return mat


## One patch at PATCH_SPACING_M (a single LOD, drawn at every distance).
func _patch_entry(pr: Rect2, seed: int) -> Array:
	var nx: int = roundi(pr.size.x / PATCH_SPACING_M) + 1
	var ny: int = roundi(pr.size.y / PATCH_SPACING_M) + 1
	var sx: float = pr.size.x / (nx - 1)
	var sy: float = pr.size.y / (ny - 1)
	var centre := Vector3(pr.get_center().x, 0.0, pr.get_center().y)
	var ys := PackedFloat32Array()
	ys.resize(nx * ny)
	var cols := PackedColorArray()
	cols.resize(nx * ny)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for j: int in ny:
		for i: int in nx:
			var x: float = pr.position.x + i * sx
			var z: float = pr.position.y + j * sy
			ys[j * nx + i] = vertex_y(Vector2(x, z))
			cols[j * nx + i] = _cell_color(Vector2(x + sx * 0.5, z + sy * 0.5), rng)
	var arrays: Array = _grid_mesh_arrays(
		pr.position, Vector2(sx, sy), centre, ys, cols, nx, ny, []
	)
	return [centre, [arrays], true]


## Bottom colour of the cell whose centre is c (coral with seeded brightness noise).
static func _cell_color(c: Vector2, rng: RandomNumberGenerator) -> Color:
	var code: int = Seabed.bottom_code(c)
	var col: Color = bottom_color(code)
	if code == Seabed.CODE_CORAL:
		var f: float = 1.0 + rng.randf_range(-CORAL_NOISE, CORAL_NOISE)
		col = Color(col.r * f, col.g * f, col.b * f)
	return col


## One LOD grid (k = 0: the 10 m grid's heights; coarser LODs take theirs from them, between points
## where the spacing does not divide the chunk evenly), coloured by the bottom under each cell. The
## triangles share vertices; the shader shades them flat (face normal, provoking-vertex colour).
func _grid_arrays(
	o: Vector2, centre: Vector3, ys: PackedFloat32Array, n0: int, k: int, seed: int
) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7 + k
	var n: int = n0 if k == 0 else roundi(CHUNK_M / SPACING_M[k]) + 1
	var sp: float = CHUNK_M / (n - 1)
	var gys: PackedFloat32Array = ys
	if k > 0:
		var every: float = float(n0 - 1) / float(n - 1)
		gys = PackedFloat32Array()
		gys.resize(n * n)
		for j: int in n:
			for i: int in n:
				gys[j * n + i] = _height_at(ys, n0, i * every, j * every)
	var cols := PackedColorArray()
	cols.resize(n * n)
	for j: int in n:
		for i: int in n:
			cols[j * n + i] = _cell_color(Vector2(o.x + (i + 0.5) * sp, o.y + (j + 0.5) * sp), rng)
	var holes: Array[Rect2] = []
	var chunk := Rect2(o, Vector2(CHUNK_M, CHUNK_M))
	for pr: Rect2 in _patches:
		if pr.intersects(chunk):
			holes.append(pr)
	return _grid_mesh_arrays(o, Vector2(sp, sp), centre, gys, cols, n, n, holes)


## The 10 m grid's height at the fractional grid point (x, y).
static func _height_at(ys: PackedFloat32Array, n0: int, x: float, y: float) -> float:
	var i: int = mini(int(x), n0 - 2)
	var j: int = mini(int(y), n0 - 2)
	var fx: float = x - i
	var a: int = j * n0 + i
	return lerpf(lerpf(ys[a], ys[a + 1], fx), lerpf(ys[a + n0], ys[a + n0 + 1], fx), y - j)


## Mesh arrays of an nx x ny vertex grid from o at spacing sp (heights ys, colours cols, both
## row-major) with a skirt around its edge. Cells lying wholly inside a hole rectangle are left out.
static func _grid_mesh_arrays(
	o: Vector2,
	sp: Vector2,
	centre: Vector3,
	ys: PackedFloat32Array,
	cols: PackedColorArray,
	nx: int,
	ny: int,
	holes: Array[Rect2]
) -> Array:
	var verts := PackedVector3Array()
	verts.resize(nx * ny)
	for j: int in ny:
		for i: int in nx:
			verts[j * nx + i] = Vector3(
				o.x + i * sp.x - centre.x, ys[j * nx + i], o.y + j * sp.y - centre.z
			)
	var all_cols: PackedColorArray = cols.duplicate()
	for e: int in _perimeter(nx, ny):  # skirt: hides cracks where neighbouring grids differ
		verts.append(verts[e] + Vector3.DOWN * SKIRT_M)
		all_cols.append(cols[e])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = all_cols
	if holes.is_empty() and nx == ny:
		arr[Mesh.ARRAY_INDEX] = _indices(nx)
	else:
		arr[Mesh.ARRAY_INDEX] = _indices_xy(nx, ny, _hole_cells(o, sp, nx, ny, holes))
	return arr


## 1 for each cell (row-major, (nx - 1) x (ny - 1)) wholly inside one of holes.
static func _hole_cells(
	o: Vector2, sp: Vector2, nx: int, ny: int, holes: Array[Rect2]
) -> PackedByteArray:
	var skip := PackedByteArray()
	skip.resize((nx - 1) * (ny - 1))
	skip.fill(0)
	var eps: float = 0.01
	for hr: Rect2 in holes:
		var inner: Rect2 = hr.grow(eps)
		for j: int in ny - 1:
			for i: int in nx - 1:
				var cell := Rect2(o + Vector2(i * sp.x, j * sp.y), sp)
				if inner.encloses(cell):
					skip[j * (nx - 1) + i] = 1
	return skip


## Two triangles per cell, the diagonal alternating, the cell's own corner first (it is the
## provoking vertex that colours the triangle). Cached per grid size (every chunk shares it).
static func _indices(n: int) -> PackedInt32Array:
	if not _index_cache.has(n):
		_index_cache[n] = _indices_xy(n, n, PackedByteArray())
	return _index_cache[n]


## _indices for an nx x ny grid, leaving out the cells marked 1 in skip (empty: none).
static func _indices_xy(nx: int, ny: int, skip: PackedByteArray) -> PackedInt32Array:
	var idx := PackedInt32Array()
	idx.resize((nx - 1) * (ny - 1) * 6)
	var k: int = 0
	for j: int in ny - 1:
		for i: int in nx - 1:
			if not skip.is_empty() and skip[j * (nx - 1) + i] == 1:
				continue
			var a: int = j * nx + i
			var b: int = a + 1
			var c: int = a + nx
			var d: int = c + 1
			var tri: PackedInt32Array = [a, c, b, d, b, c]
			if (i + j) % 2 == 1:
				tri = [a, c, d, b, a, d]
			for t: int in 6:
				idx[k + t] = tri[t]
			k += 6
	idx.resize(k)
	var per: PackedInt32Array = _perimeter(nx, ny)
	var m: int = per.size()
	for e: int in m:
		var a: int = per[e]
		var b: int = per[(e + 1) % m]
		var a2: int = nx * ny + e
		var b2: int = nx * ny + (e + 1) % m
		idx.append_array(PackedInt32Array([a, b, b2, a, b2, a2]))
	return idx


## Grid indices around the edge: top row west to east, east column north to south, bottom row
## east to west, west column south to north.
static func _perimeter(nx: int, ny: int = -1) -> PackedInt32Array:
	if ny < 0:
		ny = nx
	var out := PackedInt32Array()
	for i: int in nx - 1:
		out.append(i)
	for j: int in ny - 1:
		out.append(j * nx + nx - 1)
	for i: int in range(nx - 1, 0, -1):
		out.append((ny - 1) * nx + i)
	for j: int in range(ny - 1, 0, -1):
		out.append(j * nx)
	return out


func _finish() -> void:
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	_mats = []
	_tide_sent = NAN
	set_process(true)  # the tide
	var mat: ShaderMaterial = _material(_maps[0] if not _maps.is_empty() else {}, false)
	chunk_count = 0
	patch_count = 0
	for entry: Array in _arrays:
		var centre: Vector3 = entry[0]
		var lods: Array = entry[1]
		var patch: bool = entry.size() > 2
		for k: int in lods.size():
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lods[k])
			var mi := MeshInstance3D.new()
			mi.name = ("Patch%d" % patch_count) if patch else ("Chunk%d_LOD%d" % [chunk_count, k])
			mi.mesh = mesh
			mi.material_override = mat
			if patch:
				var m: int = patch_count + 1  # _maps[0] is the region's
				mi.material_override = _material(_maps[m] if m < _maps.size() else {}, true)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = centre
			if not patch:
				mi.visibility_range_begin = 0.0 if k == 0 else LOD_SWITCH_M[k - 1]
				mi.visibility_range_end = LOD_SWITCH_M[k] if k < LOD_SWITCH_M.size() else 0.0
			add_child(mi)
		if patch:
			patch_count += 1
		else:
			chunk_count += 1
	_arrays = []
	_maps = []
	build_ms = Time.get_ticks_msec() - _t0
	built.emit()
