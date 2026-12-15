class_name RockyFirBuilder
extends RefCounted
## Builds a ROCKY_FIR island's meshes (#74; the look of the PoC's SAN_JUANS style,
## poc/scripts/island/northwest.gd): a grid terrain of granite, pebble beaches, golden meadows
## on south-facing slopes and forest floor, firs (MultiMesh, near and far versions in chunks so
## they switch detail by distance), madrones leaning out from south-facing bluffs, a cedar cabin
## by the dock, and harbour seals hauled out on bare rocks (no firs) where the region has them.
## Also the shared pieces FjordBuilder uses: the grid terrain, the fir placement and the cabin.
## The shape itself is IslandShapes.RockyFirShape.

const C_ROCK := Color(0.45, 0.44, 0.41)
const C_ROCK_DARK := Color(0.32, 0.31, 0.30)
const C_GRANITE := Color(0.62, 0.6, 0.56)
const C_PEBBLE := Color(0.58, 0.52, 0.44)
const C_SEABED := Color(0.30, 0.33, 0.28)
const C_MEADOW := Color(0.64, 0.62, 0.38)
const C_FOREST_FLOOR := Color(0.22, 0.34, 0.18)
const C_CEDAR := Color(0.55, 0.38, 0.25)
const C_CABIN_ROOF := Color(0.20, 0.32, 0.26)
const C_DOOR := Color(0.25, 0.22, 0.20)
const C_WINDOW := Color(0.85, 0.80, 0.55)

const CELL_MIN_M: float = 2.5  # terrain grid: radius / 30, within these
const CELL_MAX_M: float = 20.0
const JITTER: float = 0.35  # of a cell, inner grid points
const TREE_CHUNK_M: float = 400.0  # firs are grouped in squares this big for their LOD
const FIR_NEAR_M: float = 600.0  # the detailed firs show within this, the far ones beyond
const FIR_FAR_M: float = 7000.0
const FIR_VARIANTS: int = 3
const FIR_MIN_Y: float = 2.5
const FIR_MAX_SLOPE: float = 1.0
const FIR_SCALE := Vector2(0.65, 1.45)  # x Flora.FIR_H (18 m): 12-26 m firs
const MEADOW_TREE_CHANCE: float = 0.07
const MADRONE_PER_FIRS: int = 25  # one madrone per this many firs ...
const MADRONE_MAX: int = 80
const MADRONE_Y := Vector2(3.0, 14.0)
const MADRONE_FAR_M: float = 1500.0
const DOCK_CLEAR_M: float = 16.0  # no trees this close to the pier or the cabin
const SEALS := Vector2i(9, 14)  # hauled out on a bare rock
const SEAL_SCALE: float = 2.6  # drawn a little larger than life to read from the boat
const SEAL_Y := Vector2(0.4, 3.5)
const SEAL_FAR_M: float = 1500.0
const SEAL_LIFT_M: float = 0.1  # the hauled-out seal's belly (y = 0) above the rock
const SOUTH_FACING: float = 0.12  # a slope's normal points this far south (+Z) for meadows


## Terrain, trees, the dock cabin and seals of island isl (its shape s).
static func build(isl: Island, s: IslandShapes.RockyFirShape, rng: RandomNumberGenerator) -> void:
	var reach: float = s.radius * 1.75 + 20.0
	var cell: float = clampf(s.radius / 30.0, CELL_MIN_M, CELL_MAX_M)
	var rect := Rect2(-reach, -reach, reach * 2.0, reach * 2.0)
	var color_fn: Callable = func(
		a: Vector3, b: Vector3, c: Vector3, r: RandomNumberGenerator
	) -> Color:
		return ground_color(s, a, b, c, r)
	var terrain := MeshInstance3D.new()
	terrain.mesh = grid_mesh(s.height_local, rect, cell, color_fn, rng, isl.trim_below_m)
	terrain.material_override = LowPoly.material()
	isl.adopt(terrain, "Terrain")
	var keep: Array[Vector3] = _keepouts(s)
	var fir_ok: Callable = func(p: Vector3, r: RandomNumberGenerator) -> bool:
		if p.y < FIR_MIN_Y or _cleared(p, keep):
			return false
		if slope(s.height_local, Vector2(p.x, p.z)) > FIR_MAX_SLOPE:
			return false
		if s.meadow(Vector2(p.x, p.z)) and _south(s.height_local, p) > SOUTH_FACING:
			return r.randf() < MEADOW_TREE_CHANCE
		return true
	var firs: Array[Transform3D] = place(rng, rect, s.data.palm_count, fir_ok, s.height_local, 6)
	add_firs(isl, firs, IslandShapes.seed_for(s.data))
	_add_madrones(isl, s, rng, firs.size(), keep)
	if s.dock != null:
		var st: SurfaceTool = LowPoly.new_st()
		var face: Vector3 = s.out_dir
		var hc := Vector3(s.house_center.x, 0.0, s.house_center.z)
		hc.y = s.height_local(Vector2(hc.x, hc.z))
		cabin(st, rng, hc, face)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = LowPoly.material()
		isl.adopt(mi, "Buildings", 0.0, Island.LOD_BUILDINGS_M * 3.0)
	if s.data.palm_count == 0 and MarineLife.region_allows(&"harbor_seal"):
		_add_seals(isl, s, rng)


## Flat-shaded colour of one terrain triangle (PoC northwest.gd _ground_tri).
static func ground_color(
	s: IslandShapes.RockyFirShape, a: Vector3, b: Vector3, c: Vector3, rng: RandomNumberGenerator
) -> Color:
	var m: Vector3 = (a + b + c) / 3.0
	var n: Vector3 = (b - a).cross(c - a).normalized()
	var ny: float = absf(n.y)
	if m.y < -3.0:
		return LowPoly.vary(C_SEABED, rng, 0.03)
	if m.y < 1.8:
		var bw: float = s.beach_weight(atan2(m.z, m.x))
		var pebble: bool = ny > 0.85 or bw > 0.5
		return LowPoly.vary(C_PEBBLE if pebble else C_ROCK, rng, 0.04)
	if ny < 0.62:
		return LowPoly.vary(C_ROCK if rng.randf() < 0.7 else C_ROCK_DARK, rng, 0.05)
	if s.data.palm_count == 0 and (ny < 0.93 or rng.randf() < 0.75):
		return LowPoly.vary(C_GRANITE if rng.randf() < 0.7 else C_ROCK, rng, 0.05)  # bare rocks
	var south: float = n.z if n.y > 0.0 else -n.z
	if s.meadow(Vector2(m.x, m.z)) and south > SOUTH_FACING * 0.5:
		return LowPoly.vary(C_MEADOW, rng, 0.04)
	if ny < 0.8 and m.y > s.peak * 0.5:
		return LowPoly.vary(C_ROCK, rng, 0.05)  # granite knobs near the tops
	return LowPoly.vary(C_FOREST_FLOOR, rng, 0.04)


## A jittered grid terrain over rect (local x, z) from height_fn(Vector2) -> float, one colour
## per triangle from color_fn(a, b, c, rng) -> Color; triangles wholly below trim are dropped.
static func grid_mesh(
	height_fn: Callable,
	rect: Rect2,
	cell: float,
	color_fn: Callable,
	rng: RandomNumberGenerator,
	trim: float
) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var nx: int = maxi(1, ceili(rect.size.x / cell))
	var nz: int = maxi(1, ceili(rect.size.y / cell))
	var grid := PackedVector3Array()
	grid.resize((nx + 1) * (nz + 1))
	for i: int in nx + 1:
		for j: int in nz + 1:
			var edge: bool = i == 0 or j == 0 or i == nx or j == nz
			var jit: float = 0.0 if edge else JITTER * cell
			var x: float = rect.position.x + i * cell + rng.randf_range(-jit, jit)
			var z: float = rect.position.y + j * cell + rng.randf_range(-jit, jit)
			grid[i * (nz + 1) + j] = Vector3(x, float(height_fn.call(Vector2(x, z))), z)
	for i: int in nx:
		for j: int in nz:
			var a: Vector3 = grid[i * (nz + 1) + j]
			var b: Vector3 = grid[(i + 1) * (nz + 1) + j]
			var c: Vector3 = grid[(i + 1) * (nz + 1) + j + 1]
			var d: Vector3 = grid[i * (nz + 1) + j + 1]
			if (i + j) % 2 == 0:
				_ground_tri(st, rng, a, b, c, color_fn, trim)
				_ground_tri(st, rng, a, c, d, color_fn, trim)
			else:
				_ground_tri(st, rng, a, b, d, color_fn, trim)
				_ground_tri(st, rng, b, c, d, color_fn, trim)
	return st.commit()


static func _ground_tri(
	st: SurfaceTool,
	rng: RandomNumberGenerator,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	color_fn: Callable,
	trim: float
) -> void:
	if maxf(a.y, maxf(b.y, c.y)) < trim:
		return
	LowPoly.tri(st, a, b, c, color_fn.call(a, b, c, rng), Vector3.UP)


## Up to count points in rect where ok(p: Vector3, rng) -> bool, at least spacing apart (on a
## spacing grid), each with a random yaw and size: fir transforms in local space.
static func place(
	rng: RandomNumberGenerator,
	rect: Rect2,
	count: int,
	ok: Callable,
	height_fn: Callable,
	spacing: float
) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var taken: Dictionary = {}
	var tries: int = 0
	while out.size() < count and tries < count * 8:
		tries += 1
		var x: float = rng.randf_range(rect.position.x, rect.end.x)
		var z: float = rng.randf_range(rect.position.y, rect.end.y)
		var key := Vector2i(floori(x / spacing), floori(z / spacing))
		if taken.has(key):
			continue
		var p := Vector3(x, float(height_fn.call(Vector2(x, z))), z)
		if not bool(ok.call(p, rng)):
			continue
		taken[key] = true
		var sc: float = rng.randf_range(FIR_SCALE.x, FIR_SCALE.y)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc)
		out.append(Transform3D(b, p + Vector3.DOWN * 0.3))
	return out


## Firs as MultiMeshes in TREE_CHUNK_M squares: FIR_VARIANTS detailed meshes within
## FIR_NEAR_M of a chunk, one far mesh beyond, to FIR_FAR_M.
static func add_firs(isl: Island, xforms: Array[Transform3D], seed: int) -> void:
	var chunks: Dictionary = {}  # Vector2i -> Array of [variant, Transform3D]
	var vrng := RandomNumberGenerator.new()
	vrng.seed = seed + 5
	for xf: Transform3D in xforms:
		var key := Vector2i(floori(xf.origin.x / TREE_CHUNK_M), floori(xf.origin.z / TREE_CHUNK_M))
		if not chunks.has(key):
			chunks[key] = []
		(chunks[key] as Array).append([vrng.randi() % FIR_VARIANTS, xf])
	var near: Array[ArrayMesh] = []
	for v: int in FIR_VARIANTS:
		near.append(Flora.conifer_mesh(seed + 60 + v, false))
	var far: ArrayMesh = Flora.conifer_mesh(seed + 60, true)
	for key: Vector2i in chunks:
		var centre := Vector3((key.x + 0.5) * TREE_CHUNK_M, 0.0, (key.y + 0.5) * TREE_CHUNK_M)
		var all: Array[Transform3D] = []
		var per: Array[Array] = [[], [], []]
		for e: Array in chunks[key]:
			var xf: Transform3D = e[1]
			xf.origin -= centre
			all.append(xf)
			per[int(e[0])].append(xf)
		for v: int in FIR_VARIANTS:
			var vx: Array[Transform3D] = []
			vx.assign(per[v])
			var n: String = "Firs%d_%d_%d" % [v, key.x, key.y]
			_chunk(isl, near[v], vx, n, centre, Vector2(0.0, FIR_NEAR_M))
		var fn: String = "FirsFar_%d_%d" % [key.x, key.y]
		_chunk(isl, far, all, fn, centre, Vector2(FIR_NEAR_M, FIR_FAR_M))


static func _chunk(
	isl: Island,
	mesh: Mesh,
	xforms: Array[Transform3D],
	node_name: String,
	centre: Vector3,
	lod: Vector2
) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i: int in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = centre
	isl.adopt(mmi, node_name, lod.x, lod.y)


## A cedar cabin (PoC northwest.gd _cabin) at p, its door facing `face`.
static func cabin(st: SurfaceTool, rng: RandomNumberGenerator, p: Vector3, face: Vector3) -> void:
	var f := Vector3(face.x, 0.0, face.z).normalized()
	var b := Basis(f, Vector3.UP, f.cross(Vector3.UP))
	var base: Vector3 = p + Vector3.UP * 0.3
	var walls: Color = LowPoly.vary(C_CEDAR, rng, 0.05)
	LowPoly.box(st, Transform3D(b, base + Vector3.UP * 0.3), Vector3(5.4, 1.6, 6.4), C_ROCK_DARK)
	LowPoly.box(st, Transform3D(b, base + Vector3.UP * 1.3), Vector3(5.0, 2.6, 6.0), walls)
	LowPoly.box(
		st, Transform3D(b, base + b * Vector3(2.51, 1.0, 0)), Vector3(0.04, 2.0, 0.9), C_DOOR
	)
	for z: float in [-1.8, 1.8]:
		LowPoly.box(
			st, Transform3D(b, base + b * Vector3(2.51, 1.5, z)), Vector3(0.04, 0.8, 1.0), C_WINDOW
		)
	for sgn: float in [-1.0, 1.0]:
		var rb: Basis = b * Basis(Vector3.BACK, -sgn * deg_to_rad(32))
		LowPoly.box(
			st,
			Transform3D(rb, base + Vector3.UP * 3.35 + b.x * sgn * 1.35),
			Vector3(3.3, 0.15, 6.6),
			C_CABIN_ROOF
		)
	LowPoly.box(
		st, Transform3D(b, base + b * Vector3(-1.5, 3.8, 1.8)), Vector3(0.6, 1.6, 0.6), C_ROCK
	)


## Ground slope (rise per metre) at local p.
static func slope(height_fn: Callable, p: Vector2) -> float:
	var e: float = 3.0
	var gx: float = (
		float(height_fn.call(p + Vector2(e, 0))) - float(height_fn.call(p - Vector2(e, 0)))
	)
	var gz: float = (
		float(height_fn.call(p + Vector2(0, e))) - float(height_fn.call(p - Vector2(0, e)))
	)
	return Vector2(gx, gz).length() / (2.0 * e)


## How far the ground at p faces south (+Z): the horizontal z of its downhill direction.
static func _south(height_fn: Callable, p: Vector3) -> float:
	var e: float = 4.0
	var q := Vector2(p.x, p.z)
	var gz: float = (
		float(height_fn.call(q + Vector2(0, e))) - float(height_fn.call(q - Vector2(0, e)))
	)
	return -gz / (2.0 * e)


static func _keepouts(s: IslandShapes.RockyFirShape) -> Array[Vector3]:
	var keep: Array[Vector3] = []
	if s.dock != null:
		keep.append(Vector3(s.house_center.x, DOCK_CLEAR_M, s.house_center.z))
		keep.append(Vector3(s.dock.start.x, DOCK_CLEAR_M, s.dock.start.z))
	return keep


## True when p is within a keepout (x, radius, z).
static func _cleared(p: Vector3, keep: Array[Vector3]) -> bool:
	for k: Vector3 in keep:
		if Vector2(p.x - k.x, p.z - k.z).length() < k.y:
			return true
	return false


## Madrones on south-facing bluffs near the shore, leaning out to the water.
static func _add_madrones(
	isl: Island,
	s: IslandShapes.RockyFirShape,
	rng: RandomNumberGenerator,
	firs: int,
	keep: Array[Vector3]
) -> void:
	var count: int = mini(firs / MADRONE_PER_FIRS, MADRONE_MAX)
	var variants: Array[Array] = [[], [], []]
	var reach: float = s.radius * 1.7
	var placed: int = 0
	for i: int in count * 60:
		if placed >= count:
			break
		var x: float = rng.randf_range(-reach, reach)
		var z: float = rng.randf_range(-reach, reach)
		var p := Vector3(x, s.height_local(Vector2(x, z)), z)
		if p.y < MADRONE_Y.x or p.y > MADRONE_Y.y or _cleared(p, keep):
			continue
		var sl: float = slope(s.height_local, Vector2(x, z))
		if sl < 0.3 or sl > 1.3 or _south(s.height_local, p) < SOUTH_FACING:
			continue
		var out := Vector3(x, 0.0, z).normalized()
		var b := Basis(Vector3.UP, atan2(-out.z, out.x))
		variants[rng.randi() % 3].append(Transform3D(b, p + Vector3.DOWN * 0.2))
		placed += 1
	var base: int = IslandShapes.seed_for(s.data) * 31
	for v: int in 3:
		var xf: Array[Transform3D] = []
		xf.assign(variants[v])
		_chunk(
			isl,
			Flora.madrone_mesh(base + 70 + v),
			xf,
			"Madrones%d" % v,
			Vector3.ZERO,
			Vector2(0.0, MADRONE_FAR_M)
		)


## Harbour seals hauled out on the bare rock near the water line, heads half to the sea. #27:
## the hauled-out seal (banana pose, belly at y = 0) near, its far LOD beyond
## MarineMesh.LOD_SWITCH_M, gone at SEAL_FAR_M.
static func _add_seals(
	isl: Island, s: IslandShapes.RockyFirShape, rng: RandomNumberGenerator
) -> void:
	var mesh: ArrayMesh = MarineMesh.build(MarineMesh.Kind.SEAL_HAULED)
	var far: ArrayMesh = MarineMesh.build_far(MarineMesh.Kind.SEAL_HAULED)
	var lod_m: float = MarineMesh.LOD_SWITCH_M[MarineMesh.Kind.SEAL_HAULED]
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9  # #27: a matte coat, no sun sheen washing it out on the rock
	mat.metallic_specular = 0.1
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var want: int = rng.randi_range(SEALS.x, SEALS.y)
	var xforms: Array[Transform3D] = []
	for i: int in want * 80:
		if xforms.size() >= want:
			break
		var a: float = rng.randf() * TAU
		var r: float = s.radius_at(a) * rng.randf_range(0.55, 0.98)
		var p := Vector3(cos(a) * r, 0.0, sin(a) * r)
		p.y = s.height_local(Vector2(p.x, p.z))
		if p.y < SEAL_Y.x or p.y > SEAL_Y.y or slope(s.height_local, Vector2(p.x, p.z)) > 0.6:
			continue
		var clear: bool = true
		for q: Transform3D in xforms:
			if q.origin.distance_to(p) < 2.2:
				clear = false
		if not clear:
			continue
		var out := Vector3(cos(a), 0.0, sin(a))
		# #27: side-on to the sea, heads half turned to it (the banana reads from a boat).
		var turn: float = rng.randf_range(-1.0, 1.0)
		var yaw: float = atan2(out.x, out.z) + PI + signf(turn) * (0.9 + absf(turn) * 0.6)
		var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * SEAL_SCALE)
		xforms.append(Transform3D(b, p + Vector3.UP * SEAL_LIFT_M))
	for i: int in xforms.size():
		var near_mi := MeshInstance3D.new()
		near_mi.mesh = mesh
		near_mi.material_override = mat
		near_mi.transform = xforms[i]
		isl.adopt(near_mi, "Seal%d" % i, 0.0, lod_m)
		var far_mi := MeshInstance3D.new()
		far_mi.mesh = far
		far_mi.material_override = mat
		far_mi.transform = xforms[i]
		isl.adopt(far_mi, "FarSeal%d" % i, lod_m, SEAL_FAR_M)
		MarineMesh.set_lod(near_mi, far_mi, lod_m, SEAL_FAR_M)
