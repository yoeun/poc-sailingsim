extends RefCounted
## Shared low poly plants and corals for islands.

const LP := preload("res://scripts/island/lowpoly.gd")

const CORALS := [Color(0.93, 0.52, 0.45), Color(0.95, 0.70, 0.38), Color(0.62, 0.45, 0.70),
	Color(0.85, 0.80, 0.55), Color(0.45, 0.62, 0.55), Color(0.96, 0.62, 0.62)]


## Coral head: a cluster of lumpy blobs, branching fingers on some.
static func coral(st: SurfaceTool, rng: RandomNumberGenerator, pos: Vector3, size: float) -> void:
	var col: Color = CORALS[rng.randi() % CORALS.size()]
	var kind := rng.randi() % 3
	if kind == 0:  # brain / boulder coral
		LP.blob(st, pos, Vector3(size, size * 0.55, size), col, rng, 0.25, 0.05)
	elif kind == 1:  # branching
		for i in rng.randi_range(4, 7):
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.6, 1.2), rng.randf_range(-1, 1)).normalized()
			LP.prism(st, pos, pos + d * size * rng.randf_range(0.8, 1.4), size * 0.16, size * 0.07, 4, LP.vary(col, rng, 0.05))
	else:  # table / plate
		LP.prism(st, pos, pos + Vector3.UP * size * 0.5, size * 0.15, size * 0.15, 5, col.darkened(0.2), false)
		LP.prism(st, pos + Vector3.UP * size * 0.45, pos + Vector3.UP * size * 0.6, size * 1.1, size * 1.2, 7, col, true, true)


## Coconut palm. `out` is the direction it leans toward (usually the sea), `lean` 0..0.5.
static func palm(trunks: SurfaceTool, fronds: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, out: Vector3,
		lean: float) -> void:
	var lean_dir := (out + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))).normalized()
	var h := rng.randf_range(6.5, 10.5)
	var segs := 8
	var pts := PackedVector3Array()
	for k in segs + 1:
		var t := float(k) / segs
		pts.append(base + Vector3.UP * h * t + lean_dir * lean * h * t * t)
	for k in segs:
		var t0 := float(k) / segs
		var t1 := float(k + 1) / segs
		var r0 := 0.42 if k == 0 else lerpf(0.27, 0.16, t0)
		var r1 := lerpf(0.27, 0.16, t1) * 0.9
		var col := Color(0.62, 0.48, 0.32) if k % 2 == 0 else Color(0.54, 0.41, 0.27)
		var p0 := pts[k] + (Vector3.DOWN * 0.6 if k == 0 else Vector3.ZERO)
		LP.prism(trunks, p0, pts[k + 1], r0, r1, 6, LP.vary(col, rng, 0.03), k == segs - 1)
	var top := pts[segs]
	LP.blob(trunks, top + Vector3.DOWN * 0.1, Vector3(0.38, 0.3, 0.38), Color(0.36, 0.42, 0.18), rng, 0.15, 0.03)
	for i in rng.randi_range(3, 5):
		var a := rng.randf() * TAU
		var c := top + Vector3(cos(a), 0, sin(a)) * 0.3 + Vector3.DOWN * rng.randf_range(0.2, 0.45)
		var cc := Color(0.45, 0.35, 0.16) if rng.randf() < 0.6 else Color(0.48, 0.55, 0.20)
		LP.blob(trunks, c, Vector3.ONE * 0.16, cc, rng, 0.1, 0.03)

	var n := rng.randi_range(8, 11)
	var az0 := rng.randf() * TAU
	var green := LP.vary(Color(0.30, 0.58, 0.22), rng, 0.05)
	for i in n:
		var az := az0 + TAU * i / n + rng.randf_range(-0.2, 0.2)
		frond(fronds, rng, top, az, rng.randf_range(3.0, 4.4), rng.randf_range(0.3, 0.9),
			rng.randf_range(1.1, 1.7), green, Color(0.62, 0.70, 0.28))
	if rng.randf() < 0.6:  # a dead frond hanging down
		frond(fronds, rng, top + Vector3.DOWN * 0.2, rng.randf() * TAU, rng.randf_range(2.4, 3.2), -0.5, 1.0,
			Color(0.60, 0.50, 0.30), Color(0.50, 0.40, 0.24))


static func frond(st: SurfaceTool, rng: RandomNumberGenerator, top: Vector3, az: float, length: float, lift: float,
		droop: float, base_col: Color, tip_col: Color) -> void:
	var dh := Vector3(cos(az), 0, sin(az))
	var side := dh.cross(Vector3.UP)
	var steps := 5
	var spine := PackedVector3Array()
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for k in steps + 1:
		var t := float(k) / steps
		var p := top + dh * length * t + Vector3.UP * length * (lift * t - droop * 0.5 * t * t)
		var w := 0.08 + 0.62 * sin(PI * pow(t, 0.7))
		if k == steps:
			w = 0.0
		var fold := Vector3.DOWN * w * 0.45
		spine.append(p)
		left.append(p + side * w + fold)
		right.append(p - side * w + fold)
	for k in steps:
		var col := base_col.lerp(tip_col, float(k) / steps * 0.8)
		col = LP.vary(col, rng, 0.03)
		LP.quad(st, spine[k], spine[k + 1], left[k + 1], left[k], col, Vector3.UP)
		LP.quad(st, spine[k], right[k], right[k + 1], spine[k + 1], col.darkened(0.06), Vector3.UP)


## Douglas fir / spruce style conifer: stacked cones on a short trunk.
static func conifer(st: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, height: float, col: Color) -> void:
	LP.prism(st, base + Vector3.DOWN * 0.5, base + Vector3.UP * height * 0.3, height * 0.025, height * 0.018, 5,
		Color(0.36, 0.25, 0.17), false)
	var layers := 4
	for k in layers:
		var t := float(k) / layers
		var y0 := height * (0.18 + 0.2 * k)
		var top := y0 + height * 0.34
		var r := height * 0.2 * (1.0 - t * 0.62)
		var c := LP.vary(col, rng, 0.035)
		LP.prism(st, base + Vector3.UP * y0, base + Vector3.UP * minf(top, height), r, 0.0, 6, c, false, true,
			c.darkened(0.3))


## Pacific madrone: crooked red trunk, a couple of rounded leaf clumps.
static func madrone(st: SurfaceTool, rng: RandomNumberGenerator, base: Vector3, out: Vector3) -> void:
	var h := rng.randf_range(5.0, 8.0)
	var lean := (out + Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))).normalized()
	var mid := base + Vector3.UP * h * 0.5 + lean * h * 0.25
	var top := base + Vector3.UP * h + lean * h * 0.45
	var bark := Color(0.66, 0.30, 0.18)
	LP.prism(st, base + Vector3.DOWN * 0.3, mid, 0.28, 0.2, 5, bark, false)
	LP.prism(st, mid, top, 0.2, 0.12, 5, bark)
	for i in 3:
		var off := Vector3(rng.randf_range(-1.5, 1.5), rng.randf_range(-0.5, 0.8), rng.randf_range(-1.5, 1.5))
		LP.blob(st, top + off, Vector3(2.0, 1.4, 2.0) * rng.randf_range(0.8, 1.2), Color(0.26, 0.45, 0.20), rng, 0.2, 0.04)
