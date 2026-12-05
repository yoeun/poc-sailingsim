@tool
extends "res://scripts/island/island.gd"
## Main town: a big island with a busy marina. A dredged basin behind a rock breakwater holds
## rows of floating slips (mostly full), a fuel dock and a cargo quay with a crane and a coaster.
## The town climbs from a waterfront promenade: rows of pastel shops and houses, a plaza,
## a harbormaster's tower and a church on the hill. A mooring field lies outside the breakwater.
##
## Harbor layout uses (a, b) meters from the town quay: +a out to sea along dock_dir,
## +b along dock_side. The quay edge is at a = QUAY_A.

const BOATS := preload("res://scripts/island/boats.gd")

const QUAY_Y := 1.7
const QUAY_A := 8.0
const BASIN_Y := -4.5
const FLOAT_Y := 0.5
# Breakwater centerlines in (a, b), entrance between the north and east arm ends.
const BREAKWATER := [
	[Vector2(0, -108), Vector2(165, -108)],
	[Vector2(165, -108), Vector2(165, 45)],
	[Vector2(0, 108), Vector2(115, 108)],
]
# Floating walkways: [b, a_start, a_end].
const WALKWAYS := [[-42.0, 14.0, 150.0], [5.0, 14.0, 150.0], [52.0, 14.0, 100.0]]
const CARGO_QUAY := Rect2(QUAY_A, -104.0, 87.0, 24.0)  # a, b, size a, size b

const C_PAVING := Color(0.80, 0.76, 0.68)
const C_CONCRETE := Color(0.72, 0.71, 0.68)
const C_BREAKWATER := Color(0.50, 0.48, 0.45)
const C_FLOAT := Color(0.66, 0.60, 0.52)
const TOWN_WALLS := [Color(0.96, 0.70, 0.62), Color(0.99, 0.87, 0.52), Color(0.55, 0.80, 0.78),
	Color(0.74, 0.70, 0.90), Color(0.97, 0.95, 0.90), Color(0.62, 0.80, 0.55), Color(0.98, 0.78, 0.45),
	Color(0.60, 0.74, 0.90)]
const TOWN_ROOFS := [Color(0.76, 0.33, 0.24), Color(0.20, 0.52, 0.52), Color(0.86, 0.86, 0.83), Color(0.62, 0.30, 0.22)]
const AWNINGS := [Color(0.85, 0.25, 0.22), Color(0.20, 0.45, 0.75), Color(0.15, 0.55, 0.40), Color(0.95, 0.70, 0.20)]

var _p0 := Vector3.ZERO


func _init() -> void:
	seg_core = 48
	seg_inner = 96
	seg_outer = 192


func build() -> void:
	var a := deg_to_rad(dock_angle_deg)
	var u := Vector3(cos(a), 0.0, sin(a))
	_shape.seed = island_seed
	_shape.frequency = 0.025
	_p0 = u * radius_at(a) * 0.92
	super.build()


# ---------------------------------------------------------------- frame helpers

func _ab(p: Vector3) -> Vector2:
	var d := p - _p0
	return Vector2(d.dot(dock_dir), d.dot(dock_side))


func _w(a: float, b: float, y := 0.0) -> Vector3:
	return _p0 + dock_dir * a + dock_side * b + Vector3.UP * y


func _hb() -> Basis:
	return Basis(dock_dir, Vector3.UP, dock_side)


func _breakwater_dist(q: Vector2) -> float:
	var best := 1e9
	for seg: Array in BREAKWATER:
		var s0: Vector2 = seg[0]
		var s1: Vector2 = seg[1]
		var ab := s1 - s0
		var t := clampf((q - s0).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, q.distance_to(s0 + ab * t))
	return best


# ---------------------------------------------------------------- terrain overrides

func _dist_to_pier(_p: Vector3) -> float:
	return 1e6


func _height(s: float, p: Vector2) -> float:
	var h := super._height(s, p)
	var q := _ab(Vector3(p.x, 0, p.y))
	var a := q.x
	var b := absf(q.y)
	if a <= QUAY_A:
		var tw := smoothstep(-120.0, -80.0, a) * (1.0 - smoothstep(118.0, 150.0, b))
		h = lerpf(h, QUAY_Y, tw)
	else:
		var bw := (1.0 - smoothstep(112.0, 128.0, b)) * (1.0 - smoothstep(172.0, 190.0, a))
		h = lerpf(h, minf(h, BASIN_Y), bw)
		if CARGO_QUAY.has_point(q):
			h = QUAY_Y
	if a > -5.0:
		var d := _breakwater_dist(q)
		h = maxf(h, 2.6 - d * d / 7.0)
	return h


func _ground_override(m: Vector3) -> Color:
	var q := _ab(m)
	if q.x > -5.0 and _breakwater_dist(q) < 8.0 and m.y > -3.5:
		return C_BREAKWATER
	if CARGO_QUAY.grow(1.0).has_point(q) and m.y > 0.5:
		return C_CONCRETE
	if q.x > -80.0 and q.x <= QUAY_A + 1.0 and absf(q.y) < 116.0 and m.y > 1.2:
		return C_PAVING
	return Color(0, 0, 0, 0)


func _palm_spot(th: float, s: float, placed: Array, spacing: float) -> Vector3:
	var p := super._palm_spot(th, s, placed, spacing)
	if p == Vector3.INF:
		return p
	var q := _ab(p)
	if q.x > -125.0 and q.x < 200.0 and absf(q.y) < 140.0:
		return Vector3.INF
	return p


func _build_collision(terrain_mesh: Mesh) -> void:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var ts := CollisionShape3D.new()
	ts.shape = terrain_mesh.create_trimesh_shape()
	body.add_child(ts)
	for spec in _colliders:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = spec[1]
		cs.shape = bs
		cs.transform = spec[0]
		body.add_child(cs)
	_adopt(body)


# ---------------------------------------------------------------- harbor (replaces the dock)

func _build_dock(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var hb := _hb()
	# Seawalls along the town quay and the cargo quay.
	LP.box(st, Transform3D(hb, _w(QUAY_A + 0.6, 16.0, QUAY_Y - 3.1)), Vector3(1.2, 6.2, 192.0), C_CONCRETE)
	LP.box(st, Transform3D(hb, _w(QUAY_A + 43.5, -79.4, QUAY_Y - 3.1)), Vector3(87.0, 6.2, 1.2), C_CONCRETE)
	LP.box(st, Transform3D(hb, _w(95.6, -92.0, QUAY_Y - 3.1)), Vector3(1.2, 6.2, 24.0), C_CONCRETE)
	LP.box(st, Transform3D(hb, _w(QUAY_A + 43.5, -92.0, QUAY_Y - 0.15)), Vector3(87.0, 0.4, 24.0), C_CONCRETE)
	# Bollards along the cargo quay.
	for a in range(16, 94, 10):
		LP.prism(st, _w(a, -80.6, QUAY_Y), _w(a, -80.6, QUAY_Y + 0.6), 0.22, 0.26, 6, C_METAL)

	# Floating walkways with finger piers.
	var slips: Array = []  # [center, bow direction]
	for wk: Array in WALKWAYS:
		var b0: float = wk[0]
		var a0: float = wk[1]
		var a1: float = wk[2]
		var c := _w((a0 + a1) * 0.5, b0, FLOAT_Y - 0.15)
		LP.box(st, Transform3D(hb, c), Vector3(a1 - a0, 0.3, 3.0), C_FLOAT)
		# Gangway from the quay down to the float.
		var g0 := _w(QUAY_A + 0.5, b0, QUAY_Y)
		var g1 := _w(a0 + 0.5, b0, FLOAT_Y)
		var gb := Basis.looking_at(g1 - g0, Vector3.UP)
		LP.box(st, Transform3D(gb, (g0 + g1) * 0.5), Vector3(1.6, 0.12, g0.distance_to(g1)), C_METAL.lightened(0.4))
		var a := a0 + 4.0
		while a < a1 - 2.0:
			for side: float in [-1.0, 1.0]:
				LP.box(st, Transform3D(hb, _w(a, b0 + side * 6.5, FLOAT_Y - 0.15)), Vector3(0.9, 0.3, 10.0), C_FLOAT)
				LP.prism(st, _w(a, b0 + side * 11.7, BASIN_Y), _w(a, b0 + side * 11.7, 3.0), 0.18, 0.18, 6, C_WOOD_DARK,
					true, false, C_TRIM)
				if a + 5.5 < a1 - 2.0:
					slips.append([_w(a + 2.75, b0 + side * 7.0), -side * dock_side])
			a += 5.5
		for k in range(int(a0), int(a1), 12):
			LP.prism(st, _w(k, b0 + 1.8, BASIN_Y), _w(k, b0 + 1.8, 3.2), 0.2, 0.2, 6, C_WOOD_DARK, true, false, C_TRIM)
	# Fuel dock at the end of the short walkway.
	var fb: float = WALKWAYS[2][0]
	var fa: float = WALKWAYS[2][2] + 2.0
	LP.box(st, Transform3D(hb, _w(fa, fb, FLOAT_Y - 0.15)), Vector3(4.0, 0.3, 22.0), C_FLOAT)
	LP.box(st, Transform3D(hb, _w(fa, fb + 7.0, FLOAT_Y + 1.25)), Vector3(3.0, 2.5, 3.0), C_TRIM)
	for sgn: float in [-1.0, 1.0]:
		var rb := hb * Basis(Vector3.RIGHT, sgn * deg_to_rad(25))
		LP.box(st, Transform3D(rb, _w(fa, fb + 7.0 + sgn * 0.8, FLOAT_Y + 2.85)), Vector3(3.4, 0.12, 1.9), Color(0.85, 0.2, 0.18))
	for k: float in [-4.0, 0.0]:
		LP.box(st, Transform3D(hb, _w(fa, fb + k, FLOAT_Y + 0.6)), Vector3(0.5, 1.2, 0.7), Color(0.85, 0.2, 0.18))
	# Entrance lights: red on the north arm end, green on the east arm end (red right returning).
	for spec: Array in [[Vector2(165, 45), C_RED_LIGHT], [Vector2(115, 108), C_GREEN_LIGHT]]:
		var e: Vector2 = spec[0]
		var p := _w(e.x, e.y, 2.0)
		LP.prism(st, p, p + Vector3.UP * 4.0, 0.9, 0.7, 8, C_TRIM)
		LP.prism(st, p + Vector3.UP * 4.0, p + Vector3.UP * 6.0, 0.7, 0.6, 8, spec[1])
		LP.prism(st, p + Vector3.UP * 6.0, p + Vector3.UP * 6.6, 0.35, 0.35, 8, Color(1.0, 0.92, 0.6))
	# Breakwater armour stones.
	for seg: Array in BREAKWATER:
		var s0: Vector2 = seg[0]
		var s1: Vector2 = seg[1]
		var n := int(s0.distance_to(s1) / 2.5)
		for i in n:
			var q := s0.lerp(s1, (i + rng.randf()) / n) + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
			var p := _w(q.x, q.y)
			p.y = height_at(p.x, p.z) + 0.2
			LP.blob(st, p, Vector3.ONE * rng.randf_range(1.3, 2.2), C_BREAKWATER, rng, 0.3, 0.06)
	# Cargo quay: crane, containers, crates.
	_crane(st, _w(55.0, -86.0, QUAY_Y))
	var cols := [Color(0.75, 0.25, 0.18), Color(0.20, 0.42, 0.68), Color(0.25, 0.55, 0.35), Color(0.90, 0.65, 0.20)]
	for i in 8:
		var ca := 68.0 + (i % 4) * 6.5
		var cb := -96.0 + (i / 4) * 3.0
		for lvl in rng.randi_range(1, 2):
			LP.box(st, Transform3D(hb, _w(ca, cb, QUAY_Y + 1.3 + lvl * 2.6)), Vector3(6.0, 2.6, 2.5), cols[rng.randi() % 4])
	for i in 10:
		_crate(st, rng, _w(rng.randf_range(20, 45), rng.randf_range(-100, -88), QUAY_Y), hb)
	_colliders.append([Transform3D(hb, _w(QUAY_A + 43.5, -92.0, 0.0)), Vector3(87.0, 4.0, 24.0)])

	_place_boats(rng, slips, st)
	return st.commit()


const C_RED_LIGHT := Color(0.82, 0.18, 0.16)
const C_GREEN_LIGHT := Color(0.10, 0.55, 0.25)


func _crane(st: SurfaceTool, base: Vector3) -> void:
	var y := Color(0.95, 0.75, 0.15)
	var hb := _hb()
	for k: Vector2 in [Vector2(-2, -2), Vector2(2, -2), Vector2(-2, 2), Vector2(2, 2)]:
		LP.prism(st, base + hb * Vector3(k.x, 0, k.y), base + hb * Vector3(k.x * 0.4, 6.0, k.y * 0.4), 0.2, 0.2, 5, y)
	LP.box(st, Transform3D(hb, base + Vector3.UP * 7.0), Vector3(2.8, 2.2, 2.8), y)
	LP.box(st, Transform3D(hb, base + hb * Vector3(0, 7.2, 1.4) + Vector3.UP * 0.0), Vector3(1.6, 1.4, 0.05), C_GLASS)
	var j0 := base + Vector3.UP * 8.4
	var j1 := base + hb * Vector3(0, 16.0, 22.0)
	LP.prism(st, j0, j1, 0.35, 0.2, 4, y)
	LP.prism(st, j0, base + hb * Vector3(0, 9.5, -7.0), 0.3, 0.3, 4, y)
	LP.box(st, Transform3D(hb, base + hb * Vector3(0, 9.0, -7.0)), Vector3(2.0, 1.6, 1.6), C_METAL)
	LP.prism(st, j1, j1 + Vector3.DOWN * 9.0, 0.03, 0.03, 4, C_METAL)
	LP.box(st, Transform3D(hb, j1 + Vector3.DOWN * 9.3), Vector3(0.6, 0.4, 0.6), C_METAL)


func _place_boats(rng: RandomNumberGenerator, slips: Array, st: SurfaceTool) -> void:
	var meshes: Array[Mesh] = [
		BOATS.sloop_mesh(), BOATS.sloop_mesh(BOATS.WHITE, Color(0.15, 0.45, 0.30)),
		BOATS.sloop_mesh(BOATS.NAVY), BOATS.sloop_mesh(Color(0.62, 0.16, 0.13), Color(0.85, 0.85, 0.80)),
		BOATS.motorboat_mesh(), BOATS.motorboat_mesh(BOATS.WHITE, Color(0.20, 0.50, 0.75)),
	]
	var weights := [0.3, 0.12, 0.12, 0.08, 0.23, 0.15]
	var xforms: Array = []
	for m in meshes:
		xforms.append([])
	var add := func(pos: Vector3, bow: Vector3, sc: float) -> void:
		var r := rng.randf()
		var k := 0
		while k < weights.size() - 1 and r > weights[k]:
			r -= weights[k]
			k += 1
		var b := Basis.looking_at(bow, Vector3.UP).scaled(Vector3.ONE * sc)
		xforms[k].append(Transform3D(b, pos))
	for s: Array in slips:
		if rng.randf() < 0.85:
			var sc := rng.randf_range(0.8, 1.15)
			var pos: Vector3 = s[0]
			var bow: Vector3 = s[1]
			add.call(pos - bow * (9.75 * sc * 0.5 - 4.5), bow, sc)
	# Boat at the fuel dock.
	add.call(_w(WALKWAYS[2][2] + 6.2, WALKWAYS[2][0] - 2.0), dock_side, 1.0)
	# Mooring field outside the breakwater.
	for i in 10:
		var p := _w(rng.randf_range(195, 260), rng.randf_range(-90, 60))
		if height_at(p.x, p.z) < -3.0:
			LP.blob(st, p, Vector3(0.5, 0.45, 0.5), C_TRIM, rng, 0.04, 0.0)
			add.call(p - dock_dir.rotated(Vector3.UP, 0.4) * 6.0, dock_dir.rotated(Vector3.UP, 0.4), rng.randf_range(0.9, 1.2))
	var mat := BOATS.material()
	for k in meshes.size():
		var list: Array = xforms[k]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[k]
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Boats%d" % k
		mmi.multimesh = mm
		mmi.material_override = mat
		_adopt(mmi)
	# The island coaster at the cargo quay.
	var ship := MeshInstance3D.new()
	ship.name = "Coaster"
	ship.mesh = BOATS.freighter_mesh()
	ship.material_override = mat
	ship.transform = Transform3D(Basis.looking_at(dock_dir, Vector3.UP), _w(42.0, -75.0))
	_adopt(ship)



# ---------------------------------------------------------------- town (replaces the village)

func _build_buildings(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := _st()
	var hb := _hb()
	# Waterfront rows. Gaps make streets; the plaza breaks the first row.
	var rows := [[-17.0, 12.0, 1, 3], [-41.0, 14.0, 2, 4], [-63.0, 10.0, 1, 2]]
	for row: Array in rows:
		var a: float = row[0]
		var depth: float = row[1]
		var b := -74.0
		while b < 112.0:
			var w := rng.randf_range(8.0, 13.0)
			if b + w > 112.0:
				break
			var mid := b + w * 0.5
			var street := absf(mid + 22.0) < 6.0 or absf(mid - 70.0) < 6.0
			var plaza: bool = a > -20.0 and mid > 4.0 and mid < 34.0
			if not street and not plaza:
				var floors := rng.randi_range(row[2], row[3])
				_townhouse(st, rng, _w(a, mid), hb, w - rng.randf_range(0.0, 0.6), depth, floors)
			b += w + (6.0 if street else rng.randf_range(0.0, 1.2))
	# Plaza with a fountain.
	var pc := _w(-15.0, 19.0, QUAY_Y)
	LP.prism(st, pc, pc + Vector3.UP * 0.6, 3.0, 3.0, 10, C_TRIM)
	LP.prism(st, pc + Vector3.UP * 0.6, pc + Vector3.UP * 0.65, 2.7, 2.7, 10, Color(0.35, 0.75, 0.85))
	LP.prism(st, pc, pc + Vector3.UP * 2.2, 0.35, 0.25, 8, C_TRIM)
	# Harbormaster's tower by the east breakwater root.
	var hm := _w(-3.0, 100.0, QUAY_Y)
	LP.box(st, Transform3D(hb, hm + Vector3.UP * 4.5), Vector3(6.0, 9.0, 6.0), C_TRIM)
	LP.box(st, Transform3D(hb, hm + Vector3.UP * 10.0), Vector3(5.0, 2.0, 5.0), C_GLASS)
	LP.box(st, Transform3D(hb, hm + Vector3.UP * 11.2), Vector3(6.4, 0.4, 6.4), C_RED_LIGHT)
	LP.prism(st, hm + Vector3.UP * 11.4, hm + Vector3.UP * 18.0, 0.07, 0.05, 5, C_METAL)
	LP.box(st, Transform3D(hb, hm + Vector3.UP * 17.3 + dock_side * 0.8), Vector3(0.04, 0.9, 1.5), Color(0.2, 0.4, 0.8))
	for k in 3:
		LP.box(st, Transform3D(hb, hm + Vector3.UP * (2.0 + k * 2.8) + dock_dir * 3.01), Vector3(0.05, 1.2, 3.0), C_GLASS)
	_colliders.append([Transform3D(hb, hm + Vector3.UP * 5.0), Vector3(6.0, 10.0, 6.0)])
	# Church on the hill.
	var ch := _w(-105.0, -8.0)
	ch.y = height_at(ch.x, ch.z)
	var cb := hb
	LP.box(st, Transform3D(cb, ch + Vector3.UP * 3.5), Vector3(16.0, 9.0, 9.0), C_TRIM)
	for sgn: float in [-1.0, 1.0]:
		var rb := cb * Basis(Vector3.RIGHT, sgn * deg_to_rad(35))
		LP.box(st, Transform3D(rb, ch + Vector3.UP * 9.6 + dock_side * sgn * 2.4), Vector3(16.6, 0.25, 5.9), C_ROOF)
	var tw := ch + dock_dir * 9.0
	LP.box(st, Transform3D(cb, tw + Vector3.UP * 8.0), Vector3(4.0, 18.0, 4.0), C_TRIM)
	LP.box(st, Transform3D(cb, tw + Vector3.UP * 14.0 + dock_dir * 2.01), Vector3(0.05, 1.6, 1.0), C_GLASS)
	LP.prism(st, tw + Vector3.UP * 17.0, tw + Vector3.UP * 23.0, 2.6, 0.05, 4, C_ROOF, true, true)
	LP.prism(st, tw + Vector3.UP * 22.8, tw + Vector3.UP * 24.5, 0.06, 0.06, 4, C_METAL)
	# Warehouses behind the cargo quay.
	for k in 2:
		_shed(st, rng, _w(-12.0 - k * 16.0, -92.0, QUAY_Y), hb)
	# Promenade: lamp posts, benches, palms.
	var trunks := _st()
	var fronds := _st()
	var b2 := -76.0
	while b2 < 112.0:
		var lp := _w(QUAY_A - 2.0, b2, QUAY_Y)
		LP.prism(st, lp, lp + Vector3.UP * 3.6, 0.07, 0.05, 6, C_METAL)
		LP.box(st, Transform3D(hb, lp + Vector3.UP * 3.75), Vector3(0.35, 0.35, 0.35), Color(1.0, 0.9, 0.6))
		if absf(b2 + 22.0) > 6.0 and absf(b2 - 70.0) > 6.0:
			var pp := _w(-4.0, b2 + 6.0, QUAY_Y)
			LP.prism(st, pp, pp + Vector3.UP * 0.5, 0.9, 0.9, 6, C_CONCRETE)
			FLORA.palm(trunks, fronds, rng, pp + Vector3.UP * 0.4, dock_dir, rng.randf_range(0.05, 0.2))
			LP.box(st, Transform3D(hb, _w(QUAY_A - 3.0, b2 + 3.0, QUAY_Y + 0.25)), Vector3(0.6, 0.5, 1.8), C_WOOD_DARK)
		b2 += 12.0
	var leaves := StandardMaterial3D.new()
	leaves.vertex_color_use_as_albedo = true
	leaves.vertex_color_is_srgb = true
	leaves.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add_mesh("PromenadePalms", trunks.commit(), leaves)
	_add_mesh("PromenadeFronds", fronds.commit(), leaves)
	return st.commit()


## Town building facing the harbor (+a). `center` is the ground point at the middle of the footprint.
func _townhouse(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, hb: Basis, width: float, depth: float,
		floors: int) -> void:
	var g := _ground_max(center, hb, depth * 0.5, width * 0.5)
	var base := Vector3(center.x, g.y, center.z)
	var X := Transform3D(hb, base)
	var fh := 3.2
	var h := floors * fh
	var wall: Color = TOWN_WALLS[rng.randi() % TOWN_WALLS.size()]
	var roof: Color = TOWN_ROOFS[rng.randi() % TOWN_ROOFS.size()]
	_colliders.append([Transform3D(hb, base + Vector3.UP * h * 0.5), Vector3(depth, h, width)])
	_lbox(st, X, Vector3(0, h * 0.5 - (g.y - g.x) * 0.5, 0), Vector3(depth, h + (g.y - g.x), width), wall)
	var fx := depth * 0.5
	# Shopfront and awning on the ground floor.
	_lbox(st, X, Vector3(fx + 0.02, 1.3, 0), Vector3(0.05, 2.2, width - 1.6), C_GLASS)
	_lbox(st, X, Vector3(fx + 0.04, 1.3, 0), Vector3(0.05, 0.12, width - 1.6), C_TRIM)
	_lbox(st, X, Vector3(fx + 0.8, 2.75, 0), Vector3(1.7, 0.08, width - 1.0), AWNINGS[rng.randi() % AWNINGS.size()],
		Vector3(0, 0, -0.35))
	# Windows on the upper floors, with a balcony sometimes.
	var nwin := maxi(1, int(width / 2.4))
	for f in range(1, floors):
		var y := f * fh + 1.5
		for i in nwin:
			var z := -width * 0.5 + (i + 0.5) * width / nwin
			_lbox(st, X, Vector3(fx + 0.02, y, z), Vector3(0.05, 1.4, 0.9), C_GLASS)
			_lbox(st, X, Vector3(fx + 0.05, y - 0.78, z), Vector3(0.12, 0.08, 1.1), C_TRIM)
		if rng.randf() < 0.35:
			_lbox(st, X, Vector3(fx + 0.6, f * fh + 0.05, 0), Vector3(1.2, 0.12, width * 0.6), C_TRIM)
			_lbox(st, X, Vector3(fx + 1.15, f * fh + 0.55, 0), Vector3(0.06, 0.9, width * 0.6), C_TRIM)
	# Roof: gable along the street, gable facing the harbor, or flat with a parapet.
	var kind := rng.randi() % 3
	var pitch := deg_to_rad(30.0)
	if kind == 0:
		var half := depth * 0.5 + 0.3
		var ridge := half * tan(pitch)
		for sgn: float in [-1.0, 1.0]:
			_lbox(st, X, Vector3(sgn * half * 0.5, h + ridge * 0.5 + 0.08, 0), Vector3(half / cos(pitch) + 0.05, 0.16, width + 0.4),
				roof, Vector3(0, 0, -sgn * pitch))
		for sgn: float in [-1.0, 1.0]:
			LP.tri(st, X * Vector3(-depth * 0.5, h, sgn * width * 0.5), X * Vector3(depth * 0.5, h, sgn * width * 0.5),
				X * Vector3(0, h + ridge - 0.2, sgn * width * 0.5), wall, hb * Vector3(0, 0, sgn))
	elif kind == 1:
		var half := width * 0.5 + 0.3
		var ridge := half * tan(pitch)
		for sgn: float in [-1.0, 1.0]:
			_lbox(st, X, Vector3(0, h + ridge * 0.5 + 0.08, sgn * half * 0.5), Vector3(depth + 0.4, 0.16, half / cos(pitch) + 0.05),
				roof, Vector3(sgn * pitch, 0, 0))
		for sgn: float in [-1.0, 1.0]:
			LP.tri(st, X * Vector3(sgn * depth * 0.5, h, -width * 0.5), X * Vector3(sgn * depth * 0.5, h, width * 0.5),
				X * Vector3(sgn * depth * 0.5, h + ridge - 0.2, 0), wall, hb * Vector3(sgn, 0, 0))
	else:
		_lbox(st, X, Vector3(0, h + 0.3, 0), Vector3(depth + 0.1, 0.6, width + 0.1), C_TRIM)
		_lbox(st, X, Vector3(0, h + 0.05, 0), Vector3(depth - 0.6, 0.1, width - 0.6), Color(0.55, 0.53, 0.50))


# ---------------------------------------------------------------- preview

func get_preview_info() -> Dictionary:
	return {
		"berths": [],
		"views": {
			"aerial": [_w(290, -200, 140), _w(50, 0, 0), 55.0],
			"entrance": [_w(200, 120, 12), _w(40, 0, 2), 58.0],
			"slips": [_w(140, 28, 3.5), _w(20, 10, 3), 62.0],
			"town": [_w(45, -15, 9), _w(-25, 25, 6), 60.0],
			"cargo": [_w(115, -50, 12), _w(45, -88, 4), 58.0],
		},
	}
