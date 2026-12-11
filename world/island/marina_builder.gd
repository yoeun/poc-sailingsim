@tool
class_name MarinaBuilder
extends RefCounted
## MARINA islands (#91, ported from poc/scripts/island/marina.gd): the harbour town. The
## rubble breakwater (#807a73) round a basin dredged flat to 4 m, a town quay wall, the cargo
## quay with a crane, containers and a moored freighter, three floating walkways with finger
## piers and 20 slips (14 boats, 6 free visitor berths), a floating fuel pontoon with a pump
## house, the harbourmaster's office at the head of the walkways and the town: rows of low-poly
## townhouses, a church tower on the hill, palms and lamps along the waterfront. A cold-water
## region (#74) gets painted timber houses and no palms. Layout from
## IslandShapes.MarinaShape (a, b). The pontoons, fingers, slip boats and the freighter float:
## Island.update_floating lifts them with the tide (Waves.tide_m); quays stay where they are.
## Every structure adds ContactShapes (#90). The breakwater lights and channel buoys are
## MarkData (MarkPlacer, MarksLayer).

const C_PAVING := Color(0.80, 0.76, 0.68)
const C_PAVING_COLD := Color(0.62, 0.61, 0.58)
const C_CONCRETE := Color(0.72, 0.71, 0.68)
const C_BREAKWATER := Color("#807a73")
const C_FLOAT := Color(0.66, 0.60, 0.52)
const C_FLOAT_EDGE := Color(0.45, 0.42, 0.38)
const C_TRIM := Color(0.96, 0.95, 0.91)
const C_METAL := Color(0.24, 0.25, 0.27)
const C_GLASS := Color(0.12, 0.20, 0.26)
const C_WOOD_DARK := Color(0.40, 0.29, 0.19)
const C_ROOF := Color(0.76, 0.33, 0.24)
const C_RED := Color(0.85, 0.20, 0.18)
const C_CRANE := Color(0.95, 0.75, 0.15)
const C_LAMP := Color(1.0, 0.9, 0.6)
const C_WATER := Color(0.35, 0.75, 0.85)
const TOWN_WALLS: Array[Color] = [
	Color(0.96, 0.70, 0.62),
	Color(0.99, 0.87, 0.52),
	Color(0.55, 0.80, 0.78),
	Color(0.74, 0.70, 0.90),
	Color(0.97, 0.95, 0.90),
	Color(0.62, 0.80, 0.55),
	Color(0.98, 0.78, 0.45),
	Color(0.60, 0.74, 0.90),
]
const TOWN_ROOFS: Array[Color] = [
	Color(0.76, 0.33, 0.24),
	Color(0.20, 0.52, 0.52),
	Color(0.86, 0.86, 0.83),
	Color(0.62, 0.30, 0.22)
]
const AWNINGS: Array[Color] = [
	Color(0.85, 0.25, 0.22),
	Color(0.20, 0.45, 0.75),
	Color(0.15, 0.55, 0.40),
	Color(0.95, 0.70, 0.20)
]
## Issue #74's colder town: painted timber.
const COLD_WALLS: Array[Color] = [
	Color(0.62, 0.30, 0.24),
	Color(0.86, 0.85, 0.80),
	Color(0.55, 0.60, 0.62),
	Color(0.80, 0.70, 0.48),
	Color(0.42, 0.50, 0.44),
	Color(0.30, 0.36, 0.44),
]
const COLD_ROOFS: Array[Color] = [
	Color(0.22, 0.24, 0.26), Color(0.30, 0.34, 0.30), Color(0.45, 0.20, 0.16)
]
const CONTAINERS: Array[Color] = [
	Color(0.75, 0.25, 0.18),
	Color(0.20, 0.42, 0.68),
	Color(0.25, 0.55, 0.35),
	Color(0.90, 0.65, 0.20)
]
## Townhouse rows: (a, depth, min floors, max floors).
const ROWS: Array[Vector4] = [
	Vector4(-17.0, 12.0, 1, 3), Vector4(-41.0, 14.0, 2, 4), Vector4(-63.0, 10.0, 1, 2)
]
const ROW_B := Vector2(-74.0, 112.0)
const STREETS_B: Array[float] = [-22.0, 70.0]
const PLAZA_B := Vector2(4.0, 34.0)
const MAX_HOUSES: int = 40
const FLOOR_H: float = 3.2
const HARBOURMASTER := Vector2(-3.0, 5.0)  # (a, b): at the head of the walkways
const CHURCH := Vector2(-105.0, -8.0)
const WAREHOUSES: Array[Vector2] = [Vector2(-14.0, -93.0), Vector2(-34.0, -93.0)]
const CRANE := Vector2(31.0, -94.0)
const PROMENADE_A: float = -4.0
const PROMENADE_STEP_M: float = 12.0
const PILE_STEP_M: float = 4.0
const GANGWAY_W: float = 1.6
const SLIP_BOATS: int = 14
const SLIP_BOAT_SCALE := Vector2(0.85, 1.05)
const MOORED_HALF := Vector2(1.5, 4.5)  # contact box of a moored boat (as Island's)
const MOORED_TOP_M: float = 1.0
const FREIGHTER_TOP_M: float = 3.0
const STONE_STEP_M: float = 2.5
const STONE_SIZE := Vector2(1.3, 2.2)
const TOWN_KEEP := Rect2(-130.0, -140.0, 330.0, 280.0)  # (a, b): no trees in town or harbour


## Builds the harbour and town into isl; returns the cargo, fuel and visitor DockData (world).
static func build(
	isl: Island, s: IslandShapes.MarinaShape, rng: RandomNumberGenerator, cold: bool
) -> Array[DockData]:
	var hb := Basis(s.out_dir, Vector3.UP, s.side_dir)
	var fixed: SurfaceTool = LowPoly.new_st()
	var far: SurfaceTool = LowPoly.new_st()
	_quays(fixed, far, s, hb, rng)
	_breakwater(fixed, s, rng)
	_crane(fixed, s.at(CRANE.x, CRANE.y, s.quay_y), hb)
	_containers(fixed, s, hb, rng)
	_town(fixed, far, s, hb, rng, cold)
	var mi := MeshInstance3D.new()
	mi.mesh = fixed.commit()
	mi.material_override = LowPoly.material()
	isl.adopt(mi, "Harbour", 0.0, Island.LOD_BUILDINGS_M)
	var fm := MeshInstance3D.new()
	fm.mesh = far.commit()
	fm.material_override = LowPoly.material()
	isl.adopt(fm, "BuildingsFar", Island.LOD_BUILDINGS_M, Island.LOD_IMPOSTOR_M)
	if not cold:
		_palms(isl, s, rng)
	_floating(isl, s, hb, rng)
	_fixed_contacts(isl, s, hb)
	return docks(s)


## Colour of a terrain triangle at local m (mean of its corners), or alpha 0 for the default.
static func ground_override(s: IslandShapes.MarinaShape, m: Vector3, cold: bool) -> Color:
	var q: Vector2 = s.ab(Vector2(m.x, m.z))
	if q.x > -5.0 and s.breakwater_dist(q) < s.BREAKWATER_ROCK_M and m.y > -3.5:
		return C_BREAKWATER
	if s.CARGO_LAND.grow(1.0).has_point(q) and m.y > 0.5:
		return C_CONCRETE
	if q.x > -80.0 and q.x <= s.QUAY_A + 1.0 and absf(q.y) < 116.0 and m.y > s.quay_y - 0.5:
		return C_PAVING_COLD if cold else C_PAVING
	return Color(0, 0, 0, 0)


## True where trees and bushes keep off (the town and the harbour), local point p.
static func in_town(s: IslandShapes.MarinaShape, p: Vector2) -> bool:
	return TOWN_KEEP.has_point(s.ab(p))


## The marina's docks in world space: cargo quay, fuel pontoon, visitor slips.
static func docks(s: IslandShapes.MarinaShape) -> Array[DockData]:
	var out: Array[DockData] = []
	var base: String = str(s.data.id)
	var entrance: Vector3 = s.world * _v3(s.entrance_local())
	var cargo: Array[Transform3D] = s.cargo_berths()
	var cb: float = s.CARGO_QUAY.end.y + s.BERTH_OFF_M
	var ca: float = (s.CARGO_BERTHS_A[0] + s.CARGO_BERTHS_A[-1]) * 0.5
	out.append(
		_dock(
			s,
			base + "_cargo",
			cargo,
			s.approach_ab(ca, cb, 0.0, 1.0),
			s.dir_ab(0, 1),
			s.ALONGSIDE_MAX
		)
	)
	var fuel: Array[Transform3D] = s.fuel_berths()
	var fb: float = s.FUEL_DOCK.position.y - s.BERTH_OFF_M
	var fa: float = (s.FUEL_BERTHS_A[0] + s.FUEL_BERTHS_A[-1]) * 0.5
	out.append(
		_dock(
			s,
			base + "_fuel",
			fuel,
			s.approach_ab(fa, fb, 0.0, -1.0),
			s.dir_ab(0, -1),
			s.FUEL_MAX_LONG
		)
	)
	out[1].berth_max[1] = s.FUEL_MAX_SHORT  # the second berth is shorter, see FUEL_MAX_LONG
	var slips: Array[Transform3D] = s.slips()
	var free: Array[Transform3D] = []
	var mean_b: float = 0.0
	var max_a: float = 0.0
	for i: int in s.free_slips():
		free.append(slips[i])
		var q: Vector2 = s.ab(Vector2(slips[i].origin.x, slips[i].origin.z))
		mean_b += q.y / s.FREE_SLIPS
		max_a = maxf(max_a, q.x)
	var vp: Vector2 = s.approach_ab(max_a, mean_b, 1.0, 0.0)
	out.append(_dock(s, base + "_visitor", free, vp, s.dir_ab(1, 0), s.SLIP_MAX))
	for dd: DockData in out:
		dd.entrance_point = Vector2(entrance.x, entrance.z)
	out[0].services = PackedStringArray(["cargo", "market"])
	out[0].market_id = s.data.id
	out[1].services = PackedStringArray(["fuel", "repair"])
	out[2].services = PackedStringArray()
	return out


static func _dock(
	s: IslandShapes.MarinaShape,
	id: String,
	berths: Array[Transform3D],
	approach: Vector2,
	out_dir: Vector3,
	limit: Vector3
) -> DockData:
	var dd := DockData.new()
	dd.id = StringName(id)
	dd.island_id = s.data.id
	var c := Vector3.ZERO
	for b: Transform3D in berths:
		var w: Transform3D = s.world * b
		dd.berths.append(w)
		dd.berth_max.append(limit)
		c += w.origin / berths.size()
	dd.position = Vector2(c.x, c.z)
	var wd: Vector3 = s.world.basis * out_dir
	dd.heading_deg = fposmod(rad_to_deg(atan2(wd.x, -wd.z)), 360.0)
	var ap: Vector3 = s.world * _v3(approach)
	dd.approach_point = Vector2(ap.x, ap.z)
	return dd


static func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)


# ---------------------------------------------------------------- fixed structures


static func _quays(
	st: SurfaceTool,
	far: SurfaceTool,
	s: IslandShapes.MarinaShape,
	hb: Basis,
	rng: RandomNumberGenerator
) -> void:
	var qy: float = s.quay_y
	var floor_y: float = s.BASIN_Y - s.data.dredge_m
	var wall_h: float = qy - floor_y
	# The town quay wall from the cargo quay to the north breakwater root.
	var wb := Vector2(s.CARGO_QUAY.end.y, 108.0)
	var wall := Vector3(1.2, wall_h, wb.y - wb.x)
	var wc: Vector3 = s.at(s.QUAY_A + 0.6, (wb.x + wb.y) * 0.5, floor_y + wall_h * 0.5)
	LowPoly.box(st, Transform3D(hb, wc), wall, C_CONCRETE)
	LowPoly.box(far, Transform3D(hb, wc), wall, C_CONCRETE)
	# The cargo quay deck: solid at the back, on piles over the basin at its berth face.
	var cq: Rect2 = s.CARGO_QUAY
	var deck := Vector3(cq.size.x, 0.5, cq.size.y)
	var dc: Vector3 = s.at(cq.get_center().x, cq.get_center().y, qy - 0.25)
	LowPoly.box(st, Transform3D(hb, dc), deck, C_CONCRETE)
	LowPoly.box(far, Transform3D(hb, dc), deck, C_CONCRETE)
	var skirt := Vector3(cq.size.x, 1.0, 0.4)  # the face beam with its rubber fenders
	LowPoly.box(
		st, Transform3D(hb, s.at(cq.get_center().x, cq.end.y - 0.2, qy - 0.9)), skirt, C_CONCRETE
	)
	var end_skirt := Vector3(0.4, 1.0, cq.size.y)
	var ec: Vector3 = s.at(cq.end.x - 0.2, cq.get_center().y, qy - 0.9)
	LowPoly.box(st, Transform3D(hb, ec), end_skirt, C_CONCRETE)
	var a: float = cq.position.x + 2.0
	while a < cq.end.x:
		var b: float = s.CARGO_LAND.end.y + 2.0
		while b < cq.end.y:
			var top: Vector3 = s.at(a, b, qy - 0.5)
			LowPoly.prism(
				st,
				Vector3(top.x, floor_y, top.z),
				top,
				0.25,
				0.25,
				4,
				C_CONCRETE.darkened(0.2),
				false
			)
			b += PILE_STEP_M
		a += PILE_STEP_M * 2.0
	var fa: float = cq.position.x + 4.0
	while fa < cq.end.x:  # fenders and bollards along the face
		var f: Vector3 = s.at(fa, cq.end.y + 0.15, qy - 1.0)
		LowPoly.box(st, Transform3D(hb, f), Vector3(1.2, 1.4, 0.3), C_METAL)
		var bo: Vector3 = s.at(fa + 2.0, cq.end.y - 0.6, qy)
		LowPoly.prism(st, bo, bo + Vector3.UP * 0.6, 0.22, 0.26, 6, C_METAL)
		fa += 10.0
	# Warehouses behind the cargo quay.
	for w: Vector2 in WAREHOUSES:
		var g: Vector3 = s.at(w.x, w.y, qy)
		_shed(st, far, Transform3D(hb, g), Vector3(14.0, 7.0, 18.0), rng)
	# The harbourmaster's office: a small tower with a glazed watch room and a flag mast.
	var hm: Vector3 = s.at(HARBOURMASTER.x, HARBOURMASTER.y, qy)
	LowPoly.box(st, Transform3D(hb, hm + Vector3.UP * 4.5), Vector3(6.0, 9.0, 6.0), C_TRIM)
	LowPoly.box(far, Transform3D(hb, hm + Vector3.UP * 5.5), Vector3(6.0, 11.0, 6.0), C_TRIM)
	LowPoly.box(st, Transform3D(hb, hm + Vector3.UP * 10.0), Vector3(5.0, 2.0, 5.0), C_GLASS)
	LowPoly.box(st, Transform3D(hb, hm + Vector3.UP * 11.2), Vector3(6.4, 0.4, 6.4), C_RED)
	LowPoly.prism(st, hm + Vector3.UP * 11.4, hm + Vector3.UP * 18.0, 0.07, 0.05, 5, C_METAL)
	LowPoly.box(
		st,
		Transform3D(hb, hm + Vector3.UP * 17.3 + s.side_dir * 0.8),
		Vector3(0.04, 0.9, 1.5),
		Color(0.2, 0.4, 0.8)
	)
	for k: int in 3:
		var wp: Vector3 = hm + Vector3.UP * (2.0 + k * 2.8) + s.out_dir * 3.01
		LowPoly.box(st, Transform3D(hb, wp), Vector3(0.05, 1.2, 3.0), C_GLASS)


static func _breakwater(
	st: SurfaceTool, s: IslandShapes.MarinaShape, rng: RandomNumberGenerator
) -> void:
	for seg: Vector4 in s.BREAKWATER:
		var s0 := Vector2(seg.x, seg.y)
		var s1 := Vector2(seg.z, seg.w)
		var n: int = int(s0.distance_to(s1) / STONE_STEP_M)
		for i: int in n:
			var q: Vector2 = s0.lerp(s1, (i + rng.randf()) / n)
			q += Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
			var size: float = rng.randf_range(STONE_SIZE.x, STONE_SIZE.y)
			var p: Vector3 = s.at(q.x, q.y)
			p.y = s.height_local(Vector2(p.x, p.z)) + 0.2
			LowPoly.blob(st, p, Vector3.ONE * size, C_BREAKWATER, rng, 0.3, 0.06)


static func _crane(st: SurfaceTool, base: Vector3, hb: Basis) -> void:
	for k: Vector2 in [Vector2(-2, -2), Vector2(2, -2), Vector2(-2, 2), Vector2(2, 2)]:
		var foot: Vector3 = base + hb * Vector3(k.x, 0, k.y)
		var top: Vector3 = base + hb * Vector3(k.x * 0.4, 6.0, k.y * 0.4)
		LowPoly.prism(st, foot, top, 0.2, 0.2, 5, C_CRANE)
	LowPoly.box(st, Transform3D(hb, base + Vector3.UP * 7.0), Vector3(2.8, 2.2, 2.8), C_CRANE)
	LowPoly.box(
		st, Transform3D(hb, base + hb * Vector3(0, 7.2, 1.42)), Vector3(1.6, 1.4, 0.05), C_GLASS
	)
	var j0: Vector3 = base + Vector3.UP * 8.4
	var j1: Vector3 = base + hb * Vector3(0, 16.0, 22.0)  # the jib reaches out over the ship
	LowPoly.prism(st, j0, j1, 0.35, 0.2, 4, C_CRANE)
	LowPoly.prism(st, j0, base + hb * Vector3(0, 9.5, -7.0), 0.3, 0.3, 4, C_CRANE)
	LowPoly.box(
		st, Transform3D(hb, base + hb * Vector3(0, 9.0, -7.0)), Vector3(2.0, 1.6, 1.6), C_METAL
	)
	LowPoly.prism(st, j1, j1 + Vector3.DOWN * 9.0, 0.03, 0.03, 4, C_METAL)
	LowPoly.box(st, Transform3D(hb, j1 + Vector3.DOWN * 9.3), Vector3(0.6, 0.4, 0.6), C_METAL)


static func _containers(
	st: SurfaceTool, s: IslandShapes.MarinaShape, hb: Basis, rng: RandomNumberGenerator
) -> void:
	for i: int in 8:
		var ca: float = 58.0 + (i % 4) * 6.5
		var cb: float = -100.0 + (i / 4) * 3.0
		for lvl: int in rng.randi_range(1, 2):
			var c: Vector3 = s.at(ca, cb, s.quay_y + 1.3 + lvl * 2.6 - 2.6)
			LowPoly.box(st, Transform3D(hb, c), Vector3(6.0, 2.6, 2.5), CONTAINERS[rng.randi() % 4])


static func _shed(
	st: SurfaceTool, far: SurfaceTool, xf: Transform3D, d: Vector3, rng: RandomNumberGenerator
) -> void:
	var wall: Color = LowPoly.vary(Color(0.78, 0.74, 0.66), rng, 0.04)
	LowPoly.box(st, xf.translated_local(Vector3.UP * d.y * 0.5), d, wall)
	LowPoly.box(far, xf.translated_local(Vector3.UP * d.y * 0.5), d, wall)
	for sgn: float in [-1.0, 1.0]:
		var rb: Basis = xf.basis * Basis(Vector3.RIGHT, sgn * deg_to_rad(20))
		var c: Vector3 = xf * Vector3(0, d.y + 1.3, sgn * d.z * 0.25)
		LowPoly.box(
			st, Transform3D(rb, c), Vector3(d.x + 0.4, 0.2, d.z * 0.55), C_METAL.lightened(0.3)
		)
	LowPoly.box(
		st,
		xf.translated_local(Vector3(d.x * 0.5 + 0.02, 2.0, 0)),
		Vector3(0.05, 4.0, 5.0),
		C_WOOD_DARK
	)


# ---------------------------------------------------------------- town


static func _town(
	st: SurfaceTool,
	far: SurfaceTool,
	s: IslandShapes.MarinaShape,
	hb: Basis,
	rng: RandomNumberGenerator,
	cold: bool
) -> void:
	var walls: Array[Color] = COLD_WALLS if cold else TOWN_WALLS
	var roofs: Array[Color] = COLD_ROOFS if cold else TOWN_ROOFS
	var houses: int = 0
	for row: Vector4 in ROWS:
		var a: float = row.x
		var depth: float = row.y
		var b: float = ROW_B.x
		while b < ROW_B.y and houses < MAX_HOUSES:
			var w: float = rng.randf_range(8.0, 13.0)
			var gap: float = rng.randf_range(0.0, 1.2)
			var floors: int = rng.randi_range(int(row.z), int(row.w))
			var shrink: float = rng.randf_range(0.0, 0.6)
			if b + w > ROW_B.y:
				break
			var mid: float = b + w * 0.5
			var street: bool = false
			for sb: float in STREETS_B:
				street = street or absf(mid - sb) < 6.0
			var plaza: bool = a > -20.0 and mid > PLAZA_B.x and mid < PLAZA_B.y
			if not street and not plaza:
				var g: Vector3 = s.at(a, mid)
				var cols: Array[Color] = [
					walls[rng.randi() % walls.size()],
					roofs[rng.randi() % roofs.size()],
					AWNINGS[rng.randi() % AWNINGS.size()],
				]
				_townhouse(st, far, s, rng, g, hb, Vector3(depth, floors, w - shrink), cols, cold)
				houses += 1
			b += w + (6.0 if street else gap)
	# The plaza with a fountain.
	var pc: Vector3 = s.at(-15.0, (PLAZA_B.x + PLAZA_B.y) * 0.5, s.quay_y)
	LowPoly.prism(st, pc, pc + Vector3.UP * 0.6, 3.0, 3.0, 10, C_TRIM)
	LowPoly.prism(st, pc + Vector3.UP * 0.6, pc + Vector3.UP * 0.65, 2.7, 2.7, 10, C_WATER)
	LowPoly.prism(st, pc, pc + Vector3.UP * 2.2, 0.35, 0.25, 8, C_TRIM)
	_church(st, far, s, hb)
	# Lamp posts and benches along the promenade.
	var bp: float = ROW_B.x - 2.0
	while bp < ROW_B.y:
		var lp: Vector3 = s.at(s.QUAY_A - 2.0, bp, s.quay_y)
		LowPoly.prism(st, lp, lp + Vector3.UP * 3.6, 0.07, 0.05, 6, C_METAL)
		LowPoly.box(st, Transform3D(hb, lp + Vector3.UP * 3.75), Vector3(0.35, 0.35, 0.35), C_LAMP)
		if absf(bp - HARBOURMASTER.y) > 8.0:
			var bench: Vector3 = s.at(s.QUAY_A - 3.0, bp + 3.0, s.quay_y + 0.25)
			LowPoly.box(st, Transform3D(hb, bench), Vector3(0.6, 0.5, 1.8), C_WOOD_DARK)
		bp += PROMENADE_STEP_M


## A townhouse facing the harbour (+a): dims = (depth, floors, width); cols = wall, roof, awning.
static func _townhouse(
	st: SurfaceTool,
	far: SurfaceTool,
	s: IslandShapes.MarinaShape,
	rng: RandomNumberGenerator,
	center: Vector3,
	hb: Basis,
	dims: Vector3,
	cols: Array[Color],
	cold: bool
) -> void:
	var depth: float = dims.x
	var width: float = dims.z
	var g: Vector2 = _ground_range(s, center, hb, depth * 0.5, width * 0.5)
	var xf := Transform3D(hb, Vector3(center.x, g.y, center.z))
	var h: float = dims.y * FLOOR_H
	var wall: Color = cols[0]
	var below: float = g.y - g.x
	_lbox(st, xf, Vector3(0, h * 0.5 - below * 0.5, 0), Vector3(depth, h + below, width), wall)
	_lbox(far, xf, Vector3(0, h * 0.5 - below * 0.5, 0), Vector3(depth, h + below, width), wall)
	var fx: float = depth * 0.5
	_lbox(st, xf, Vector3(fx + 0.02, 1.3, 0), Vector3(0.05, 2.2, width - 1.6), C_GLASS)
	_lbox(st, xf, Vector3(fx + 0.04, 1.3, 0), Vector3(0.05, 0.12, width - 1.6), C_TRIM)
	if not cold or rng.randf() < 0.3:
		var aw: Transform3D = (
			xf * Transform3D(Basis(Vector3.BACK, -0.35), Vector3(fx + 0.8, 2.75, 0))
		)
		LowPoly.box(st, aw, Vector3(1.7, 0.08, width - 1.0), cols[2])
	var nwin: int = maxi(1, int(width / 2.4))
	for f: int in range(1, int(dims.y)):
		var y: float = f * FLOOR_H + 1.5
		for i: int in nwin:
			var z: float = -width * 0.5 + (i + 0.5) * width / nwin
			_lbox(st, xf, Vector3(fx + 0.02, y, z), Vector3(0.05, 1.4, 0.9), C_GLASS)
			_lbox(st, xf, Vector3(fx + 0.05, y - 0.78, z), Vector3(0.12, 0.08, 1.1), C_TRIM)
		if rng.randf() < 0.35:
			_lbox(
				st,
				xf,
				Vector3(fx + 0.6, f * FLOOR_H + 0.05, 0),
				Vector3(1.2, 0.12, width * 0.6),
				C_TRIM
			)
			_lbox(
				st,
				xf,
				Vector3(fx + 1.15, f * FLOOR_H + 0.55, 0),
				Vector3(0.06, 0.9, width * 0.6),
				C_TRIM
			)
	var kind: int = rng.randi() % 3
	var pitch: float = deg_to_rad(30.0)
	var roof: Color = cols[1]
	if kind == 0:  # gable along the street
		var half: float = depth * 0.5 + 0.3
		var ridge: float = half * tan(pitch)
		for sgn: float in [-1.0, 1.0]:
			var rx: Transform3D = (
				xf
				* Transform3D(
					Basis(Vector3.BACK, -sgn * pitch),
					Vector3(sgn * half * 0.5, h + ridge * 0.5 + 0.08, 0)
				)
			)
			LowPoly.box(st, rx, Vector3(half / cos(pitch) + 0.05, 0.16, width + 0.4), roof)
			LowPoly.box(far, rx, Vector3(half / cos(pitch) + 0.05, 0.16, width + 0.4), roof)
			LowPoly.tri(
				st,
				xf * Vector3(-depth * 0.5, h, sgn * width * 0.5),
				xf * Vector3(depth * 0.5, h, sgn * width * 0.5),
				xf * Vector3(0, h + ridge - 0.2, sgn * width * 0.5),
				wall,
				hb * Vector3(0, 0, sgn)
			)
	elif kind == 1:  # gable facing the harbour
		var half: float = width * 0.5 + 0.3
		var ridge: float = half * tan(pitch)
		for sgn: float in [-1.0, 1.0]:
			var rx: Transform3D = (
				xf
				* Transform3D(
					Basis(Vector3.RIGHT, sgn * pitch),
					Vector3(0, h + ridge * 0.5 + 0.08, sgn * half * 0.5)
				)
			)
			LowPoly.box(st, rx, Vector3(depth + 0.4, 0.16, half / cos(pitch) + 0.05), roof)
			LowPoly.box(far, rx, Vector3(depth + 0.4, 0.16, half / cos(pitch) + 0.05), roof)
			LowPoly.tri(
				st,
				xf * Vector3(sgn * depth * 0.5, h, -width * 0.5),
				xf * Vector3(sgn * depth * 0.5, h, width * 0.5),
				xf * Vector3(sgn * depth * 0.5, h + ridge - 0.2, 0),
				wall,
				hb * Vector3(sgn, 0, 0)
			)
	else:  # flat roof with a parapet
		_lbox(st, xf, Vector3(0, h + 0.3, 0), Vector3(depth + 0.1, 0.6, width + 0.1), C_TRIM)
		_lbox(
			st,
			xf,
			Vector3(0, h + 0.05, 0),
			Vector3(depth - 0.6, 0.1, width - 0.6),
			Color(0.55, 0.53, 0.5)
		)


static func _church(
	st: SurfaceTool, far: SurfaceTool, s: IslandShapes.MarinaShape, hb: Basis
) -> void:
	var ch: Vector3 = s.at(CHURCH.x, CHURCH.y)
	ch.y = _ground_range(s, ch, hb, 8.0, 4.5).x
	for out: SurfaceTool in [st, far]:
		LowPoly.box(out, Transform3D(hb, ch + Vector3.UP * 3.5), Vector3(16.0, 9.0, 9.0), C_TRIM)
	for sgn: float in [-1.0, 1.0]:
		var rb: Basis = hb * Basis(Vector3.RIGHT, sgn * deg_to_rad(35))
		var rc: Vector3 = ch + Vector3.UP * 9.6 + s.side_dir * sgn * 2.4
		LowPoly.box(st, Transform3D(rb, rc), Vector3(16.6, 0.25, 5.9), C_ROOF)
	var tw: Vector3 = ch + s.out_dir * 9.0
	for out: SurfaceTool in [st, far]:
		LowPoly.box(out, Transform3D(hb, tw + Vector3.UP * 8.0), Vector3(4.0, 18.0, 4.0), C_TRIM)
		LowPoly.prism(
			out, tw + Vector3.UP * 17.0, tw + Vector3.UP * 23.0, 2.6, 0.05, 4, C_ROOF, true, true
		)
	LowPoly.box(
		st,
		Transform3D(hb, tw + Vector3.UP * 14.0 + s.out_dir * 2.01),
		Vector3(0.05, 1.6, 1.0),
		C_GLASS
	)
	LowPoly.prism(st, tw + Vector3.UP * 22.8, tw + Vector3.UP * 24.5, 0.06, 0.06, 4, C_METAL)


## Lowest and highest ground under a footprint (local), as Vector2(min, max).
static func _ground_range(
	s: IslandShapes.MarinaShape, c: Vector3, b: Basis, hx: float, hz: float
) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	for k: Vector2 in [
		Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2.ZERO
	]:
		var p: Vector3 = c + b.x * hx * k.x + b.z * hz * k.y
		var h: float = s.height_local(Vector2(p.x, p.z))
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return Vector2(lo, hi)


## Box at xf * local_c of `size` in xf's frame.
static func _lbox(
	st: SurfaceTool, xf: Transform3D, local_c: Vector3, size: Vector3, col: Color
) -> void:
	LowPoly.box(st, Transform3D(xf.basis, xf * local_c), size, col)


static func _palms(isl: Island, s: IslandShapes.MarinaShape, rng: RandomNumberGenerator) -> void:
	var xf: Array[Transform3D] = []
	var bp: float = ROW_B.x + 4.0
	while bp < ROW_B.y:
		var skip: bool = absf(bp - HARBOURMASTER.y) < 8.0
		for sb: float in STREETS_B:
			skip = skip or absf(bp - sb) < 6.0
		var yaw: float = rng.randf_range(-0.6, 0.6)
		if not skip:
			var p: Vector3 = s.at(PROMENADE_A, bp, s.quay_y)
			xf.append(Transform3D(Basis(Vector3.UP, atan2(-s.out_dir.z, s.out_dir.x) + yaw), p))
		bp += PROMENADE_STEP_M
	var mesh: ArrayMesh = Flora.palm_mesh(IslandShapes.seed_for(s.data) * 31 + 7, 0.12, false)
	AtollBuilder.multimesh(
		isl, mesh, xf, "PromenadePalms", Vector3.ZERO, Vector2(0.0, Island.LOD_BUILDINGS_M)
	)
	var planters: SurfaceTool = LowPoly.new_st()
	for t: Transform3D in xf:
		LowPoly.prism(planters, t.origin, t.origin + Vector3.UP * 0.5, 0.9, 0.9, 6, C_CONCRETE)
	var mi := MeshInstance3D.new()
	mi.mesh = planters.commit()
	mi.material_override = LowPoly.material()
	isl.adopt(mi, "Planters", 0.0, Island.LOD_PROPS_M)


# ---------------------------------------------------------------- floating


## Pontoons, fingers, the fuel pontoon, the slip boats and the freighter under one node that
## Island.update_floating lifts with the tide; gangways from the quays.
static func _floating(
	isl: Island, s: IslandShapes.MarinaShape, hb: Basis, rng: RandomNumberGenerator
) -> void:
	var root := Node3D.new()
	isl.adopt(root, "Floating")
	isl.set_floating_root(root)
	var st: SurfaceTool = LowPoly.new_st()
	var top: float = s.FLOAT_TOP_M
	var shapes: Array[ContactShape] = []
	var visitor := StringName(str(s.data.id) + "_visitor")  # #83: secure edges
	for w: Vector3 in s.WALKWAYS:
		var len_a: float = w.z - w.y
		var c: Vector3 = s.at((w.y + w.z) * 0.5, w.x, top - 0.2)
		LowPoly.box(st, Transform3D(hb, c), Vector3(len_a, 0.4, s.WALKWAY_W), C_FLOAT)
		LowPoly.box(
			st,
			Transform3D(hb, c + Vector3.DOWN * 0.35),
			Vector3(len_a, 0.3, s.WALKWAY_W - 0.3),
			C_FLOAT_EDGE
		)
		shapes.append(
			(
				_box(s, hb, (w.y + w.z) * 0.5, w.x, Vector2(len_a * 0.5, s.WALKWAY_W * 0.5), top)
				. as_edge(visitor)
			)
		)
		var q: Vector3 = s.at(s.QUAY_A + 0.2, w.x, s.quay_y)
		var f: Vector3 = s.at(w.y + 0.8, w.x, top)
		isl.add_gangway(q, f, GANGWAY_W)
		for k: int in range(int(w.y) + 2, int(w.z), 12):  # piles that hold the walkway
			var pc: Vector3 = s.at(k, w.x + s.WALKWAY_W * 0.5 + 0.3, 0.0)
			LowPoly.prism(
				st,
				pc + Vector3.DOWN * 5.0,
				pc + Vector3.UP * 3.2,
				0.2,
				0.2,
				6,
				C_WOOD_DARK,
				true,
				false,
				C_TRIM
			)
	for fg: Vector2 in s.fingers():
		var c: Vector3 = s.at(fg.x, fg.y, top - 0.2)
		LowPoly.box(st, Transform3D(hb, c), Vector3(s.FINGER_W, 0.4, s.FINGER_LEN), C_FLOAT)
		var half := Vector2(s.FINGER_W * 0.5, s.FINGER_LEN * 0.5)
		shapes.append(_box(s, hb, fg.x, fg.y, half, top).as_edge(visitor))
		var tip_b: float = fg.y + signf(fg.y - _walkway_b(s, fg.y)) * (s.FINGER_LEN * 0.5 - 0.3)
		var cleat: Vector3 = s.at(fg.x, tip_b, top + 0.05)
		LowPoly.box(st, Transform3D(hb, cleat), Vector3(0.18, 0.1, 0.4), C_METAL)
	# The fuel pontoon with its pump house and pumps.
	var fd: Rect2 = s.FUEL_DOCK
	var fc: Vector3 = s.at(fd.get_center().x, fd.get_center().y, top - 0.2)
	LowPoly.box(st, Transform3D(hb, fc), Vector3(fd.size.x, 0.4, fd.size.y), C_FLOAT)
	var fuel_id := StringName(str(s.data.id) + "_fuel")
	shapes.append(
		_box(s, hb, fd.get_center().x, fd.get_center().y, fd.size * 0.5, top).as_edge(fuel_id)
	)
	var ph: Vector3 = s.at(fd.end.x - 2.5, fd.get_center().y, top + 1.25)
	LowPoly.box(st, Transform3D(hb, ph), Vector3(3.0, 2.5, 2.4), C_TRIM)
	for sgn: float in [-1.0, 1.0]:
		var rb: Basis = hb * Basis(Vector3.RIGHT, sgn * deg_to_rad(25))
		var rc: Vector3 = ph + Vector3.UP * 1.6 + s.side_dir * sgn * 0.7
		LowPoly.box(st, Transform3D(rb, rc), Vector3(3.4, 0.12, 1.6), C_RED)
	for k: float in [fd.position.x + 4.0, fd.position.x + 10.0]:
		var pump: Vector3 = s.at(k, fd.get_center().y, top + 0.6)
		LowPoly.box(st, Transform3D(hb, pump), Vector3(0.5, 1.2, 0.7), C_RED)
	var gq: Vector2 = Vector2(fd.get_center().x, fd.end.y + 7.5)  # onto the breakwater crest
	var gq3: Vector3 = s.at(gq.x, gq.y)
	gq3.y = maxf(s.height_local(Vector2(gq3.x, gq3.z)), top + 0.3)
	isl.add_gangway(gq3, s.at(gq.x, fd.end.y - 0.6, top), GANGWAY_W)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = LowPoly.material()
	mi.name = "Pontoons"
	mi.visibility_range_end = Island.LOD_BUILDINGS_M
	root.add_child(mi)
	_slip_boats(root, s, rng, shapes)
	var ship := MeshInstance3D.new()
	ship.name = "Freighter"
	ship.mesh = BoatMeshes.freighter_mesh()
	ship.material_override = BoatMeshes.material()
	ship.transform = s.freighter_xf()
	ship.visibility_range_end = Island.LOD_IMPOSTOR_M
	root.add_child(ship)
	var fx: Transform3D = s.freighter_xf()
	var fs := ContactShape.box(
		Transform3D(fx.basis, fx.origin),
		Vector2(s.FREIGHTER_HALF.x, s.FREIGHTER_HALF.y),
		FREIGHTER_TOP_M,
		true
	)
	shapes.append(fs)
	for i: int in shapes.size():
		shapes[i].name = "FloatContact%d" % i
		root.add_child(shapes[i])


## The walkway b nearest to b.
static func _walkway_b(s: IslandShapes.MarinaShape, b: float) -> float:
	var best: float = s.WALKWAYS[0].x
	for w: Vector3 in s.WALKWAYS:
		if absf(w.x - b) < absf(best - b):
			best = w.x
	return best


## A floating contact box at (a, b) with half sizes along a and b.
static func _box(
	s: IslandShapes.MarinaShape, hb: Basis, a: float, b: float, half: Vector2, top: float
) -> ContactShape:
	return ContactShape.box(Transform3D(hb, s.at(a, b)), half, top, true)


static func _slip_boats(
	root: Node3D,
	s: IslandShapes.MarinaShape,
	rng: RandomNumberGenerator,
	shapes: Array[ContactShape]
) -> void:
	var meshes: Array[ArrayMesh] = [
		BoatMeshes.sloop_mesh(),
		BoatMeshes.sloop_mesh(BoatMeshes.WHITE, Color(0.15, 0.45, 0.30)),
		BoatMeshes.sloop_mesh(BoatMeshes.NAVY),
		BoatMeshes.sloop_mesh(Color(0.62, 0.16, 0.13), Color(0.85, 0.85, 0.80)),
		BoatMeshes.motorboat_mesh(),
		BoatMeshes.motorboat_mesh(BoatMeshes.WHITE, Color(0.20, 0.50, 0.75)),
	]
	var weights: Array[float] = [0.3, 0.12, 0.12, 0.08, 0.23, 0.15]
	var per: Array[Array] = [[], [], [], [], [], []]
	var free: PackedInt32Array = s.free_slips()
	var slips: Array[Transform3D] = s.slips()
	for i: int in slips.size():
		if free.has(i):
			continue
		var r: float = rng.randf()
		var k: int = 0
		while k < weights.size() - 1 and r > weights[k]:
			r -= weights[k]
			k += 1
		var sc: float = rng.randf_range(SLIP_BOAT_SCALE.x, SLIP_BOAT_SCALE.y)
		var xf: Transform3D = slips[i]
		per[k].append(Transform3D(xf.basis.scaled(Vector3.ONE * sc), xf.origin))
		shapes.append(ContactShape.box(xf, MOORED_HALF, MOORED_TOP_M, true))
	for k: int in meshes.size():
		if per[k].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[k]
		mm.instance_count = per[k].size()
		for i: int in per[k].size():
			mm.set_instance_transform(i, per[k][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "SlipBoats%d" % k
		mmi.multimesh = mm
		mmi.material_override = BoatMeshes.material()
		mmi.visibility_range_end = Island.LOD_IMPOSTOR_M
		root.add_child(mmi)


# ---------------------------------------------------------------- contact


## The quays and the breakwater: fixed contact boxes at mean sea level (they touch while their
## top is above the water).
static func _fixed_contacts(isl: Island, s: IslandShapes.MarinaShape, hb: Basis) -> void:
	var out: Array[ContactShape] = []
	var cq: Rect2 = s.CARGO_QUAY
	var cc: Vector2 = cq.get_center()
	var cargo_id := StringName(str(s.data.id) + "_cargo")  # #83: a secure edge
	out.append(
		ContactShape.box(Transform3D(hb, s.at(cc.x, cc.y)), cq.size * 0.5, s.quay_y).as_edge(
			cargo_id
		)
	)
	var wb := Vector2(cq.end.y, 108.0)
	var wall_c: Vector3 = s.at(s.QUAY_A - 1.0, (wb.x + wb.y) * 0.5)
	out.append(
		ContactShape.box(Transform3D(hb, wall_c), Vector2(1.0, (wb.y - wb.x) * 0.5), s.quay_y)
	)
	var r: float = s.mound_half_m()
	for seg: Vector4 in s.BREAKWATER:
		var s0 := Vector2(seg.x, seg.y)
		var s1 := Vector2(seg.z, seg.w)
		var d: Vector2 = (s1 - s0).normalized()
		var axis: Vector3 = s.dir_ab(d.x, d.y)
		var b := Basis(axis, Vector3.UP, axis.cross(Vector3.UP))
		var mid: Vector2 = (s0 + s1) * 0.5
		var half := Vector2(s0.distance_to(s1) * 0.5, r)
		out.append(ContactShape.box(Transform3D(b, s.at(mid.x, mid.y)), half, s.crest_y))
	for h: Vector2 in s.heads():
		out.append(ContactShape.circle(s.at(h.x, h.y), r, s.crest_y))
	for i: int in out.size():
		isl.adopt(out[i], "HarbourContact%d" % i)
