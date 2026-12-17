@tool
class_name Island
extends Node3D
## A low poly island built from an IslandData (#50): terrain, palms and trees,
## buildings, a timber T-dock and moored boats; ported from the proof of concept. The cold-water
## types (#74) are built by RockyFirBuilder (ROCKY_FIR) and FjordBuilder (FJORD), atolls
## by AtollBuilder and the harbour town by MarinaBuilder (#91; its pontoons float with the
## tide).
## The shape itself lives in IslandShapes (#79); `height_at` asks it.
## Local space: the island centre is the origin, y = 0 is mean sea level, and the node turns by
## data.rotation_deg (compass, clockwise). No collision: the seabed (#79, #51) and the
## contact layer (#90) do that.

# Terrain rings (fractions of the shore radius). Inner rings use fewer segments.
const RINGS_CORE: Array[float] = [0.12, 0.24]
const RINGS_INNER: Array[float] = [0.34, 0.43, 0.51]
const RINGS_OUTER: Array[float] = [
	0.59,
	0.65,
	0.71,
	0.76,
	0.81,
	0.855,
	0.895,
	0.93,
	0.96,
	0.985,
	1.01,
	1.04,
	1.08,
	1.13,
	1.19,
	1.27,
	1.37,
	1.5,
	1.66,
	1.86,
	2.1,
	2.4
]
const SEG_CORE: int = 24
const SEG_INNER: int = 48
const SEG_OUTER: int = 96

const LOD_PROPS_M: float = 300.0  # props hide, palms switch to the low version
const LOD_BUILDINGS_M: float = 1000.0  # buildings and dock merge into one simple mesh
const LOD_IMPOSTOR_M: float = 3000.0  # everything else hides behind the impostor
const IMPOSTOR_PX: int = 256

const PALM_LEANS: Array[float] = [0.08, 0.16, 0.24, 0.32, 0.40, 0.48]
const TREE_VARIANTS: int = 4
const BUSH_VARIANTS: int = 3
const ROCK_VARIANTS: int = 3

const MOOR_MIN_M: float = 40.0
const MOOR_MAX_M: float = 80.0
const MOORED_HALF := Vector2(1.5, 4.5)  # contact box of a moored boat: 3 m beam, 9 m long
const MOORED_TOP_M: float = 1.0

const C_SAND := Color("#e6d8a8")
const C_SAND_WET := Color(0.80, 0.74, 0.56)
const C_SEABED := Color(0.86, 0.80, 0.62)
const C_GRASS := Color("#7fb27a")
const C_JUNGLE := Color(0.24, 0.50, 0.28)
const C_ROCK := Color("#8c857a")
const C_VOLCANIC := Color(0.42, 0.38, 0.35)

@export var data: IslandData:
	set(v):
		data = v
		_queue_build()
@export_tool_button("Rebuild") var rebuild_action: Callable = build
## Drop terrain triangles entirely below this height (m): in a region the sea floor mesh
## (SeabedMesh, #79) draws the bottom, so the island keeps only its shore.
@export var trim_below_m: float = -INF

var _s: IslandShapes.Shape  # the shape functions (IslandShapes); null until prepared
var _type: IslandData.Type = IslandData.Type.HARBOR
var _radius: float = 70.0
var _peak: float = 14.0
var _world: Transform3D = Transform3D.IDENTITY  # world from local
var _dock: DockBuilder  # null: no dock
var _house_center := Vector3(1e5, 0, 1e5)
var _docks: Array[DockData] = []
var _keepouts: Array[Vector3] = []  # x, radius, z
var _props: Dictionary = {}  # StringName -> Array[Transform3D]
var _moored: Array[Node3D] = []
var _mooring_points: Array[Vector2] = []  # world x, z of the buoys the village boats lie to
var _ride_turn: int = 0  # #118: far moored boats take turns
var _prepared: bool = false
var _cold: bool = false  # #74: the loaded region is cold water (granite, not sand)
var _build_queued: bool = false
var _floating_root: Node3D  # #91: the marina's pontoons, lifted by update_floating
var _gangways: Array[Array] = []  # [MeshInstance3D, quay end (fixed), float end (at tide 0)]
var _floating_tide: float = INF


func _ready() -> void:
	if data != null:
		build()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_ride_turn += 1
	for i: int in _moored.size():
		var n: Node3D = _moored[i]
		var w := Vector2(n.global_position.x, n.global_position.z)
		if not Waves.is_far(w):
			n.position.y = Waves.height(w)
		elif (_ride_turn + i) % Swell.cfg().ride_every == 0:  # #118
			n.position.y = Waves.swell_height(w)
	if _floating_root != null:
		update_floating()


## Issue #91: lifts the floating pontoons, fingers, slip boats and the freighter to the tide
## (Waves.tide_m) and swings the gangways from the quays to them. Fixed quays stay put. Skipped
## while the tide moved less than 1 cm (their contact shapes re-register when they move).
func update_floating() -> void:
	if _floating_root == null or absf(Waves.tide_m - _floating_tide) < 0.01:
		return
	_floating_tide = Waves.tide_m
	_floating_root.position.y = _floating_tide
	for g: Array in _gangways:
		var mi: MeshInstance3D = g[0]
		var top: Vector3 = g[1]
		var bottom: Vector3 = (g[2] as Vector3) + Vector3.UP * _floating_tide
		var span: Vector3 = bottom - top
		var z: Vector3 = span.normalized()
		var x: Vector3 = Vector3.UP.cross(z).normalized()
		var b := Basis(x * float(g[3]), z.cross(x) * 0.12, z * span.length())
		mi.transform = Transform3D(b, (top + bottom) * 0.5)


## Issue #91: the node update_floating lifts (MarinaBuilder).
func set_floating_root(n: Node3D) -> void:
	_floating_root = n
	_floating_tide = INF


## Issue #91: a gangway of `width` from the fixed quay point `top` (local) down to the floating
## point `bottom` (local, at tide 0); update_floating keeps it between them.
func add_gangway(top: Vector3, bottom: Vector3, width: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_box()
	mi.material_override = LowPoly.material()
	_adopt(mi, "Gangway%d" % _gangways.size(), 0.0, LOD_BUILDINGS_M)
	_gangways.append([mi, top, bottom, width])


## The floating node's height above MSL (the tide it last followed); 0 when none.
func floating_y() -> float:
	return _floating_root.position.y if _floating_root != null else 0.0


func _unit_box() -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	LowPoly.box(st, Transform3D.IDENTITY, Vector3.ONE, Color(0.55, 0.57, 0.58))
	return st.commit()


# ---------------------------------------------------------------- public API


## Builds (or rebuilds) everything from `data`.
func build() -> void:
	for c: Node in get_children():
		if c.has_meta(&"generated"):
			remove_child(c)
			c.free()
	_moored.clear()
	_mooring_points.clear()
	_props = {}
	_keepouts.clear()
	_docks.clear()
	_floating_root = null
	_gangways.clear()
	if data == null:
		return
	_prepare()
	transform = _world
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed()
	if _type == IslandData.Type.ROCKY_FIR or _type == IslandData.Type.FJORD:
		_build_cold(rng)
		set_process(not _moored.is_empty())
		return
	if _type == IslandData.Type.ATOLL:
		AtollBuilder.build(self, _s as IslandShapes.AtollShape, rng)  # #91
		_build_impostor()
		set_process(false)
		return
	var terrain := MeshInstance3D.new()
	terrain.mesh = _build_terrain(rng)
	terrain.material_override = LowPoly.material()
	_adopt(terrain, "Terrain", 0.0, LOD_IMPOSTOR_M)
	var simple: SurfaceTool = LowPoly.new_st()
	if _dock != null:
		_build_dock(rng, simple)
	var b := IslandBuildings.new(height_local, rng, _props)
	if _dock != null:
		_build_buildings(b, rng)
	_keepouts.append_array(b.keepouts)
	if _type == IslandData.Type.MARINA:
		var ms: IslandShapes.MarinaShape = _s as IslandShapes.MarinaShape
		_docks.append_array(MarinaBuilder.build(self, ms, rng, _cold))  # #91
		if _cold:
			if data.palm_count > 0:
				_build_cold_firs(rng)  # #74: firs on the town island's hills
		else:
			_build_vegetation(rng)
		update_floating()
	else:
		_build_vegetation(rng)
	b.build_simple(simple)
	if _dock != null or not b.blocks.is_empty():
		var far := MeshInstance3D.new()
		far.mesh = simple.commit()
		far.material_override = LowPoly.material()
		_adopt(far, "BuildingsFar", LOD_BUILDINGS_M, LOD_IMPOSTOR_M)
	_build_props()
	if _type == IslandData.Type.HARBOR and data.village:
		_build_moorings(rng)
	_build_impostor()
	set_process(not _moored.is_empty() or _floating_root != null)


## Terrain height above mean sea level at world (x, z); negative under water, down to the
## island's own shelf (−20 m at 1.8 × radius).
func height_at(p: Vector2) -> float:
	if not _prepared:
		_prepare()
	var l: Vector3 = _world.affine_inverse() * Vector3(p.x, 0.0, p.y)
	return height_local(Vector2(l.x, l.z))


## Shore radius (m) at compass bearing `theta` (radians, 0 = north, clockwise) from the centre.
func shore_radius_at(theta: float) -> float:
	if not _prepared:
		_prepare()
	var lb: float = theta - deg_to_rad(data.rotation_deg)
	return _radius_at(atan2(-cos(lb), sin(lb)))


func docks() -> Array[DockData]:
	return _docks


## World x, z of the moorings this island built (its village's boats).
func mooring_points() -> Array[Vector2]:
	return _mooring_points


## Issue #91 (atolls): the nearest point of the reef surf band to world point p (y = 0), or
## Vector3.INF for other islands.
func surf_point(p: Vector2) -> Vector3:
	if not _prepared:
		_prepare()
	var a: IslandShapes.AtollShape = _s as IslandShapes.AtollShape
	return AtollBuilder.nearest_surf(a, p) if a != null else Vector3.INF


## Berths and named camera views for the preview, in this node's local space.
## views: name -> [camera position, look target, fov].
func get_preview_info() -> Dictionary:
	var r: float = _radius
	var u: Vector3 = _dock.dir if _dock != null else Vector3.RIGHT
	var v: Vector3 = u.cross(Vector3.UP)
	var rot := Basis(Vector3.UP, deg_to_rad(110))
	var top: float = maxf(_peak, 4.0)
	var views: Dictionary = {
		"topdown": [Vector3(0, r * 2.6, r), Vector3(0, 0, 4), 50.0],
		"beach":
		[
			rot * (u * r * 2.0) + Vector3.UP * (10.0 + top * 0.2),
			rot * (u * r * 0.85) + Vector3.UP * (4.0 + top * 0.2),
			50.0
		],
		"far": [u * 1500.0 + v * 300.0 + Vector3.UP * 60.0, Vector3.UP * top * 0.4, 30.0],
		"impostor": [u * 4000.0 + Vector3.UP * 60.0, Vector3.UP * top * 0.4, 12.0],
	}
	var berths: Array[Transform3D] = []
	var ms: IslandShapes.MarinaShape = _s as IslandShapes.MarinaShape
	if ms != null:  # #91 (PoC marina views)
		views["aerial"] = [ms.at(290, -200, 140), ms.at(50, 0, 0), 55.0]
		views["entrance"] = [ms.at(260, 60, 12), ms.at(60, 0, 2), 58.0]
		views["slips"] = [ms.at(120, 25, 5), ms.at(20, 5, 3), 62.0]
		views["town"] = [ms.at(45, -15, 9 + ms.quay_y), ms.at(-25, 25, 6 + ms.quay_y), 60.0]
		for dd: DockData in _docks:
			for b: Transform3D in dd.berths:
				berths.append(_world.affine_inverse() * b)
	if _dock != null:
		var hc: Vector3 = _dock.head_center
		var ds: Vector3 = _dock.start
		var hh: Vector3 = _house_center
		views["aerial"] = [
			hc + u * 60 - v * 50 + Vector3.UP * 38, Vector3(0, 3, 0).lerp(hc, 0.45), 55.0
		]
		views["approach"] = [hc + u * 22 + v * 18 + Vector3.UP * 3.5, hh + Vector3.UP * 3, 62.0]
		views["house"] = [ds + u * 7 - v * 3 + Vector3.UP * 2.6, hh + Vector3.UP * 2.2, 62.0]
		views["village"] = [
			ds + u * 30 + v * 2 + Vector3.UP * 14, ds - u * 6 + Vector3.UP * 2, 60.0
		]
		berths = _dock.berths()
	return {"berths": berths, "views": views}


## Triangles drawn at close range (everything whose LOD starts at 0 m).
func triangle_count() -> int:
	var n: int = 0
	for c: Node in get_children():
		n += _tris(c)
	return n


func terrain_triangle_count() -> int:
	var t: MeshInstance3D = get_node_or_null(^"Terrain") as MeshInstance3D
	return LowPoly.triangle_count(t.mesh) if t != null else 0


## Local ground height at local (x, z).
func height_local(p: Vector2) -> float:
	if not _prepared:
		_prepare()
	return _s.height_local(p)


# ---------------------------------------------------------------- shape


## Fixed per island (IslandShapes.seed_for): islands are region data, the same in every game.
func _seed() -> int:
	return IslandShapes.seed_for(data)


func _prepare() -> void:
	_prepared = true
	_cold = Seabed.region != null and Seabed.region.cold_water
	_s = IslandShapes.make(data)
	_type = data.type
	_world = _s.world
	_dock = null
	_house_center = Vector3(1e5, 0, 1e5)
	var hs: IslandShapes.HarborShape = _s as IslandShapes.HarborShape
	var rs: IslandShapes.RockyFirShape = _s as IslandShapes.RockyFirShape
	var fs: IslandShapes.FjordShape = _s as IslandShapes.FjordShape
	if hs != null:
		_radius = hs.radius
		_peak = hs.peak
		_dock = hs.dock
		_house_center = hs.house_center
	elif rs != null:
		_radius = rs.radius
		_peak = rs.peak
		_dock = rs.dock
		_house_center = rs.house_center
	elif fs != null:
		_radius = fs.half_len
		_peak = fs.peak
		_dock = fs.dock
		_house_center = fs.house_center
	else:
		_radius = (_s as IslandShapes.AtollShape).radius
		_peak = 2.0


func _radius_at(phi: float) -> float:
	return _s.radius_at(phi)


func _height(s: float, p: Vector2) -> float:
	return _s.height_s(s, p)


# ---------------------------------------------------------------- nodes and LOD


func _queue_build() -> void:
	_prepared = false
	if not is_inside_tree() or _build_queued:
		return
	_build_queued = true
	_deferred_build.call_deferred()


func _deferred_build() -> void:
	_build_queued = false
	build()


## Adds a generated child (the builders' meshes) with its visibility range.
func adopt(n: Node, node_name: String, lod_begin: float = 0.0, lod_end: float = 0.0) -> void:
	_adopt(n, node_name, lod_begin, lod_end)


func _adopt(n: Node, node_name: String, lod_begin: float = 0.0, lod_end: float = 0.0) -> void:
	n.name = node_name
	n.set_meta(&"generated", true)
	var gi: GeometryInstance3D = n as GeometryInstance3D
	if gi != null:
		gi.visibility_range_begin = lod_begin
		gi.visibility_range_end = lod_end
	add_child(n)


func _tris(n: Node) -> int:
	if n is SubViewport:
		return 0
	var t: int = 0
	var gi: GeometryInstance3D = n as GeometryInstance3D
	if gi != null and gi.visible and gi.visibility_range_begin <= 0.0:
		if gi is MeshInstance3D:
			t += LowPoly.triangle_count((gi as MeshInstance3D).mesh)
		elif gi is MultiMeshInstance3D:
			var mm: MultiMesh = (gi as MultiMeshInstance3D).multimesh
			if mm != null:
				t += LowPoly.triangle_count(mm.mesh) * mm.instance_count
	for c: Node in n.get_children():
		t += _tris(c)
	return t


func _multimesh(mesh: Mesh, xforms: Array[Transform3D], node_name: String, lod: Vector2) -> void:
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
	_adopt(mmi, node_name, lod.x, lod.y)


# ---------------------------------------------------------------- terrain


func _build_terrain(rng: RandomNumberGenerator) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var rings: Array[PackedVector3Array] = []
	var all_s: Array[float] = []
	all_s.append_array(RINGS_CORE)
	all_s.append_array(RINGS_INNER)
	all_s.append_array(RINGS_OUTER)
	var last: int = all_s.size() - 1
	for ri: int in all_s.size():
		var s: float = all_s[ri]
		var n: int = SEG_OUTER * _s.seg_mult
		if ri < RINGS_CORE.size():
			n = SEG_CORE * _s.seg_mult
		elif ri < RINGS_CORE.size() + RINGS_INNER.size():
			n = SEG_INNER * _s.seg_mult
		var prev_s: float = 0.0 if ri == 0 else all_s[ri - 1]
		var ring := PackedVector3Array()
		var jit: float = 0.0 if ri == last else 1.0
		for j: int in n:
			var th: float = TAU * (j + rng.randf_range(-0.3, 0.3) * jit) / n
			var ss: float = s + rng.randf_range(-0.3, 0.3) * (s - prev_s) * jit
			var r: float = _radius_at(th) * ss
			var x: float = cos(th) * r
			var z: float = sin(th) * r
			ring.append(Vector3(x, _height(ss, Vector2(x, z)), z))
		rings.append(ring)
	var center := Vector3(0.0, _height(0.0, Vector2.ZERO), 0.0)
	var r0: PackedVector3Array = rings[0]
	for j: int in r0.size():
		_ground_tri(st, rng, center, r0[j], r0[(j + 1) % r0.size()])
	for ri: int in range(rings.size() - 1):
		_stitch(st, rng, rings[ri], rings[ri + 1], ri)
	return st.commit()


func _stitch(
	st: SurfaceTool,
	rng: RandomNumberGenerator,
	a: PackedVector3Array,
	b: PackedVector3Array,
	ri: int
) -> void:
	var na: int = a.size()
	var nb: int = b.size()
	if na == nb:
		for j: int in na:
			var k: int = (j + 1) % na
			if (j + ri) % 2 == 0:
				_ground_tri(st, rng, a[j], b[j], b[k])
				_ground_tri(st, rng, a[j], b[k], a[k])
			else:
				_ground_tri(st, rng, a[j], b[j], a[k])
				_ground_tri(st, rng, a[k], b[j], b[k])
		return
	for j: int in na:  # nb == 2 * na
		var a0: Vector3 = a[j]
		var a1: Vector3 = a[(j + 1) % na]
		var b0: Vector3 = b[2 * j]
		var b1: Vector3 = b[2 * j + 1]
		var b2: Vector3 = b[(2 * j + 2) % nb]
		_ground_tri(st, rng, a0, b0, b1)
		_ground_tri(st, rng, a0, b1, a1)
		_ground_tri(st, rng, a1, b1, b2)


func _ground_tri(
	st: SurfaceTool, rng: RandomNumberGenerator, a: Vector3, b: Vector3, c: Vector3
) -> void:
	var y: float = (a.y + b.y + c.y) / 3.0
	var ymax: float = maxf(a.y, maxf(b.y, c.y))
	if ymax < trim_below_m:
		return
	var n: Vector3 = (b - a).cross(c - a).normalized()
	var sand_top: float = 2.4 if _type == IslandData.Type.CAY else 1.25
	var col: Color
	if _type == IslandData.Type.MARINA:  # #91: breakwater, quays and paving
		var ms: IslandShapes.MarinaShape = _s as IslandShapes.MarinaShape
		var over: Color = MarinaBuilder.ground_override(ms, (a + b + c) / 3.0, _cold)
		if over.a > 0.0:
			LowPoly.tri(st, a, b, c, LowPoly.vary(over, rng, 0.03), Vector3.UP)
			return
	if _cold:
		col = _cold_color(y, ymax, n, rng)
	elif y < -2.0:
		col = LowPoly.vary(C_SEABED, rng, 0.03)
	elif y < 0.12:
		col = LowPoly.vary(C_SAND_WET, rng, 0.02)
	elif ymax < sand_top or (y < sand_top + 0.65 and rng.randf() > (y - sand_top + 0.1) / 0.75):
		col = LowPoly.vary(C_SAND, rng, 0.02)
	elif absf(n.y) < 0.72 and (y > 4.0 or _type == IslandData.Type.HIGH):
		var rock: Color = C_VOLCANIC if _type == IslandData.Type.HIGH else C_ROCK
		col = LowPoly.vary(rock, rng, 0.05)
	else:
		var t: float = smoothstep(2.0, 9.0, y)
		col = LowPoly.vary(C_GRASS.lerp(C_JUNGLE, t), rng, 0.05)
	LowPoly.tri(st, a, b, c, col, Vector3.UP)


# ---------------------------------------------------------------- cold-water types


## ROCKY_FIR and FJORD (#74): the builder's terrain and dressing, then the dock. No
## impostor: these islands are big enough to stay as meshes in the distance.
func _build_cold(rng: RandomNumberGenerator) -> void:
	if _type == IslandData.Type.ROCKY_FIR:
		RockyFirBuilder.build(self, _s as IslandShapes.RockyFirShape, rng)
	else:
		FjordBuilder.build(self, _s as IslandShapes.FjordShape, rng)
	if _dock == null:
		return
	var simple: SurfaceTool = LowPoly.new_st()
	_build_dock(rng, simple)
	var far := MeshInstance3D.new()
	far.mesh = simple.commit()
	far.material_override = LowPoly.material()
	_adopt(far, "BuildingsFar", LOD_BUILDINGS_M, 0.0)
	_build_props()


## Issue #74: firs (palm_count of them) on the higher, gentler ground of a town island in a
## cold-water region (Port Harlow), clear of the quay; #91's town builder may replace this.
func _build_cold_firs(rng: RandomNumberGenerator) -> void:
	var reach: float = _radius * 1.3
	var rect := Rect2(-reach, -reach, reach * 2.0, reach * 2.0)
	var ms: IslandShapes.MarinaShape = _s as IslandShapes.MarinaShape
	var ok: Callable = func(p: Vector3, _r: RandomNumberGenerator) -> bool:
		if ms != null and MarinaBuilder.in_town(ms, Vector2(p.x, p.z)):
			return false
		return p.y > 4.0 and RockyFirBuilder.slope(height_local, Vector2(p.x, p.z)) < 0.9
	var firs: Array[Transform3D] = RockyFirBuilder.place(
		rng, rect, data.palm_count, ok, height_local, 7.0
	)
	RockyFirBuilder.add_firs(self, firs, _seed())


## Issue #74: a HARBOR or MARINA island (Port Harlow) in a cold-water region gets the
## granite, pebble, meadow and forest floor of RockyFirBuilder instead of sand and palms' grass.
func _cold_color(y: float, ymax: float, n: Vector3, rng: RandomNumberGenerator) -> Color:
	if y < -2.0:
		return LowPoly.vary(RockyFirBuilder.C_SEABED, rng, 0.03)
	if ymax < 1.6:
		return LowPoly.vary(RockyFirBuilder.C_PEBBLE, rng, 0.03)
	if absf(n.y) < 0.75:
		return LowPoly.vary(RockyFirBuilder.C_ROCK, rng, 0.05)
	var t: float = smoothstep(3.0, 12.0, y)
	return LowPoly.vary(RockyFirBuilder.C_MEADOW.lerp(RockyFirBuilder.C_FOREST_FLOOR, t), rng, 0.04)


# ---------------------------------------------------------------- dock and buildings


func _build_dock(rng: RandomNumberGenerator, simple: SurfaceTool) -> void:
	var dock := MeshInstance3D.new()
	dock.mesh = _dock.build_mesh(height_local, rng, _props)
	dock.material_override = LowPoly.material()
	_adopt(dock, "Dock", 0.0, LOD_BUILDINGS_M)
	_dock.build_simple(simple)
	var names: Array[String] = ["BerthSeaward", "BerthShoreward"]
	var berths: Array[Transform3D] = _dock.berths()
	var dd := DockData.new()
	dd.id = data.dock_ids[0] if not data.dock_ids.is_empty() else StringName(str(data.id) + "_dock")
	dd.island_id = data.id
	var hc: Vector3 = _world * _dock.head_center
	dd.position = Vector2(hc.x, hc.z)
	dd.heading_deg = _s.dock_heading_deg()
	var limits: Array[Vector3] = _dock.berth_limits()
	for i: int in berths.size():
		var m := Marker3D.new()
		m.transform = berths[i]
		_adopt(m, names[i])
		dd.berths.append(_world * berths[i])
		dd.berth_max.append(limits[i])
	var ap: Vector3 = _world * _dock.approach_point()
	dd.approach_point = Vector2(ap.x, ap.z)
	var am := Marker3D.new()
	am.position = _dock.approach_point()
	_adopt(am, "Approach")
	_docks.append(dd)
	var shapes: Array[ContactShape] = _dock.contact_shapes(dd.id)
	for i: int in shapes.size():
		_adopt(shapes[i], "DockContact%d" % i)


## A spot along the shore: `side_m` metres along the beach from the pier (+ = dock side),
## `s` = fraction of the shore radius. Returns the ground point and a basis facing the sea.
func _site(side_m: float, s: float, yaw: float = 0.0) -> Transform3D:
	var phi0: float = atan2(_dock.dir.z, _dock.dir.x)
	var th: float = phi0 + side_m / _radius_at(phi0)
	var out := Vector3(cos(th), 0.0, sin(th))
	var c: Vector3 = out * _radius_at(th) * s
	c.y = height_local(Vector2(c.x, c.z))
	return Transform3D(Basis(out, Vector3.UP, out.cross(Vector3.UP)).rotated(Vector3.UP, yaw), c)


func _build_buildings(b: IslandBuildings, rng: RandomNumberGenerator) -> void:
	var hb := Basis(_dock.dir, Vector3.UP, _dock.side)
	var dock_house: Array[Color] = [
		IslandBuildings.C_WALL,
		IslandBuildings.C_ROOF,
		IslandBuildings.C_SHUTTER,
		Color(0.55, 0.33, 0.22)
	]
	b.house(_house_center, hb, Vector3(2.7, 4.4, 1.95), dock_house)
	if _type == IslandData.Type.HARBOR and data.village:
		var site: Transform3D = _site(-13.0, 0.80)
		b.shed(site.origin, site.basis)
		site = _site(23.0, 0.87)
		b.beach_bar(site.origin, site.basis)
		var cottages: Array[Array] = [
			[34.0, 0.77, Color(0.96, 0.68, 0.66), Color(0.20, 0.52, 0.52), Color(0.96, 0.95, 0.91)],
			[
				-27.0,
				0.78,
				Color(0.99, 0.86, 0.46),
				Color(0.86, 0.86, 0.83),
				Color(0.25, 0.52, 0.76)
			],
			[-38.5, 0.75, Color(0.74, 0.68, 0.90), IslandBuildings.C_ROOF, Color(0.45, 0.80, 0.62)],
		]
		for c: Array in cottages:
			site = _site(c[0], c[1], rng.randf_range(-0.15, 0.15))
			var cols: Array[Color] = [c[2], c[3], c[4], c[4]]
			b.house(site.origin, site.basis, Vector3(2.1, 3.6, 1.6), cols)
	var mi := MeshInstance3D.new()
	mi.mesh = b.st.commit()
	mi.material_override = LowPoly.material()
	_adopt(mi, "Buildings", 0.0, LOD_BUILDINGS_M)


func _build_props() -> void:
	var near := Vector2(0.0, LOD_PROPS_M)
	_multimesh(DockBuilder.crate_mesh(), _prop_list(&"crate"), "Crates", near)
	_multimesh(DockBuilder.barrel_mesh(), _prop_list(&"barrel"), "Barrels", near)


func _prop_list(kind: StringName) -> Array[Transform3D]:
	if _props.has(kind):
		return _props[kind] as Array[Transform3D]
	var empty: Array[Transform3D] = []
	return empty


func _build_moorings(rng: RandomNumberGenerator) -> void:
	var count: int = rng.randi_range(1, 2)
	var placed: Array[Vector3] = []
	var phi0: float = atan2(_dock.dir.z, _dock.dir.x)
	var hc := Vector3(_dock.head_center.x, 0.0, _dock.head_center.z)
	for i: int in 40:
		if placed.size() >= count:
			break
		var sgn: float = -1.0 if rng.randf() < 0.5 else 1.0
		var ang: float = phi0 + sgn * rng.randf_range(0.5, 1.3)
		var p: Vector3 = (
			hc + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(MOOR_MIN_M, MOOR_MAX_M)
		)
		var heading: float = rng.randf() * TAU
		var motor: bool = rng.randf() < 0.4
		if height_local(Vector2(p.x, p.z)) > -3.0:
			continue
		var clear: bool = true
		for q: Vector3 in placed:
			if q.distance_to(p) < 20.0:
				clear = false
		if not clear:
			continue
		placed.append(p)
		var buoy := MeshInstance3D.new()
		buoy.mesh = BoatMeshes.mooring_buoy_mesh()
		buoy.material_override = BoatMeshes.material()
		buoy.position = p
		_adopt(buoy, "MooringBuoy%d" % placed.size(), 0.0, LOD_IMPOSTOR_M)
		var boat := MeshInstance3D.new()
		boat.mesh = BoatMeshes.motorboat_mesh() if motor else BoatMeshes.sloop_mesh()
		boat.material_override = BoatMeshes.material()
		var bb := Basis(Vector3.UP, heading)
		boat.transform = Transform3D(bb, p + bb * Vector3(0, 0, 8.0))  # lying back from the buoy
		_adopt(boat, "MooredBoat%d" % placed.size(), 0.0, LOD_IMPOSTOR_M)
		var hull := ContactShape.box(
			Transform3D(bb, boat.position), MOORED_HALF, MOORED_TOP_M, true
		)
		_adopt(hull, "MooredContact%d" % placed.size())  # #90: a 3 × 9 m box
		_moored.append(buoy)
		var wp: Vector3 = _world * p
		_mooring_points.append(Vector2(wp.x, wp.z))
		_moored.append(boat)


# ---------------------------------------------------------------- vegetation


func _build_vegetation(rng: RandomNumberGenerator) -> void:
	var placed: Array[Vector3] = []
	var palms_hi: Array[Array] = []
	for i: int in PALM_LEANS.size():
		var arr: Array[Transform3D] = []
		palms_hi.append(arr)
	_place_palms(rng, placed, palms_hi)
	var base: int = _seed() * 31
	for i: int in PALM_LEANS.size():
		var xf: Array[Transform3D] = []
		xf.assign(palms_hi[i])
		var seed_i: int = base + i
		_multimesh(
			Flora.palm_mesh(seed_i, PALM_LEANS[i], false),
			xf,
			"Palms%d" % i,
			Vector2(0, LOD_PROPS_M)
		)
		var far := Vector2(LOD_PROPS_M, LOD_IMPOSTOR_M)
		_multimesh(Flora.palm_mesh(seed_i, PALM_LEANS[i], true), xf, "PalmsFar%d" % i, far)
	var trees: Array[Array] = [[], [], [], []]
	if _type != IslandData.Type.CAY:
		_place_trees(rng, placed, trees)
	for i: int in TREE_VARIANTS:
		var xf: Array[Transform3D] = []
		xf.assign(trees[i])
		_multimesh(
			Flora.broadleaf_mesh(base + 50 + i), xf, "Trees%d" % i, Vector2(0, LOD_IMPOSTOR_M)
		)
	var bushes: Array[Array] = [[], [], []]
	var rocks: Array[Array] = [[], [], []]
	_place_bushes_rocks(rng, bushes, rocks)
	for i: int in BUSH_VARIANTS:
		var xf: Array[Transform3D] = []
		xf.assign(bushes[i])
		_multimesh(Flora.bush_mesh(base + 80 + i), xf, "Bushes%d" % i, Vector2(0, LOD_PROPS_M))
	for i: int in ROCK_VARIANTS:
		var xf: Array[Transform3D] = []
		xf.assign(rocks[i])
		_multimesh(Flora.rock_mesh(base + 90 + i), xf, "Rocks%d" % i, Vector2(0, LOD_PROPS_M))


func _place_palms(rng: RandomNumberGenerator, placed: Array[Vector3], out: Array[Array]) -> void:
	var n: int = data.palm_count
	var tries: int = 0
	while placed.size() < n and tries < n * 80:
		tries += 1
		var th: float = rng.randf() * TAU
		var s: float = 0.93 - pow(rng.randf(), 1.5) * 0.6
		var p: Vector3 = _spot(th, s, placed, 3.5)
		if p == Vector3.INF:
			continue
		_add_palm(rng, p, s, out)
		placed.append(p)
		if rng.randf() < 0.45 and placed.size() < n:  # palms like to stand in pairs
			var off := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
			var q: Vector3 = p + off.normalized() * rng.randf_range(1.6, 2.6)
			var th2: float = atan2(q.z, q.x)
			var s2: float = Vector2(q.x, q.z).length() / _radius_at(th2)
			var q2: Vector3 = _spot(th2, s2, placed, 1.5)
			if q2 != Vector3.INF:
				_add_palm(rng, q2, s2, out)
				placed.append(q2)


func _add_palm(rng: RandomNumberGenerator, p: Vector3, s: float, out: Array[Array]) -> void:
	var lean: float = lerpf(0.08, 0.42, smoothstep(0.55, 0.93, s)) * rng.randf_range(0.7, 1.2)
	var best: int = 0
	for i: int in PALM_LEANS.size():
		if absf(PALM_LEANS[i] - lean) < absf(PALM_LEANS[best] - lean):
			best = i
	var sea := Vector3(p.x, 0.0, p.z).normalized()
	var ld: Vector3 = (
		(sea + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))).normalized()
	)
	var b := Basis(Vector3.UP, atan2(-ld.z, ld.x)).scaled(Vector3.ONE * rng.randf_range(0.85, 1.15))
	out[best].append(Transform3D(b, p))


func _place_trees(rng: RandomNumberGenerator, placed: Array[Vector3], out: Array[Array]) -> void:
	var high: bool = _type == IslandData.Type.HIGH
	var tries: int = 320 if high else 70
	for i: int in tries:
		var th: float = rng.randf() * TAU
		var s: float = sqrt(rng.randf()) * (0.9 if high else 0.66)
		var p: Vector3 = _spot(th, s, placed, 4.5 if high else 3.2)
		if p == Vector3.INF or p.y < (3.0 if high else 1.6):
			continue
		if high and _slope(Vector2(p.x, p.z)) > 1.1:
			continue
		placed.append(p)
		var sc: float = rng.randf_range(0.8, 1.6 if high else 1.2)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc)
		out[rng.randi() % TREE_VARIANTS].append(Transform3D(b, p))


func _place_bushes_rocks(
	rng: RandomNumberGenerator, bushes: Array[Array], rocks: Array[Array]
) -> void:
	var n_bush: int = 120
	if _type == IslandData.Type.CAY:
		n_bush = 30
	elif _type == IslandData.Type.HIGH:
		n_bush = 160
	var empty: Array[Vector3] = []
	for i: int in n_bush:
		var th: float = rng.randf() * TAU
		var s: float = sqrt(rng.randf()) * 0.8
		var p: Vector3 = _spot(th, s, empty, 0.0)
		if p == Vector3.INF or p.y < 1.4:
			continue
		var sc := Vector3(
			rng.randf_range(1.0, 2.2), rng.randf_range(0.6, 1.2), rng.randf_range(1.0, 2.2)
		)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(sc)
		bushes[rng.randi() % BUSH_VARIANTS].append(Transform3D(b, p))
	var clusters: int = 14 if _type == IslandData.Type.HIGH else 7
	var dock_phi: float = atan2(_dock.dir.z, _dock.dir.x) if _dock != null else 1e3
	for i: int in clusters:
		var th: float = rng.randf() * TAU
		if absf(angle_difference(th, dock_phi)) < 0.5:
			continue
		var r: float = _radius_at(th) * rng.randf_range(0.96, 1.06)
		var c := Vector3(cos(th) * r, 0.0, sin(th) * r)
		if _type == IslandData.Type.MARINA:
			if MarinaBuilder.in_town(_s as IslandShapes.MarinaShape, Vector2(c.x, c.z)):
				continue
		var big: float = 2.0 if _type == IslandData.Type.HIGH else 1.0
		for k: int in rng.randi_range(2, 4):
			var q: Vector3 = c + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2)) * big
			q.y = height_local(Vector2(q.x, q.z))
			var sc := (
				Vector3(
					rng.randf_range(0.6, 1.5), rng.randf_range(0.4, 0.9), rng.randf_range(0.6, 1.5)
				)
				* big
			)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(sc)
			rocks[rng.randi() % ROCK_VARIANTS].append(Transform3D(b, q))


func _in_town(p: Vector3) -> bool:
	var ms: IslandShapes.MarinaShape = _s as IslandShapes.MarinaShape
	return ms != null and MarinaBuilder.in_town(ms, Vector2(p.x, p.z))


func _slope(p: Vector2) -> float:
	var e: float = 1.5
	var gx: float = height_local(p + Vector2(e, 0)) - height_local(p - Vector2(e, 0))
	var gz: float = height_local(p + Vector2(0, e)) - height_local(p - Vector2(0, e))
	return Vector2(gx, gz).length() / (2.0 * e)


## A dry spot clear of the dock, the buildings and other plants, or Vector3.INF.
func _spot(th: float, s: float, placed: Array[Vector3], spacing: float) -> Vector3:
	var r: float = _radius_at(th) * s
	var p := Vector3(cos(th) * r, 0.0, sin(th) * r)
	p.y = height_local(Vector2(p.x, p.z))
	if p.y < 0.45 or _in_town(p):  # #91: no trees in the town or the harbour
		return Vector3.INF
	if _dock != null:
		if _dock.dist_to_pier(Vector2(p.x, p.z)) < 4.5:
			return Vector3.INF
		# Keep a clear lane between the house porch and the pier.
		var lane := Vector2(p.x - _house_center.x, p.z - _house_center.z)
		var to_pier := Vector2(_dock.start.x - _house_center.x, _dock.start.z - _house_center.z)
		var in_lane: bool = absf(lane.normalized().angle_to(to_pier.normalized())) < 0.5
		if lane.length() < to_pier.length() + 2.0 and in_lane:
			return Vector3.INF
	for k: Vector3 in _keepouts:
		if Vector2(p.x - k.x, p.z - k.z).length() < k.y:
			return Vector3.INF
	for q: Vector3 in placed:
		if Vector2(p.x - q.x, p.z - q.z).length() < spacing:
			return Vector3.INF
	return p


# ---------------------------------------------------------------- impostor


## A camera-facing quad showing the island, rendered once into a 256 px texture.
func _build_impostor() -> void:
	var rmax: float = 0.0
	for k: int in 36:
		rmax = maxf(rmax, _radius_at(TAU * k / 36.0))
	var size: float = maxf(rmax * 2.2, (_peak + 14.0) * 1.3)
	var vp := SubViewport.new()
	vp.size = Vector2i(IMPOSTOR_PX, IMPOSTOR_PX)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	for c: Node in get_children():
		var gi: GeometryInstance3D = c as GeometryInstance3D
		if gi == null or gi.visibility_range_end != LOD_IMPOSTOR_M:
			continue
		var copy: GeometryInstance3D = gi.duplicate() as GeometryInstance3D
		copy.visibility_range_begin = 0.0
		copy.visibility_range_end = 0.0
		vp.add_child(copy)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = size
	cam.far = rmax * 8.0
	cam.position = Vector3(0.0, size * 0.5, rmax * 3.0)
	vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.25
	vp.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.70, 0.84, 0.95)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	_adopt(vp, "ImpostorViewport")
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = vp.get_texture()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.position = Vector3(0.0, size * 0.5, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_adopt(mi, "Impostor", LOD_IMPOSTOR_M, 0.0)
