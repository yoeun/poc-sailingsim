class_name FjordBuilder
extends RefCounted
## Builds a FJORD's meshes (#74; the look of the PoC's INSIDE_PASSAGE style,
## poc/scripts/island/northwest.gd): forested walls with rock where steep, snow above the
## snowline, the glacier tongue at the head (white and blue ice, an ice cliff at the water),
## and the Ice Bay village of cedar cabins by its dock (the floating ice is IceField's, drawn by
## IceVisuals). The shape is IslandShapes.FjordShape; the grid terrain, firs and cabins are
## RockyFirBuilder's.

const C_SNOW := Color(0.94, 0.95, 0.97)
const C_ICE := Color(0.82, 0.91, 0.97)
const C_ICE_BLUE := Color(0.55, 0.76, 0.90)
const CELL_M: float = 25.0
const MARGIN_M: float = 350.0  # terrain past the block's edges (it ends under water)
const UP_VALLEY_M: float = 700.0  # terrain past the inlet's head
const SNOW_NOISE_M: float = 60.0
const ROCK_ABOVE_M: float = 330.0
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
	if s.dock != null:
		_add_village(isl, s, rng)


## The colour of one terrain triangle. The ice cliff's steep wall straddles the glacier's edge, so
## a triangle whose highest corner is on the glacier and out of the water is ice even when its
## centre is just in front of it (colours only). The ice colour comes from the triangle's own
## generator, so the terrain's draws after it are the same as ever.
static func ground_color(
	s: IslandShapes.FjordShape, a: Vector3, b: Vector3, c: Vector3, rng: RandomNumberGenerator
) -> Color:
	var col: Color = _terrain_color(s, a, b, c, rng)
	var top: Vector3 = a
	for v: Vector3 in [b, c]:
		if v.y > top.y:
			top = v
	if top.y > 0.5 and s.on_glacier(Vector2(top.x, top.z)):
		var own := RandomNumberGenerator.new()
		own.seed = hash(Vector3i((a + b + c) * 8.0))
		var steep: bool = absf((b - a).cross(c - a).normalized().y) < 0.62
		var white: float = 0.58 if steep else 0.75
		var base: Color = C_ICE
		if not steep:  # the glacier's back: snowy lumps and blue crevasse lines, not one slab
			var m: Vector3 = (a + b + c) / 3.0
			var crack: float = absf(s.noise_detail.get_noise_2d(m.x * 1.6, m.z * 1.6))
			var lump: float = s.noise_ridge.get_noise_2d(m.x * 0.7, m.z * 0.7) * 0.5 + 0.5
			white = 0.15 if crack < 0.1 else 0.8
			if lump > 0.58 and crack >= 0.1:
				base = C_SNOW
		return LowPoly.vary(base if own.randf() < white else C_ICE_BLUE, own, 0.03)
	return col


static func _terrain_color(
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
