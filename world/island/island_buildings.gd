@tool
class_name IslandBuildings
extends RefCounted
## Dock house, cargo shed, beach bar and cottages (ported from the proof of concept), in the
## island's local space. Also records one simple block per building for the 1 km LOD mesh.

const C_WOOD := Color("#9b7653")
const C_WOOD_DARK := Color(0.40, 0.29, 0.19)
const C_WALL := Color(0.45, 0.80, 0.74)
const C_TRIM := Color(0.96, 0.95, 0.91)
const C_ROOF := Color(0.76, 0.33, 0.24)
const C_SHUTTER := Color(0.97, 0.77, 0.27)
const C_GLASS := Color(0.12, 0.20, 0.26)
const C_METAL := Color(0.24, 0.25, 0.27)
const C_TIN := Color(0.60, 0.70, 0.76)
const C_THATCH := Color(0.82, 0.68, 0.42)
const C_CONCRETE := Color(0.78, 0.77, 0.73)

var st: SurfaceTool = LowPoly.new_st()
## [Transform3D centre of the walls, Vector3 size, Color wall, Color roof] per building.
var blocks: Array[Array] = []
var keepouts: Array[Vector3] = []  # x, radius, z
var props: Dictionary = {}

var _height_fn: Callable
var _rng: RandomNumberGenerator


func _init(height_fn: Callable, rng: RandomNumberGenerator, prop_lists: Dictionary) -> void:
	_height_fn = height_fn
	_rng = rng
	props = prop_lists


func _h(p: Vector3) -> float:
	return float(_height_fn.call(Vector2(p.x, p.z)))


func _keep_clear(c: Vector3, r: float) -> void:
	keepouts.append(Vector3(c.x, r, c.z))


func _lbox(
	xf: Transform3D, pos: Vector3, size: Vector3, col: Color, rot: Vector3 = Vector3.ZERO
) -> void:
	LowPoly.box(st, xf * Transform3D(Basis.from_euler(rot), pos), size, col)


## Lowest and highest ground under a footprint: Vector2(min, max).
func _ground_range(c: Vector3, b: Basis, hx: float, hz: float) -> Vector2:
	var gmax: float = -100.0
	var gmin: float = 100.0
	for lx: float in [-hx, 0.0, hx]:
		for lz: float in [-hz, 0.0, hz]:
			var g: float = _h(c + b * Vector3(lx, 0, lz))
			gmax = maxf(gmax, g)
			gmin = minf(gmin, g)
	return Vector2(gmin, gmax)


## Raised wooden house with a front porch and gable roof. +x of `b` faces the sea.
## `dims` = (half width, body depth, porch depth); `cols` = wall, roof, shutter, door.
func house(center: Vector3, b: Basis, dims: Vector3, cols: Array[Color]) -> void:
	var hw: float = dims.x
	var body_d: float = dims.y
	var porch_d: float = dims.z
	var wall: Color = cols[0]
	var roof: Color = cols[1]
	var total: float = body_d + porch_d
	var hx: float = total * 0.5
	var hz: float = hw + 0.3
	var g: Vector2 = _ground_range(center, b, hx, hz)
	var floor_y: float = g.y + 0.75
	var xf := Transform3D(b, Vector3(center.x, floor_y, center.z))
	_keep_clear(center, maxf(hx, hz) + 3.0)
	_lbox(xf, Vector3(0, -0.1, 0), Vector3(total, 0.2, hz * 2.0), LowPoly.vary(C_WOOD, _rng, 0.03))
	var xs: Array[float] = [-hx + 0.25, hx - 0.25]
	if total > 5.0:
		xs.insert(1, 0.0)
	for lx: float in xs:  # stilts
		for lz: float in [-(hz - 0.2), hz - 0.2]:
			var top: Vector3 = xf * Vector3(lx, -0.2, lz)
			var bottom := Vector3(top.x, _h(top) - 0.5, top.z)
			LowPoly.prism(st, bottom, top, 0.14, 0.14, 6, C_WOOD_DARK)
	var bx0: float = -hx + 0.15
	var bx1: float = bx0 + body_d
	var bc: float = (bx0 + bx1) * 0.5
	_lbox(xf, Vector3(bc, 1.4, 0), Vector3(body_d, 2.8, hw * 2.0), wall)
	blocks.append(
		[xf * Transform3D(Basis(), Vector3(0, 1.4, 0)), Vector3(total, 2.8, hw * 2.0), wall, roof]
	)
	for lx: float in [bx0, bx1]:
		for lz: float in [-hw, hw]:
			_lbox(xf, Vector3(lx, 1.45, lz), Vector3(0.16, 2.9, 0.16), C_TRIM)
	_lbox(xf, Vector3(bc, 2.8, 0), Vector3(body_d + 0.1, 0.14, hw * 2.0 + 0.1), C_TRIM)
	_lbox(xf, Vector3(bc, 0.07, 0), Vector3(body_d + 0.1, 0.14, hw * 2.0 + 0.1), C_TRIM)
	_lbox(xf, Vector3(bx1 + 0.01, 1.12, 0), Vector3(0.04, 2.3, 1.25), C_TRIM)  # door
	_lbox(xf, Vector3(bx1 + 0.03, 1.05, 0), Vector3(0.05, 2.1, 1.0), cols[3])
	var wz: float = hw * 0.65
	for lz: float in [-wz, wz]:
		_window(xf, Vector3(bx1, 1.6, lz), Vector3.RIGHT, cols[2])
	for lz: float in [-hw, hw]:
		_window(xf, Vector3(bc, 1.6, lz), Vector3(0, 0, signf(lz)), cols[2])
	var ridge: float = _house_roof(xf, b, Vector3(hx, hw, bx0), Vector2(bx1, 0.0), wall, roof)
	_porch(xf, Vector3(hx, hz, bx1), ridge)
	var front: Vector3 = xf * Vector3(hx + 0.35, 0, 0)  # steps down to the sand
	var drop: float = floor_y - _h(front)
	var nsteps: int = maxi(1, ceili(drop / 0.22))
	var sh: float = drop / nsteps
	for i: int in nsteps - 1:
		var top_y: float = -sh * (i + 1)
		var bottom: float = -drop - 0.3
		_lbox(
			xf,
			Vector3(hx + 0.3 * (i + 0.5), (top_y + bottom) * 0.5, 0),
			Vector3(0.3, top_y - bottom, 1.6),
			LowPoly.vary(C_WOOD, _rng, 0.04)
		)
	var spot: Vector3 = xf * Vector3(bc, 0, hz + 0.9)  # a rain barrel by the side
	spot.y = _h(spot)
	DockBuilder.add_barrel(props, spot)


## Gable roof over house and porch; returns the ridge height (local).
## `d` = (hx, hw, bx0), `e` = (bx1, unused).
func _house_roof(
	xf: Transform3D, b: Basis, d: Vector3, e: Vector2, wall: Color, roof: Color
) -> float:
	var hx: float = d.x
	var hw: float = d.y
	var bx0: float = d.z
	var bx1: float = e.x
	var pitch: float = deg_to_rad(25.0)
	var eave_y: float = 2.85
	var half: float = hx + 0.2
	var ridge: float = eave_y + half * tan(pitch)
	var slab: float = half / cos(pitch) + 0.05
	var roof_len: float = hw * 2.0 + 1.2
	for sgn: float in [-1.0, 1.0]:
		_lbox(
			xf,
			Vector3(sgn * half * 0.5, (eave_y + ridge) * 0.5 + 0.07, 0),
			Vector3(slab, 0.14, roof_len),
			LowPoly.vary(roof, _rng, 0.02),
			Vector3(0, 0, -sgn * pitch)
		)
	_lbox(xf, Vector3(0, ridge + 0.1, 0), Vector3(0.36, 0.12, roof_len + 0.1), roof.darkened(0.2))
	for lz: float in [-hw, hw]:
		var oo: Vector3 = b * Vector3(0, 0, signf(lz))
		var top: Vector3 = xf * Vector3(0, ridge, lz)
		var bl: Vector3 = xf * Vector3(bx0, 2.8, lz)
		var br: Vector3 = xf * Vector3(bx1, 2.8, lz)
		var tl: Vector3 = xf * Vector3(bx0, ridge - absf(bx0) * tan(pitch), lz)
		var tr: Vector3 = xf * Vector3(bx1, ridge - absf(bx1) * tan(pitch), lz)
		LowPoly.tri(st, top, tl, bl, wall, oo)
		LowPoly.tri(st, top, bl, br, wall, oo)
		LowPoly.tri(st, top, br, tr, wall, oo)
	return ridge


## Porch posts and railings. `d` = (hx, hz, bx1).
func _porch(xf: Transform3D, d: Vector3, ridge: float) -> void:
	var hx: float = d.x
	var hz: float = d.y
	var bx1: float = d.z
	var pitch: float = deg_to_rad(25.0)
	var px: float = hx - 0.2
	var post_h: float = ridge - px * tan(pitch)
	for lz: float in [-(hz - 0.15), -0.95, 0.95, hz - 0.15]:
		_lbox(xf, Vector3(px, post_h * 0.5, lz), Vector3(0.14, post_h, 0.14), C_TRIM)
	var fl: float = hz - 0.15 - 0.95
	var sl: float = px - bx1
	var segs: Array[Array] = [
		[Vector3(px, 0, -(0.95 + fl * 0.5)), Vector3(0.08, 0, fl)],
		[Vector3(px, 0, 0.95 + fl * 0.5), Vector3(0.08, 0, fl)],
		[Vector3(bx1 + sl * 0.5, 0, -(hz - 0.15)), Vector3(sl, 0, 0.08)],
		[Vector3(bx1 + sl * 0.5, 0, hz - 0.15), Vector3(sl, 0, 0.08)],
	]
	for seg: Array in segs:
		var c: Vector3 = seg[0]
		var sz: Vector3 = seg[1]
		_lbox(xf, c + Vector3.UP * 0.95, sz + Vector3.UP * 0.08, C_TRIM)
		_lbox(xf, c + Vector3.UP * 0.3, sz + Vector3.UP * 0.06, C_TRIM)
		var along: Vector3 = Vector3(0, 0, 1) if sz.z > sz.x else Vector3(1, 0, 0)
		var span: float = maxf(sz.x, sz.z)
		var count: int = maxi(1, int(span / 0.3))
		for i: int in count + 1:
			var p: Vector3 = c + along * (-span * 0.5 + span * i / count) + Vector3.UP * 0.62
			_lbox(xf, p, Vector3(0.05, 0.62, 0.05), C_TRIM)


## Window with trim, glass and open shutters on a wall whose outward normal is `n` (local).
func _window(xf: Transform3D, p: Vector3, n: Vector3, shutter: Color) -> void:
	var t: Vector3 = Vector3(n.z, 0, n.x).abs()  # along the wall
	var thick: Vector3 = n.abs() * 0.05
	_lbox(xf, p + n * 0.01, t * 1.0 + Vector3(0, 1.05, 0) + thick, C_TRIM)
	_lbox(xf, p + n * 0.025, t * 0.8 + Vector3(0, 0.85, 0) + thick, C_GLASS)
	for s: float in [-0.68, 0.68]:
		_lbox(xf, p + n * 0.04 + t * s, t * 0.4 + Vector3(0, 0.95, 0) + thick, shutter)


## Corrugated cargo shed on a concrete slab with a sliding door facing the sea.
func shed(center: Vector3, b: Basis) -> void:
	var depth: float = 6.0  # along x (toward the sea)
	var width: float = 8.0  # along z (along the shore)
	var height: float = 3.4
	var g: Vector2 = _ground_range(center, b, depth * 0.5 + 1.2, width * 0.5 + 0.3)
	var floor_y: float = g.y + 0.25
	var xf := Transform3D(b, Vector3(center.x, floor_y, center.z))
	_keep_clear(center, 8.5)
	var slab_h: float = floor_y - g.x + 0.4
	_lbox(xf, Vector3(0.6, -slab_h * 0.5, 0), Vector3(depth + 1.2, slab_h, width + 0.6), C_CONCRETE)
	_lbox(xf, Vector3(0, height * 0.5, 0), Vector3(depth, height, width), C_TIN)
	blocks.append(
		[
			xf * Transform3D(Basis(), Vector3(0, height * 0.5, 0)),
			Vector3(depth, height, width),
			C_TIN,
			Color(0.55, 0.58, 0.60)
		]
	)
	var rib: Color = C_TIN.darkened(0.12)  # ribs give the corrugated look
	var z: float = -width * 0.5 + 0.25
	while z < width * 0.5:
		for sgn: float in [-1.0, 1.0]:
			if not (sgn > 0.0 and absf(z) < 1.75):
				var p := Vector3(sgn * (depth * 0.5 + 0.03), height * 0.5, z)
				_lbox(xf, p, Vector3(0.06, height, 0.08), rib)
		z += 0.45
	var x: float = -depth * 0.5 + 0.25
	while x < depth * 0.5:
		for sgn: float in [-1.0, 1.0]:
			var p := Vector3(x, height * 0.5, sgn * (width * 0.5 + 0.03))
			_lbox(xf, p, Vector3(0.08, height, 0.06), rib)
		x += 0.45
	var front: float = depth * 0.5
	var red := Color(0.74, 0.26, 0.20)
	_lbox(xf, Vector3(front + 0.02, 1.45, 0), Vector3(0.04, 2.9, 3.2), Color(0.10, 0.10, 0.11))
	_lbox(xf, Vector3(front + 0.12, 1.5, 2.0), Vector3(0.08, 3.0, 2.0), red)
	_lbox(xf, Vector3(front + 0.1, 3.08, 0.6), Vector3(0.1, 0.12, 6.6), C_METAL)
	_lbox(xf, Vector3(front + 0.05, height - 0.05, -2.5), Vector3(0.06, 0.5, 2.2), C_TRIM)
	_lbox(xf, Vector3(front + 0.07, height - 0.05, -2.5), Vector3(0.06, 0.12, 2.0), red)
	_lbox(xf, Vector3(front + 0.2, 3.25, -0.9), Vector3(0.25, 0.2, 0.3), Color(1.0, 0.88, 0.55))
	var pitch: float = deg_to_rad(12.0)  # low gable roof, ridge running out to sea
	var half: float = width * 0.5 + 0.35
	var ridge: float = height + half * tan(pitch)
	for sgn: float in [-1.0, 1.0]:
		_lbox(
			xf,
			Vector3(0, (height + ridge) * 0.5 + 0.06, sgn * half * 0.5),
			Vector3(depth + 0.8, 0.12, half / cos(pitch) + 0.05),
			Color(0.55, 0.58, 0.60),
			Vector3(sgn * pitch, 0, 0)
		)
	for sgn: float in [-1.0, 1.0]:
		LowPoly.tri(
			st,
			xf * Vector3(sgn * front, height, -width * 0.5),
			xf * Vector3(sgn * front, height, width * 0.5),
			xf * Vector3(sgn * front, ridge, 0),
			C_TIN,
			b * Vector3(sgn, 0, 0)
		)
	var base: Vector3 = xf * Vector3(front + 0.7, 0, -2.6)  # cargo out front
	DockBuilder.add_crate(props, _rng, base, b)
	DockBuilder.add_crate(props, _rng, base + b * Vector3(0, 0, 0.9), b)
	DockBuilder.add_crate(props, _rng, base + b * Vector3(0, 0.8, 0.45), b)
	_lbox(xf, Vector3(front + 0.7, 0.07, 3.0), Vector3(1.0, 0.14, 1.2), C_WOOD)
	DockBuilder.add_barrel(props, xf * Vector3(front + 0.6, 0.14, 2.8))


## Open-sided palapa bar with a thatched roof, stools, and umbrellas on the sand.
func beach_bar(center: Vector3, b: Basis) -> void:
	var g: Vector2 = _ground_range(center, b, 3.2, 3.2)
	var xf := Transform3D(b, Vector3(center.x, g.y + 0.25, center.z))
	_keep_clear(center, 9.0)
	blocks.append(
		[xf * Transform3D(Basis(), Vector3(0, 1.3, 0)), Vector3(5.0, 2.6, 5.0), C_WOOD, C_THATCH]
	)
	LowPoly.prism(
		st, xf * Vector3(0, g.x - g.y - 0.6, 0), xf * Vector3(0, 0, 0), 3.2, 3.2, 6, C_WOOD, true
	)
	for i: int in 6:
		var a: float = TAU * (i + 0.5) / 6.0
		var p: Vector3 = Vector3(cos(a), 0, sin(a)) * 2.7
		LowPoly.prism(st, xf * p, xf * (p + Vector3.UP * 2.6), 0.1, 0.09, 5, C_WOOD_DARK)
	var dark: Color = C_THATCH.darkened(0.25)
	LowPoly.prism(
		st,
		xf * Vector3(0, 2.45, 0),
		xf * Vector3(0, 4.9, 0),
		4.0,
		0.08,
		8,
		C_THATCH,
		true,
		true,
		dark
	)
	var band: Color = C_THATCH.darkened(0.12)
	LowPoly.prism(st, xf * Vector3(0, 2.25, 0), xf * Vector3(0, 2.6, 0), 4.05, 3.95, 8, band, false)
	LowPoly.prism(st, xf * Vector3(0, 4.8, 0), xf * Vector3(0, 5.3, 0), 0.12, 0.02, 5, C_WOOD_DARK)
	for deg: float in [-55.0, 0.0, 55.0]:  # curved counter facing the sea
		var a: float = deg_to_rad(deg)
		var p: Vector3 = Vector3(cos(a), 0, sin(a)) * 1.5
		var rb := Vector3(0, -a, 0)
		_lbox(xf, p + Vector3.UP * 0.55, Vector3(0.45, 1.1, 1.6), C_WALL, rb)
		var top: Vector3 = p + Vector3(0, 1.13, 0) + Vector3(cos(a), 0, sin(a)) * 0.08
		_lbox(xf, top, Vector3(0.7, 0.07, 1.75), C_WOOD, rb)
	for deg: float in [-60.0, -20.0, 20.0, 60.0]:  # stools
		var a: float = deg_to_rad(deg)
		var p: Vector3 = xf * (Vector3(cos(a), 0, sin(a)) * 2.25)
		LowPoly.prism(st, p, p + Vector3.UP * 0.72, 0.06, 0.06, 5, C_METAL, false)
		var seat := Color(0.85, 0.35, 0.30)
		LowPoly.prism(st, p + Vector3.UP * 0.72, p + Vector3.UP * 0.8, 0.22, 0.22, 8, seat)
	_lbox(xf, Vector3(-1.0, 0.8, 0), Vector3(0.4, 1.6, 1.8), C_WOOD_DARK)  # back shelf
	var bottles: Array[Color] = [
		Color(0.3, 0.6, 0.3), Color(0.8, 0.5, 0.2), Color(0.3, 0.4, 0.8), Color(0.9, 0.9, 0.9)
	]
	for i: int in 7:
		_lbox(xf, Vector3(-0.95, 1.73, -0.75 + i * 0.25), Vector3(0.1, 0.26, 0.1), bottles[i % 4])
	_umbrellas(xf, b)


func _umbrellas(xf: Transform3D, b: Basis) -> void:
	var colors: Array[Color] = [
		Color(0.95, 0.42, 0.35), Color(0.22, 0.60, 0.86), Color(0.98, 0.80, 0.30)
	]
	for i: int in 3:
		var p: Vector3 = xf * Vector3(5.6 + (i % 2) * 0.8, 0, -4.0 + i * 4.0)
		p.y = _h(p)
		LowPoly.prism(
			st, p + Vector3.DOWN * 0.3, p + Vector3.UP * 2.3, 0.04, 0.04, 5, C_TRIM, false
		)
		LowPoly.prism(
			st, p + Vector3.UP * 1.95, p + Vector3.UP * 2.5, 1.4, 0.05, 8, colors[i], true, true
		)
		var lb: Basis = b.rotated(Vector3.UP, _rng.randf_range(-0.2, 0.2))
		var l: Vector3 = p + lb * Vector3(0.2, 0, 1.0)
		l.y = _h(l)
		LowPoly.box(st, Transform3D(lb, l + Vector3.UP * 0.25), Vector3(1.9, 0.1, 0.65), C_TRIM)
		var back_b: Basis = lb * Basis(Vector3.BACK, deg_to_rad(50))
		LowPoly.box(
			st,
			Transform3D(back_b, l + lb * Vector3(-0.85, 0.55, 0)),
			Vector3(0.7, 0.1, 0.65),
			C_TRIM
		)
		for lx: float in [-0.8, 0.8]:
			var leg := Transform3D(lb, l + lb * Vector3(lx, 0.1, 0))
			LowPoly.box(st, leg, Vector3(0.06, 0.3, 0.6), C_WOOD_DARK)


## The far LOD: one box and one gable per recorded building, into `out`.
func build_simple(out: SurfaceTool) -> void:
	for blk: Array in blocks:
		var xf: Transform3D = blk[0]
		var size: Vector3 = blk[1]
		LowPoly.box(out, xf, size, blk[2])
		var h: float = size.y * 0.5
		var a: Vector3 = xf * Vector3(-size.x * 0.5 - 0.2, h, -size.z * 0.5 - 0.3)
		var b2: Vector3 = xf * Vector3(size.x * 0.5 + 0.2, h, -size.z * 0.5 - 0.3)
		var c: Vector3 = xf * Vector3(size.x * 0.5 + 0.2, h, size.z * 0.5 + 0.3)
		var d: Vector3 = xf * Vector3(-size.x * 0.5 - 0.2, h, size.z * 0.5 + 0.3)
		var top: Vector3 = xf * Vector3(0, h + size.x * 0.3, 0)
		var roof: Color = blk[3]
		LowPoly.tri(out, a, b2, top, roof, top - (a + b2) * 0.5 + Vector3.UP)
		LowPoly.tri(out, b2, c, top, roof, top - (b2 + c) * 0.5 + Vector3.UP)
		LowPoly.tri(out, c, d, top, roof, top - (c + d) * 0.5 + Vector3.UP)
		LowPoly.tri(out, d, a, top, roof, top - (d + a) * 0.5 + Vector3.UP)
