@tool
class_name Island
extends Node3D
## A low poly tropical island built from an IslandData (ticket 18): terrain, palms and trees,
## buildings, a timber T-dock and moored boats; ported from the proof of concept.
## `height_at` is the single source of the island's shape, above and below the water.
## Local space: the island centre is the origin, y = 0 is mean sea level, and the node turns by
## data.rotation_deg (compass, clockwise). No collision: the seabed (tickets 54, 19) and the
## contact layer (ticket 65) do that.

# Seabed shelf past the shoreline (s = distance / shore radius); held at the last value beyond.
const SEA_S: Array[float] = [1.0, 1.06, 1.15, 1.3, 1.8]
const SEA_H: Array[float] = [0.0, -0.8, -2.0, -6.0, -20.0]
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

const DOCK_S0: float = 0.86  # pier starts here (fraction of the shore radius)
const DOCK_S1: float = 1.30  # T-head starts at least here
const HOUSE_S: float = 0.78
const HOUSE_SIDE: float = 9.0  # house offset from the pier, along the shore
const MOOR_MIN_M: float = 40.0
const MOOR_MAX_M: float = 80.0
## The default Game seed (1234) + Game.RNG_ISLANDS (303): the editor has no autoloads.
const EDITOR_BASE_SEED: int = 1537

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

var _shape := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _type: IslandData.Type = IslandData.Type.HARBOR
var _radius: float = 70.0
var _peak: float = 14.0
var _world: Transform3D = Transform3D.IDENTITY  # world from local
var _hill_center := Vector2.ZERO
var _hill2_center := Vector2.ZERO
var _cliff_phi: float = 0.0
var _dock: DockBuilder  # null: no dock
var _house_center := Vector3(1e5, 0, 1e5)
var _docks: Array[DockData] = []
var _keepouts: Array[Vector3] = []  # x, radius, z
var _props: Dictionary = {}  # StringName -> Array[Transform3D]
var _moored: Array[Node3D] = []
var _prepared: bool = false
var _build_queued: bool = false


func _ready() -> void:
	if data != null:
		build()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _moored.is_empty():
		return
	for n: Node3D in _moored:
		var w: Vector3 = n.global_position
		n.position.y = Waves.height(Vector2(w.x, w.z))


# ---------------------------------------------------------------- public API


## Builds (or rebuilds) everything from `data`.
func build() -> void:
	for c: Node in get_children():
		if c.has_meta(&"generated"):
			remove_child(c)
			c.free()
	_moored.clear()
	_props = {}
	_keepouts.clear()
	_docks.clear()
	if data == null:
		return
	_prepare()
	transform = _world
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed()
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
	set_process(not _moored.is_empty())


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
	var s: float = p.length() / _radius_at(atan2(p.y, p.x))
	return _height(s, p)


# ---------------------------------------------------------------- shape


func _seed() -> int:
	if Engine.is_editor_hint():
		return EDITOR_BASE_SEED + data.seed
	return Game.rng_seed(Game.RNG_ISLANDS) + data.seed


func _prepare() -> void:
	_prepared = true
	_type = data.type
	_radius = clampf(data.radius_m, 15.0, 200.0)
	match _type:
		IslandData.Type.CAY:
			_peak = clampf(data.peak_height_m, 2.0, 4.0)
		IslandData.Type.HIGH:
			_peak = clampf(data.peak_height_m, 60.0, 120.0)
		_:
			_peak = clampf(data.peak_height_m, 0.0, 40.0)
	var rot: float = deg_to_rad(data.rotation_deg)
	_world = Transform3D(Basis(Vector3.UP, -rot), Vector3(data.position.x, 0.0, data.position.y))
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed()
	_shape.seed = rng.seed
	_shape.frequency = 0.025
	_detail.seed = rng.seed + 101
	_detail.frequency = 0.05
	var a: float = deg_to_rad(data.dock_angle_deg)
	var out := Vector3(sin(a), 0.0, -cos(a))  # compass bearing in local space
	var side: Vector3 = out.cross(Vector3.UP)
	var has_dock: bool = (
		_type == IslandData.Type.HARBOR
		or (_type == IslandData.Type.HIGH and not data.dock_ids.is_empty())
	)
	_dock = null
	_house_center = Vector3(1e5, 0, 1e5)
	var behind: Vector2 = -Vector2(out.x, out.z) * _radius * 0.25
	var sv := Vector2(side.x, side.z)
	_hill_center = behind + sv * rng.randf_range(0.1, 0.3) * _radius
	_hill2_center = behind * 0.3 - sv * rng.randf_range(0.3, 0.45) * _radius
	if _type == IslandData.Type.HIGH:
		_hill_center = behind * 0.5 + sv * rng.randf_range(-0.1, 0.1) * _radius
	_cliff_phi = atan2(-out.z, -out.x) + rng.randf_range(-0.8, 0.8)  # away from the dock
	if has_dock:
		var phi: float = atan2(out.z, out.x)
		var rd: float = _radius_at(phi)
		_dock = DockBuilder.new()
		_dock.setup(out, rd * DOCK_S0, _head_distance(out, rd))
		_house_center = out * rd * HOUSE_S + side * HOUSE_SIDE


## How far out the T-head starts: at least DOCK_S1 × the shore radius, and far enough that the
## deepened water around it (DockBuilder.HEAD_CLEAR_M) never reaches the shore.
func _head_distance(out: Vector3, rd: float) -> float:
	var dist: float = rd * DOCK_S1
	var clear: float = DockBuilder.HEAD_CLEAR_M + 1.0
	for i: int in 200:
		var hc: Vector2 = Vector2(out.x, out.z) * (dist + DockBuilder.HEAD_D * 0.5)
		var ok: bool = true
		for k: int in 144:
			var phi: float = TAU * k / 144.0
			var shore: Vector2 = Vector2(cos(phi), sin(phi)) * _radius_at(phi)
			if shore.distance_to(hc) < clear:
				ok = false
				break
		if ok:
			return dist
		dist += 1.0
	return dist


func _radius_at(phi: float) -> float:
	return _radius * (1.0 + 0.22 * _shape.get_noise_2d(cos(phi) * 50.0, sin(phi) * 50.0))


func _height(s: float, p: Vector2) -> float:
	var h: float
	if s >= 1.0:
		h = _interp(s) + _detail.get_noise_2d(p.x, p.y) * 0.35 * clampf((s - 1.0) * 8.0, 0.0, 1.0)
		if _dock != null:
			h = minf(h, _dock.head_cap(p))
		return h
	var beach: float = 1.1 * pow(clampf((1.0 - s) / 0.14, 0.0, 1.0), 0.8)
	var fine: float = (
		_detail.get_noise_2d(p.x * 2.0, p.y * 2.0) * 0.15 * clampf((1.0 - s) * 8.0, 0.0, 1.0)
	)
	if _type == IslandData.Type.HIGH:
		h = _high_land(s, p, beach) + fine
	else:
		var inland_w: float = smoothstep(0.86, 0.55, s)
		var d: Vector2 = p - _hill_center
		var hill: float = _peak * exp(-d.length_squared() / pow(_radius * 0.36, 2.0))
		var d2: Vector2 = p - _hill2_center
		hill += _peak * 0.55 * exp(-d2.length_squared() / pow(_radius * 0.26, 2.0))
		var roll: float = (_detail.get_noise_2d(p.x * 0.6, p.y * 0.6) * 0.5 + 0.5) * 3.0
		if _type == IslandData.Type.CAY:
			roll *= 0.25
		h = beach + inland_w * (hill + roll) + fine
	if _dock != null:  # keep the ground under the pier below the deck
		var dp: float = _dock.dist_to_pier(p)
		h = minf(h, lerpf(0.75, h, smoothstep(2.5, 5.5, dp)))
	return h


## Volcanic high island: a cone with ridges, and sea cliffs on one side.
func _high_land(s: float, p: Vector2, beach: float) -> float:
	var d: float = (p - _hill_center).length()
	var cone: float = _peak * pow(clampf(1.0 - d / (_radius * 1.05), 0.0, 1.0), 1.6)
	var ridges: float = absf(_detail.get_noise_2d(p.x * 0.5, p.y * 0.5)) * _peak * 0.12
	var inland_w: float = smoothstep(0.98, 0.78, s)
	var phi: float = atan2(p.y, p.x)
	var cw: float = smoothstep(0.9, 0.35, absf(angle_difference(phi, _cliff_phi)))
	var cliff: float = cw * minf(_peak * 0.3, 28.0) * smoothstep(1.0, 0.95, s)
	var roll: float = (_detail.get_noise_2d(p.x * 0.6, p.y * 0.6) * 0.5 + 0.5) * 3.0
	return beach * (1.0 - cw) + inland_w * (cone + ridges * (1.0 - s) + roll) + cliff


static func _interp(x: float) -> float:
	for i: int in range(1, SEA_S.size()):
		if x <= SEA_S[i]:
			var t: float = (x - SEA_S[i - 1]) / (SEA_S[i] - SEA_S[i - 1])
			return lerpf(SEA_H[i - 1], SEA_H[i], t)
	return SEA_H[SEA_H.size() - 1]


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
		var n: int = SEG_OUTER
		if ri < RINGS_CORE.size():
			n = SEG_CORE
		elif ri < RINGS_CORE.size() + RINGS_INNER.size():
			n = SEG_INNER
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
	var n: Vector3 = (b - a).cross(c - a).normalized()
	var sand_top: float = 2.4 if _type == IslandData.Type.CAY else 1.25
	var col: Color
	if y < -2.0:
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
	dd.heading_deg = fposmod(data.rotation_deg + data.dock_angle_deg, 360.0)
	for i: int in berths.size():
		var m := Marker3D.new()
		m.transform = berths[i]
		_adopt(m, names[i])
		dd.berths.append(_world * berths[i])
	var ap: Vector3 = _world * _dock.approach_point()
	dd.approach_point = Vector2(ap.x, ap.z)
	var am := Marker3D.new()
	am.position = _dock.approach_point()
	_adopt(am, "Approach")
	_docks.append(dd)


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
		_moored.append(buoy)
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
	if p.y < 0.45:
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
