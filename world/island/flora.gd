@tool
class_name Flora
extends RefCounted
## Low poly palms, broadleaf trees, bushes and rocks, and the cold-water firs and madrones of
## ticket 44 (ported from the proof of concept). Each
## builder makes one mesh variant at the origin; islands place many copies with MultiMesh.

const C_TRUNK := Color("#8a6a45")
const C_FROND := Color("#3f8f4a")
const C_FROND_TIP := Color(0.62, 0.70, 0.28)
const C_DEAD_FROND := Color(0.60, 0.50, 0.30)
const C_ROCK := Color("#8c857a")
const C_GRASS := Color("#7fb27a")
const C_JUNGLE := Color(0.20, 0.45, 0.24)
const C_BARK := Color(0.42, 0.31, 0.21)
const C_FIR := Color(0.12, 0.30, 0.17)
const C_FIR_LIGHT := Color(0.18, 0.36, 0.20)
const C_FIR_TRUNK := Color(0.36, 0.25, 0.17)
const C_MADRONE_BARK := Color(0.66, 0.30, 0.18)
const C_MADRONE_LEAF := Color(0.26, 0.45, 0.20)
const FIR_H: float = 18.0  # conifer_mesh height; instances scale it


## Coconut palm leaning toward local +X by `lean` (0..0.5). Two surfaces: trunk, fronds.
## `low` is the far version with about 30–40% of the triangles.
static func palm_mesh(seed: int, lean: float, low: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var trunks: SurfaceTool = LowPoly.new_st()
	var fronds: SurfaceTool = LowPoly.new_st()
	var h: float = rng.randf_range(6.5, 10.5)
	var segs: int = 4 if low else 8
	var sides: int = 4 if low else 6
	var lean_dir := Vector3.RIGHT
	var pts := PackedVector3Array()
	for k: int in segs + 1:
		var t: float = float(k) / segs
		pts.append(Vector3.UP * h * t + lean_dir * lean * h * t * t)
	for k: int in segs:
		var t0: float = float(k) / segs
		var t1: float = float(k + 1) / segs
		var r0: float = 0.42 if k == 0 else lerpf(0.27, 0.16, t0)
		var r1: float = lerpf(0.27, 0.16, t1) * 0.9
		var col: Color = C_TRUNK if k % 2 == 0 else C_TRUNK.darkened(0.12)
		var p0: Vector3 = pts[k] + (Vector3.DOWN * 0.6 if k == 0 else Vector3.ZERO)
		LowPoly.prism(
			trunks, p0, pts[k + 1], r0, r1, sides, LowPoly.vary(col, rng, 0.03), k == segs - 1
		)
	var top: Vector3 = pts[segs]
	if not low:
		LowPoly.blob(
			trunks,
			top + Vector3.DOWN * 0.1,
			Vector3(0.38, 0.3, 0.38),
			Color(0.36, 0.42, 0.18),
			rng,
			0.15,
			0.03
		)
		for i: int in rng.randi_range(3, 5):
			var a: float = rng.randf() * TAU
			var c: Vector3 = (
				top + Vector3(cos(a), 0, sin(a)) * 0.3 + Vector3.DOWN * rng.randf_range(0.2, 0.45)
			)
			var cc: Color = (
				Color(0.45, 0.35, 0.16) if rng.randf() < 0.6 else Color(0.48, 0.55, 0.20)
			)
			LowPoly.blob(trunks, c, Vector3.ONE * 0.16, cc, rng, 0.1, 0.03)
	var n: int = rng.randi_range(8, 11)
	var az0: float = rng.randf() * TAU
	var green: Color = LowPoly.vary(C_FROND, rng, 0.05)
	var steps: int = 2 if low else 5
	for i: int in n:
		var az: float = az0 + TAU * i / n + rng.randf_range(-0.2, 0.2)
		var shape := Vector3(
			rng.randf_range(3.0, 4.4), rng.randf_range(0.3, 0.9), rng.randf_range(1.1, 1.7)
		)
		frond(fronds, rng, top, az, shape, green, C_FROND_TIP, steps)
	if rng.randf() < 0.6 and not low:  # a dead frond hanging down
		var shape := Vector3(rng.randf_range(2.4, 3.2), -0.5, 1.0)
		frond(
			fronds,
			rng,
			top + Vector3.DOWN * 0.2,
			rng.randf() * TAU,
			shape,
			C_DEAD_FROND,
			Color(0.50, 0.40, 0.24),
			steps
		)
	var mesh: ArrayMesh = trunks.commit()
	fronds.commit(mesh)
	mesh.surface_set_material(0, LowPoly.material())
	mesh.surface_set_material(1, LowPoly.material(true))
	return mesh


## One frond. `shape` = (length, lift, droop).
static func frond(
	st: SurfaceTool,
	rng: RandomNumberGenerator,
	top: Vector3,
	az: float,
	shape: Vector3,
	base_col: Color,
	tip_col: Color,
	steps: int
) -> void:
	var length: float = shape.x
	var lift: float = shape.y
	var droop: float = shape.z
	var dh := Vector3(cos(az), 0, sin(az))
	var side: Vector3 = dh.cross(Vector3.UP)
	var spine := PackedVector3Array()
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for k: int in steps + 1:
		var t: float = float(k) / steps
		var p: Vector3 = (
			top + dh * length * t + Vector3.UP * length * (lift * t - droop * 0.5 * t * t)
		)
		var w: float = 0.08 + 0.62 * sin(PI * pow(t, 0.7))
		if k == steps:
			w = 0.0
		var fold: Vector3 = Vector3.DOWN * w * 0.45
		spine.append(p)
		left.append(p + side * w + fold)
		right.append(p - side * w + fold)
	for k: int in steps:
		var col: Color = base_col.lerp(tip_col, float(k) / steps * 0.8)
		col = LowPoly.vary(col, rng, 0.03)
		LowPoly.quad(st, spine[k], spine[k + 1], left[k + 1], left[k], col, Vector3.UP)
		LowPoly.quad(
			st, spine[k], right[k], right[k + 1], spine[k + 1], col.darkened(0.06), Vector3.UP
		)


## Broadleaf tree: short trunk, three rounded leaf clumps. About 5 m tall at scale 1.
static func broadleaf_mesh(seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var st: SurfaceTool = LowPoly.new_st()
	var h: float = rng.randf_range(3.5, 6.5)
	LowPoly.prism(st, Vector3.DOWN * 0.3, Vector3.UP * h * 0.7, 0.22, 0.14, 5, C_BARK, false)
	for k: int in 3:
		var off := (
			Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.4), rng.randf_range(-1, 1))
			* 1.1
		)
		var sc: Vector3 = Vector3.ONE * rng.randf_range(1.5, 2.2) * Vector3(1, 0.8, 1)
		var col: Color = C_JUNGLE.lerp(C_GRASS, rng.randf() * 0.5)
		LowPoly.blob(st, Vector3.UP * h + off, sc, col, rng, 0.2, 0.04)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh


## Bush: one lumpy blob, unit size (scale per instance).
static func bush_mesh(seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var st: SurfaceTool = LowPoly.new_st()
	var col: Color = C_JUNGLE.lerp(C_GRASS, rng.randf() * 0.6)
	LowPoly.blob(st, Vector3.UP * 0.4, Vector3.ONE, col, rng, 0.25, 0.05)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh


## Rock: one craggy blob, unit size (scale per instance).
static func rock_mesh(seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var st: SurfaceTool = LowPoly.new_st()
	LowPoly.blob(st, Vector3.ZERO, Vector3.ONE, C_ROCK, rng, 0.3, 0.05)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh


## Douglas fir / spruce style conifer (PoC flora.gd): stacked cones on a short trunk, FIR_H tall
## at scale 1. `low` is the far version: two cones of four sides, no trunk (about a fifth of the
## triangles).
static func conifer_mesh(seed: int, low: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var st: SurfaceTool = LowPoly.new_st()
	var h: float = FIR_H
	var col: Color = C_FIR.lerp(C_FIR_LIGHT, rng.randf() * 0.6)
	var layers: int = 2 if low else 4
	var sides: int = 4 if low else 6
	if not low:
		LowPoly.prism(
			st,
			Vector3.DOWN * 0.5,
			Vector3.UP * h * 0.3,
			h * 0.025,
			h * 0.018,
			5,
			C_FIR_TRUNK,
			false
		)
	for k: int in layers:
		var t: float = float(k) / layers
		var y0: float = h * (0.1 + 0.8 * t) if low else h * (0.18 + 0.2 * k)
		var top: float = minf(y0 + h * (0.5 if low else 0.34), h)
		var r: float = h * 0.2 * (1.0 - t * 0.62)
		var c: Color = LowPoly.vary(col, rng, 0.035)
		LowPoly.prism(
			st, Vector3.UP * y0, Vector3.UP * top, r, 0.0, sides, c, false, true, c.darkened(0.3)
		)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh


## Pacific madrone (PoC flora.gd): a crooked red trunk leaning toward local +X, rounded leaf
## clumps. About 5-8 m tall.
static func madrone_mesh(seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var st: SurfaceTool = LowPoly.new_st()
	var h: float = rng.randf_range(5.0, 8.0)
	var lean := Vector3(1.0, 0.0, rng.randf_range(-0.4, 0.4)).normalized()
	var mid: Vector3 = Vector3.UP * h * 0.5 + lean * h * 0.25
	var top: Vector3 = Vector3.UP * h + lean * h * 0.45
	LowPoly.prism(st, Vector3.DOWN * 0.3, mid, 0.28, 0.2, 5, C_MADRONE_BARK, false)
	LowPoly.prism(st, mid, top, 0.2, 0.12, 5, C_MADRONE_BARK)
	for i: int in 3:
		var off := Vector3(
			rng.randf_range(-1.5, 1.5), rng.randf_range(-0.5, 0.8), rng.randf_range(-1.5, 1.5)
		)
		var sc: Vector3 = Vector3(2.0, 1.4, 2.0) * rng.randf_range(0.8, 1.2)
		LowPoly.blob(st, top + off, sc, C_MADRONE_LEAF, rng, 0.2, 0.04)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh
