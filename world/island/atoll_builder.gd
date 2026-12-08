@tool
class_name AtollBuilder
extends RefCounted
## ATOLL islands (ticket 66, ported from poc/scripts/island/atoll.gd): the reef ring and its
## motus as a ring terrain (fine rings across the reef, coarse in the lagoon and the deep), palms
## and bushes on the motus, low-poly coral heads on the reef flats and patch reefs, the animated
## surf band along the ocean side of the reef and the keeper's hut by the lighthouse. The shape
## is IslandShapes.AtollShape; the marks (pass buoys, lighthouse, moorings) are MarkData drawn
## by MarksLayer.

const RING_STEP_M: float = 6.0  # ring spacing across the reef
const RING_SEGS: int = 384
const C_SAND := Color(0.97, 0.94, 0.85)
const C_LAGOON := Color(0.92, 0.88, 0.74)
const C_REEF_SAND := Color(0.80, 0.74, 0.58)
const C_WET_SAND := Color(0.90, 0.86, 0.72)
const TRIM_MEAN_M: float = 0.0  # in a region: drop triangles whose mean is this low ...
const TRIM_KEEP_M: float = 0.6  # ... unless a corner stands this high (the floor mesh draws the reef)
const REEF_TINTS: Array[Color] = [
	Color(0.55, 0.42, 0.32), Color(0.46, 0.44, 0.28), Color(0.66, 0.48, 0.46)
]
const C_RUBBLE := Color(0.56, 0.55, 0.50)
const C_DEEP := Color(0.30, 0.36, 0.42)
const C_GRASS := Color(0.40, 0.70, 0.24)
const C_JUNGLE := Color(0.17, 0.47, 0.20)
const C_WHITE := Color(0.96, 0.95, 0.91)
const C_RED := Color(0.82, 0.18, 0.16)
const C_DOOR := Color(0.25, 0.45, 0.65)
## Coral tints (PoC): brown boulder, olive branching, pink table corals.
const CORAL_TINTS: Array[Color] = [
	Color(0.55, 0.42, 0.32), Color(0.46, 0.44, 0.28), Color(0.72, 0.50, 0.50)
]
const PALMS_PER_KM: float = 30.0  # palm attempts per km of ring
const PALM_HI_SHARE: float = 0.5  # the rest use the far mesh up close too (budget)
const PALM_MIN_Y: float = 0.6
const PALM_SPACING_M: float = 3.4
const BUSHES_PER_KM: float = 80.0
const CORALS_PER_KM: float = 80.0  # on the reef flats
const CORALS_PER_PATCH: int = 14
const CORAL_Y := Vector2(-3.5, -0.5)  # reef flat heights that get coral heads
const SECTORS: int = 12  # palms are grouped in ring sectors for their LOD
const SURF_SEGS: int = 720
const SURF_IN_M: float = 2.0  # the band's centre this far inside the reef's ocean edge
const SURF_W := Vector2(6.0, 12.0)
const SURF_PASS_CLEAR_M: float = 10.0  # no surf this far either side of the deep pass
const SURF_LIVE: float = 0.92  # share of strip segments drawn (a ragged band)
const LIGHT_CLEAR_M: float = 9.0  # no palms this close to the lighthouse


## Terrain, vegetation, corals, the surf band and the keeper's hut of island isl.
static func build(isl: Island, s: IslandShapes.AtollShape, rng: RandomNumberGenerator) -> void:
	var terrain := MeshInstance3D.new()
	terrain.mesh = terrain_mesh(s, rng, isl.trim_below_m)
	terrain.material_override = LowPoly.material()
	isl.adopt(terrain, "Terrain", 0.0, Island.LOD_IMPOSTOR_M)
	var light: Vector2 = s.lighthouse_local()
	_add_palms(isl, s, rng, light)
	_add_bushes(isl, s, rng, light)
	_add_corals(isl, s, rng)
	var surf := SurfBand.new()
	surf.mesh = surf_mesh(s, rng)
	isl.adopt(surf, "Surf", 0.0, Island.LOD_IMPOSTOR_M)
	if s.data.id == &"" or _has_lighthouse(s):
		var st: SurfaceTool = LowPoly.new_st()
		_hut(st, s, light)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = LowPoly.material()
		isl.adopt(mi, "Buildings", 0.0, Island.LOD_BUILDINGS_M)


## Only the atoll with a lighthouse mark gets the keeper's hut (MarkPlacer decides which).
static func _has_lighthouse(s: IslandShapes.AtollShape) -> bool:
	return MarkPlacer.atoll_has_lighthouse(s.data)


## Radii (m, before the outline's noise) and segment counts of the terrain rings (PoC).
static func ring_list(s: IslandShapes.AtollShape) -> Array[Vector2]:
	var rings: Array[Vector2] = []
	var r0: float = s.radius - s.REEF_IN - 40.0
	var inner: Array[float] = [0.12, 0.3, 0.5, 0.7, 0.85]
	for k: int in inner.size():
		rings.append(Vector2(r0 * inner[k], 48 if k < 2 else 96))
	rings.append(Vector2(r0 - 18.0, 192))
	var x: float = r0
	while x < s.radius + s.REEF_OUT + 14.0:
		rings.append(Vector2(x, RING_SEGS))
		x += RING_STEP_M
	for dx: float in [8.0, 18.0, 32.0, 55.0, 80.0]:
		rings.append(Vector2(s.radius + s.REEF_OUT + 14.0 + dx, RING_SEGS))
	return rings


static func terrain_mesh(
	s: IslandShapes.AtollShape, rng: RandomNumberGenerator, trim: float
) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var spec: Array[Vector2] = ring_list(s)
	var rings: Array[PackedVector3Array] = []
	for ri: int in spec.size():
		var base_r: float = spec[ri].x
		var n: int = int(spec[ri].y)
		var prev_r: float = 0.0 if ri == 0 else spec[ri - 1].x
		var jit: float = 0.0 if ri == spec.size() - 1 else 1.0
		var ring := PackedVector3Array()
		for j: int in n:
			var th: float = TAU * (j + rng.randf_range(-0.3, 0.3) * jit) / n
			var sc: float = s.radius_at(th) / s.radius
			var rr: float = (base_r + rng.randf_range(-0.3, 0.3) * (base_r - prev_r) * jit) * sc
			var p := Vector2(cos(th) * rr, sin(th) * rr)
			ring.append(Vector3(p.x, s.height_local(p), p.y))
		rings.append(ring)
	var center := Vector3(0.0, s.height_local(Vector2.ZERO), 0.0)
	var r0: PackedVector3Array = rings[0]
	for j: int in r0.size():
		_ground_tri(st, s, rng, trim, center, r0[j], r0[(j + 1) % r0.size()])
	for ri: int in range(rings.size() - 1):
		var a: PackedVector3Array = rings[ri]
		var b: PackedVector3Array = rings[ri + 1]
		var na: int = a.size()
		var nb: int = b.size()
		if na == nb:
			for j: int in na:
				var k: int = (j + 1) % na
				if (j + ri) % 2 == 0:
					_ground_tri(st, s, rng, trim, a[j], b[j], b[k])
					_ground_tri(st, s, rng, trim, a[j], b[k], a[k])
				else:
					_ground_tri(st, s, rng, trim, a[j], b[j], a[k])
					_ground_tri(st, s, rng, trim, a[k], b[j], b[k])
		else:  # nb == 2 * na
			for j: int in na:
				var a0: Vector3 = a[j]
				var a1: Vector3 = a[(j + 1) % na]
				var b0: Vector3 = b[2 * j]
				var b1: Vector3 = b[2 * j + 1]
				var b2: Vector3 = b[(2 * j + 2) % nb]
				_ground_tri(st, s, rng, trim, a0, b0, b1)
				_ground_tri(st, s, rng, trim, a0, b1, a1)
				_ground_tri(st, s, rng, trim, a1, b1, b2)
	return st.commit()


static func _ground_tri(
	st: SurfaceTool,
	s: IslandShapes.AtollShape,
	rng: RandomNumberGenerator,
	trim: float,
	a: Vector3,
	b: Vector3,
	c: Vector3
) -> void:
	var m: Vector3 = (a + b + c) / 3.0
	var y: float = m.y
	var pick: float = rng.randf()  # drawn for every triangle so trimming keeps the sequence
	var tint: int = rng.randi() % REEF_TINTS.size()
	var top: float = maxf(a.y, maxf(b.y, c.y))
	if top < trim or (trim > -INF and y < TRIM_MEAN_M and top < TRIM_KEEP_M):
		return  # in a region the sea floor mesh draws the reef; keep only what stands dry
	var th: float = atan2(m.z, m.x)
	var d: float = Vector2(m.x, m.z).length() - s.radius_at(th)
	var col: Color
	if y > 1.1 and pick < smoothstep(1.1, 1.6, y):
		col = LowPoly.vary(C_GRASS.lerp(C_JUNGLE, rng.randf() * 0.5), rng, 0.04)
	elif y > 0.05:
		col = LowPoly.vary(C_SAND, rng, 0.02)
	elif y > -0.3:
		col = LowPoly.vary(C_WET_SAND, rng, 0.02)  # sand bars at the water's edge
	elif y > -1.6:
		col = LowPoly.vary(REEF_TINTS[tint] if pick < 0.4 else C_REEF_SAND, rng, 0.03)
	elif d < -s.REEF_IN or absf(s.pass_arc(th)) < s.PASS_HALF + 6.0:
		col = LowPoly.vary(C_LAGOON, rng, 0.03)
	elif y > -12.0:
		col = LowPoly.vary(C_RUBBLE, rng, 0.05)
	else:
		col = LowPoly.vary(C_DEEP, rng, 0.03)
	LowPoly.tri(st, a, b, c, col, Vector3.UP)


## A random point on the ring, d_min..d_max metres outside the ring line, at its ground height.
static func ring_point(
	s: IslandShapes.AtollShape, rng: RandomNumberGenerator, d_min: float, d_max: float
) -> Vector3:
	var th: float = rng.randf() * TAU
	var r: float = s.radius_at(th) + rng.randf_range(d_min, d_max)
	var p := Vector2(cos(th) * r, sin(th) * r)
	return Vector3(p.x, s.height_local(p), p.y)


static func _sector(p: Vector3) -> int:
	return clampi(int(fposmod(atan2(p.z, p.x), TAU) / TAU * SECTORS), 0, SECTORS - 1)


static func _add_palms(
	isl: Island, s: IslandShapes.AtollShape, rng: RandomNumberGenerator, light: Vector2
) -> void:
	var ring_km: float = TAU * s.radius / 1000.0
	var tries: int = int(PALMS_PER_KM * ring_km * 40.0)
	var want: int = int(PALMS_PER_KM * ring_km)
	var placed: Array[Vector3] = []
	var per: Array[Array] = []  # [sector * leans + lean] -> transforms
	var lo_only: Array[Array] = []  # palms drawn with the far mesh at every distance
	for k: int in SECTORS * Island.PALM_LEANS.size():
		per.append([])
		lo_only.append([])
	while placed.size() < want and tries > 0:
		tries -= 1
		var p: Vector3 = ring_point(s, rng, -22.0, 4.0)
		var lean: float = rng.randf_range(0.1, 0.4)
		var yaw_j: float = rng.randf_range(-0.6, 0.6)
		var sc: float = rng.randf_range(0.85, 1.15)
		if p.y < PALM_MIN_Y or Vector2(p.x, p.z).distance_to(light) < LIGHT_CLEAR_M:
			continue
		var ok: bool = true
		for q: Vector3 in placed:
			if Vector2(p.x - q.x, p.z - q.z).length() < PALM_SPACING_M:
				ok = false
				break
		if not ok:
			continue
		placed.append(p)
		var out := Vector3(p.x, 0.0, p.z).normalized()
		var d: float = Vector2(p.x, p.z).length() - s.radius_at(atan2(p.z, p.x))
		var ld: Vector3 = (out if d > -9.0 else -out).rotated(Vector3.UP, yaw_j)  # toward the nearer shore
		var best: int = 0
		for i: int in Island.PALM_LEANS.size():
			if absf(Island.PALM_LEANS[i] - lean) < absf(Island.PALM_LEANS[best] - lean):
				best = i
		var b := Basis(Vector3.UP, atan2(-ld.z, ld.x)).scaled(Vector3.ONE * sc)
		var slot: int = _sector(p) * Island.PALM_LEANS.size() + best
		if rng.randf() < PALM_HI_SHARE:
			per[slot].append(Transform3D(b, p))
		else:
			lo_only[slot].append(Transform3D(b, p))
	var base: int = IslandShapes.seed_for(s.data) * 31
	var hi: Array[ArrayMesh] = []
	var lo: Array[ArrayMesh] = []
	for i: int in Island.PALM_LEANS.size():
		hi.append(Flora.palm_mesh(base + i, Island.PALM_LEANS[i], false))
		lo.append(Flora.palm_mesh(base + i, Island.PALM_LEANS[i], true))
	for sec: int in SECTORS:
		var a: float = TAU * (sec + 0.5) / SECTORS
		var centre := Vector3(cos(a), 0.0, sin(a)) * s.radius
		for i: int in Island.PALM_LEANS.size():
			var xf: Array[Transform3D] = []
			for t: Transform3D in per[sec * Island.PALM_LEANS.size() + i]:
				xf.append(Transform3D(t.basis, t.origin - centre))
			var lx: Array[Transform3D] = []
			for t: Transform3D in lo_only[sec * Island.PALM_LEANS.size() + i]:
				lx.append(Transform3D(t.basis, t.origin - centre))
			var near := Vector2(0.0, Island.LOD_PROPS_M)
			var far := Vector2(Island.LOD_PROPS_M, Island.LOD_IMPOSTOR_M)
			var all_lod := Vector2(0.0, Island.LOD_IMPOSTOR_M)
			multimesh(isl, hi[i], xf, "Palms%d_%d" % [sec, i], centre, near)
			multimesh(isl, lo[i], xf, "PalmsFar%d_%d" % [sec, i], centre, far)
			multimesh(isl, lo[i], lx, "PalmsLow%d_%d" % [sec, i], centre, all_lod)


static func _add_bushes(
	isl: Island, s: IslandShapes.AtollShape, rng: RandomNumberGenerator, light: Vector2
) -> void:
	var n: int = int(BUSHES_PER_KM * TAU * s.radius / 1000.0)
	var xf: Array[Array] = [[], [], []]
	for i: int in n * 6:
		if (xf[0].size() + xf[1].size() + xf[2].size()) >= n:
			break
		var p: Vector3 = ring_point(s, rng, -20.0, 2.0)
		var sc := Vector3(
			rng.randf_range(0.8, 1.8), rng.randf_range(0.5, 1.0), rng.randf_range(0.8, 1.8)
		)
		var yaw: float = rng.randf() * TAU
		var v: int = rng.randi() % 3
		if p.y < 1.0 or Vector2(p.x, p.z).distance_to(light) < LIGHT_CLEAR_M - 1.0:
			continue
		xf[v].append(Transform3D(Basis(Vector3.UP, yaw).scaled(sc), p + Vector3.DOWN * 0.15))
	var base: int = IslandShapes.seed_for(s.data) * 31 + 80
	for v: int in 3:
		var list: Array[Transform3D] = []
		list.assign(xf[v])
		var lod := Vector2(0.0, Island.LOD_IMPOSTOR_M)
		multimesh(isl, Flora.bush_mesh(base + v), list, "Bushes%d" % v, Vector3.ZERO, lod)


static func _add_corals(
	isl: Island, s: IslandShapes.AtollShape, rng: RandomNumberGenerator
) -> void:
	var xf: Array[Array] = [[], [], []]
	var want: int = int(CORALS_PER_KM * TAU * s.radius / 1000.0)
	var got: int = 0
	for i: int in want * 4:
		if got >= want:
			break
		var p: Vector3 = ring_point(s, rng, -s.REEF_IN, s.REEF_OUT + 4.0)
		var size: float = rng.randf_range(0.7, 2.0)
		var kind: int = rng.randi() % 3
		var yaw: float = rng.randf() * TAU
		if p.y > CORAL_Y.y or p.y < CORAL_Y.x:
			continue
		if absf(s.pass_arc(atan2(p.z, p.x))) < s.PASS_EDGE_HALF + 4.0:
			continue  # keep the pass clear
		p.y = minf(p.y, -0.35 - size * 0.6)
		xf[kind].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), p))
		got += 1
	for pr: Vector3 in s.patches:
		for i: int in CORALS_PER_PATCH:
			var a: float = rng.randf() * TAU
			var r: float = sqrt(rng.randf()) * pr.y * 1.2
			var size: float = rng.randf_range(0.6, 1.8)
			var kind: int = rng.randi() % 3
			var p := Vector2(pr.x + cos(a) * r, pr.z + sin(a) * r)
			var y: float = minf(s.height_local(p), -0.3 - size * 0.6)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size)
			xf[kind].append(Transform3D(b, Vector3(p.x, y, p.y)))
	for k: int in 3:
		var list: Array[Transform3D] = []
		list.assign(xf[k])
		var lod := Vector2(0.0, Island.LOD_PROPS_M * 2.0)
		multimesh(isl, coral_mesh(k), list, "Corals%d" % k, Vector3.ZERO, lod)


## A coral head of unit size: 0 boulder (brown), 1 branching (olive), 2 table (pink).
static func coral_mesh(kind: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6600 + kind
	var st: SurfaceTool = LowPoly.new_st()
	var col: Color = CORAL_TINTS[kind]
	match kind:
		0:
			LowPoly.blob(st, Vector3.ZERO, Vector3(1.0, 0.55, 1.0), col, rng, 0.25, 0.05)
		1:
			for i: int in 5:
				var d := Vector3(
					rng.randf_range(-1, 1), rng.randf_range(0.6, 1.2), rng.randf_range(-1, 1)
				)
				var tip: Vector3 = d.normalized() * rng.randf_range(0.8, 1.4)
				LowPoly.prism(st, Vector3.ZERO, tip, 0.16, 0.07, 4, LowPoly.vary(col, rng, 0.05))
		_:
			LowPoly.prism(
				st, Vector3.ZERO, Vector3.UP * 0.5, 0.15, 0.15, 5, col.darkened(0.2), false
			)
			LowPoly.prism(st, Vector3.UP * 0.45, Vector3.UP * 0.6, 1.1, 1.2, 7, col, true, true)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, LowPoly.material())
	return mesh


## The surf strip: SURF_SEGS quads around the ring just inside the reef's ocean edge, none in
## the pass. Vertex colour: a = opacity, r = pulse phase, g = pulse period (see the shader).
static func surf_mesh(s: IslandShapes.AtollShape, rng: RandomNumberGenerator) -> ArrayMesh:
	var inner := PackedVector3Array()
	var outer := PackedVector3Array()
	var cols: Array[Color] = []
	var live: Array[bool] = []
	var group_phase: float = 0.0
	var group_period: float = 0.5
	for j: int in SURF_SEGS:
		var th: float = TAU * j / SURF_SEGS
		var rr: float = s.radius_at(th) + s.REEF_OUT - SURF_IN_M + rng.randf_range(-1.5, 1.5)
		var w: float = rng.randf_range(SURF_W.x, SURF_W.y)
		var dir := Vector3(cos(th), 0.0, sin(th))
		inner.append(dir * (rr - w * 0.4) + Vector3.UP * 0.06)
		outer.append(dir * (rr + w * 0.6) + Vector3.UP * 0.1)
		if j % 24 == 0:  # sets of waves break together along ~50 m of reef
			group_phase = rng.randf()
			group_period = rng.randf()
		cols.append(Color(group_phase, group_period, 0.0, rng.randf_range(0.55, 0.85)))
		var clear: float = s.pass_half_at(s.REEF_OUT) + SURF_PASS_CLEAR_M
		live.append(absf(s.pass_arc(th)) > clear and rng.randf() < SURF_LIVE)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j: int in SURF_SEGS:
		var k: int = (j + 1) % SURF_SEGS
		if not (live[j] and live[k]):
			continue
		var u0: float = float(j) / SURF_SEGS * TAU * s.radius / 40.0
		var u1: float = u0 + TAU * s.radius / SURF_SEGS / 40.0
		var quad: Array = [
			[inner[j], Vector2(u0, 0.0), cols[j]],
			[outer[j], Vector2(u0, 1.0), cols[j]],
			[outer[k], Vector2(u1, 1.0), cols[k]],
			[inner[k], Vector2(u1, 0.0), cols[k]],
		]
		for idx: int in [0, 1, 2, 0, 2, 3]:
			var v: Array = quad[idx]
			st.set_color(v[2])
			st.set_uv(v[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	return st.commit()


## The nearest point (world, y = 0) of this atoll's surf band to world point p, or Vector3.INF
## when the nearest stretch is the pass.
static func nearest_surf(s: IslandShapes.AtollShape, p: Vector2) -> Vector3:
	var l: Vector2 = s.to_local(p)
	var th: float = atan2(l.y, l.x)
	var clear: float = s.pass_half_at(s.REEF_OUT) + SURF_PASS_CLEAR_M
	var arc: float = s.pass_arc(th)
	if absf(arc) < clear:  # the nearest band is at the pass edge
		th = s.pass_phi + signf(arc if arc != 0.0 else 1.0) * clear / s.radius_at(th)
	var q: Vector2 = s.ring_point(th, s.REEF_OUT - SURF_IN_M)
	var w: Vector3 = s.world * Vector3(q.x, 0.0, q.y)
	return Vector3(w.x, 0.0, w.z)


## The lighthouse keeper's hut (PoC), on the motu just inside the lighthouse.
static func _hut(st: SurfaceTool, s: IslandShapes.AtollShape, light: Vector2) -> void:
	var out := Vector3(light.x, 0.0, light.y).normalized()
	var hb := Basis(-out, Vector3.UP, (-out).cross(Vector3.UP))
	var hp: Vector2 = light - Vector2(out.x, out.z) * 6.0
	var hut := Vector3(hp.x, s.height_local(hp), hp.y)
	LowPoly.box(st, Transform3D(hb, hut + Vector3.UP * 1.2), Vector3(3.5, 2.8, 4.5), C_WHITE)
	LowPoly.box(
		st,
		Transform3D(hb, hut + Vector3(0, 0.95, 0) + hb.x * 1.76),
		Vector3(0.05, 1.9, 0.9),
		C_DOOR
	)
	for sgn: float in [-1.0, 1.0]:
		var rb: Basis = hb * Basis(Vector3.BACK, -sgn * deg_to_rad(28))
		LowPoly.box(
			st,
			Transform3D(rb, hut + Vector3.UP * 3.15 + hb.x * sgn * 1.0),
			Vector3(2.4, 0.12, 5.1),
			C_RED
		)


## A MultiMeshInstance3D at centre (instances relative to it) with a visibility range.
static func multimesh(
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
