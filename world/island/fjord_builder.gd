class_name FjordBuilder
extends RefCounted
## Builds a FJORD's meshes (ticket 44; the look of the PoC's INSIDE_PASSAGE style,
## poc/scripts/island/northwest.gd): forested walls with rock where steep, snow above the
## snowline, the glacier tongue at the head (white and blue ice, an ice cliff at the water),
## small floating ice within ICE_FIELD_M of the face (bobbing on the waves, no contact) and the
## Ice Bay village of cedar cabins by its dock. The shape is IslandShapes.FjordShape; the grid
## terrain, firs and cabins are RockyFirBuilder's.

const C_SNOW := Color(0.94, 0.95, 0.97)
const C_ICE := Color(0.82, 0.91, 0.97)
const C_ICE_BLUE := Color(0.55, 0.76, 0.90)
const CELL_M: float = 25.0
const MARGIN_M: float = 350.0  # terrain past the block's edges (it ends under water)
const UP_VALLEY_M: float = 700.0  # terrain past the inlet's head
const SNOW_NOISE_M: float = 60.0
const ROCK_ABOVE_M: float = 330.0
const ICE_CHUNKS: int = 70
const ICE_SIZE := Vector2(0.8, 5.0)
const ICE_MIN_DEPTH_M: float = 4.0
const ICE_FAR_M: float = 2500.0
const CABINS: int = 4
const FIR_SPACING_M: float = 9.0


static func build(isl: Island, s: IslandShapes.FjordShape, rng: RandomNumberGenerator) -> void:
	var hw: float = IslandShapes.FjordShape.LAND_HALF_W + MARGIN_M
	var z0: float = s.half_len - (s.length() + UP_VALLEY_M)
	var z1: float = s.half_len + IslandShapes.FjordShape.LAND_BEHIND_M + MARGIN_M
	var rect := Rect2(-hw, z0, hw * 2.0, z1 - z0)
	var color_fn: Callable = func(
		a: Vector3, b: Vector3, c: Vector3, r: RandomNumberGenerator
	) -> Color:
		return ground_color(s, a, b, c, r)
	var terrain := MeshInstance3D.new()
	terrain.mesh = RockyFirBuilder.grid_mesh(
		s.height_local, rect, CELL_M, color_fn, rng, isl.trim_below_m
	)
	terrain.material_override = LowPoly.material()
	isl.adopt(terrain, "Terrain")
	var tree_line: float = IslandShapes.FjordShape.TREELINE_M
	var fir_ok: Callable = func(p: Vector3, r: RandomNumberGenerator) -> bool:
		if p.y < RockyFirBuilder.FIR_MIN_Y or s.on_glacier(Vector2(p.x, p.z)):
			return false
		if p.y > tree_line - r.randf() * 120.0:
			return false
		if Vector2(p.x, p.z).distance_to(s.village) < IslandShapes.FjordShape.VILLAGE_M * 0.8:
			return false
		return RockyFirBuilder.slope(s.height_local, Vector2(p.x, p.z)) < 1.2
	var firs: Array[Transform3D] = RockyFirBuilder.place(
		rng, rect, s.data.palm_count, fir_ok, s.height_local, FIR_SPACING_M
	)
	RockyFirBuilder.add_firs(isl, firs, IslandShapes.seed_for(s.data))
	_add_ice(isl, s, rng)
	if s.dock != null:
		_add_village(isl, s, rng)


static func ground_color(
	s: IslandShapes.FjordShape, a: Vector3, b: Vector3, c: Vector3, rng: RandomNumberGenerator
) -> Color:
	var m: Vector3 = (a + b + c) / 3.0
	var ny: float = absf((b - a).cross(c - a).normalized().y)
	var q := Vector2(m.x, m.z)
	if s.on_glacier(q) and m.y > -20.0:
		return LowPoly.vary(C_ICE if rng.randf() < 0.75 else C_ICE_BLUE, rng, 0.03)
	if m.y < -3.0:
		return LowPoly.vary(RockyFirBuilder.C_SEABED, rng, 0.03)
	if m.y < 1.8:
		var pebble: bool = ny > 0.85
		return LowPoly.vary(
			RockyFirBuilder.C_PEBBLE if pebble else RockyFirBuilder.C_ROCK, rng, 0.04
		)
	var snow: float = (
		IslandShapes.FjordShape.SNOWLINE_M
		+ s.noise_detail.get_noise_2d(m.x * 4.0, m.z * 4.0) * SNOW_NOISE_M
	)
	if m.y > snow:
		return LowPoly.vary(C_SNOW if ny > 0.45 else RockyFirBuilder.C_ROCK_DARK, rng, 0.02)
	if ny < 0.62 or m.y > ROCK_ABOVE_M:
		return LowPoly.vary(RockyFirBuilder.C_ROCK, rng, 0.05)
	return LowPoly.vary(RockyFirBuilder.C_FOREST_FLOOR, rng, 0.04)


## Brash ice and small bergs in the water off the glacier face; each bobs on the waves.
static func _add_ice(isl: Island, s: IslandShapes.FjordShape, rng: RandomNumberGenerator) -> void:
	var mat: StandardMaterial3D = LowPoly.material(false, 0.35)
	var meshes: Array[ArrayMesh] = []
	for v: int in 4:
		var st: SurfaceTool = LowPoly.new_st()
		var col: Color = C_ICE.lerp(C_ICE_BLUE, rng.randf() * 0.5)
		LowPoly.blob(st, Vector3.ZERO, Vector3(1.0, 0.5, 0.8), col, rng, 0.3, 0.03)
		meshes.append(st.commit())
	var face: float = s.face_t()
	var placed: int = 0
	for i: int in ICE_CHUNKS * 10:
		if placed >= ICE_CHUNKS:
			break
		var t: float = face - 10.0 - IslandShapes.FjordShape.ICE_FIELD_M * pow(rng.randf(), 1.5)
		var w: float = s.half_width(t) * 0.85
		var x: float = s.centre_x(t) + rng.randf_range(-w, w)
		var p := Vector2(x, -(t - s.half_len))
		if s.height_local(p) > -ICE_MIN_DEPTH_M:
			continue
		var size: float = (
			rng.randf_range(ICE_SIZE.x, ICE_SIZE.y) * (2.0 if rng.randf() > 0.85 else 1.0)
		)
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[rng.randi() % meshes.size()]
		mi.material_override = mat
		mi.transform = Transform3D(
			Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), Vector3(p.x, 0.0, p.y)
		)
		isl.adopt(mi, "Ice%d" % placed, 0.0, ICE_FAR_M)
		isl.add_floating(mi)
		placed += 1


## Ice Bay: cedar cabins on the level ground round the dock, facing the water.
static func _add_village(
	isl: Island, s: IslandShapes.FjordShape, rng: RandomNumberGenerator
) -> void:
	var st: SurfaceTool = LowPoly.new_st()
	var face := Vector3(-s.village_side, 0.0, 0.0)
	var spots: Array[Vector2] = [Vector2(22.0, 14.0), Vector2(30.0, -22.0), Vector2(48.0, 40.0)]
	spots.append(Vector2(52.0, -48.0))
	for i: int in mini(CABINS, spots.size()):
		var off: Vector2 = spots[i]
		var q := Vector2(s.village.x + off.x * s.village_side, s.village.y + off.y)
		var p := Vector3(q.x, s.height_local(q), q.y)
		var f: Vector3 = face.rotated(Vector3.UP, rng.randf_range(-0.25, 0.25))
		RockyFirBuilder.cabin(st, rng, p, f)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = LowPoly.material()
	isl.adopt(mi, "Buildings", 0.0, Island.LOD_BUILDINGS_M * 3.0)
