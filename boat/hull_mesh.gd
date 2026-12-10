class_name HullMesh
extends RefCounted
## Procedural low-poly Sloop 32: hull with boot stripe, deck, teak cockpit, cabin, keel,
## rudder, mast and boom (wheel steering: boat/details/wheel.gd). Flat shaded, vertex
## coloured. Bow points to -Z, waterline y = 0.
## Visual sizes only; the physics lives in BoatConfig. Ticket 86: every size comes from the
## BoatType (data/boats/<id>.tres).

const SUBDIV: int = 3  # smooth sections per station interval

const WHITE := Color(0.93, 0.93, 0.9)
const STRIPE := Color(0.1, 0.3, 0.68)
const BOTTOM := Color(0.12, 0.17, 0.3)
const DECK := Color(0.86, 0.86, 0.82)
const TEAK := Color(0.62, 0.45, 0.27)
const SPAR := Color(0.75, 0.76, 0.78)
const LEAD := Color(0.2, 0.2, 0.22)
const RIG := Color(0.15, 0.15, 0.15)

static var _material: StandardMaterial3D
static var _hull_material: StandardMaterial3D


## Builds the boat under `root`; returns {"boom": Node3D pivot, "rudder": Node3D pivot, "mast":
## MeshInstance3D, "rigging": MeshInstance3D} (ticket 61's RigVisuals drops the mast).
## t: the boat type (null = the default).
static func build(root: Node3D, t: BoatType = null) -> Dictionary:
	if t == null:
		t = BoatTypes.default_type()
	root.add_child(_hull(t))
	var cabin := BoxMesh.new()
	cabin.size = t.cabin_size
	root.add_child(_instance(cabin, DECK, t.cabin_pos))
	var cockpit := BoxMesh.new()
	cockpit.size = t.cockpit_size
	root.add_child(_instance(cockpit, TEAK, t.cockpit_pos))
	var keel := BoxMesh.new()
	keel.size = t.keel_size
	root.add_child(_instance(keel, BOTTOM, t.keel_pos))
	var bulb := BoxMesh.new()
	bulb.size = t.bulb_size
	root.add_child(_instance(bulb, LEAD, t.bulb_pos))

	var rudder := Node3D.new()
	rudder.name = "Rudder"
	rudder.position = Vector3(0.0, 0.0, t.rudder_z)
	root.add_child(rudder)
	var blade := BoxMesh.new()
	blade.size = t.rudder_blade_size
	rudder.add_child(_instance(blade, BOTTOM, t.rudder_blade_pos))

	var mast := CylinderMesh.new()
	mast.top_radius = 0.06
	mast.bottom_radius = 0.09
	mast.height = t.mast_top_y - t.deck_y
	mast.radial_segments = 6
	mast.rings = 1
	var mast_mi: MeshInstance3D = _instance(
		mast, SPAR, Vector3(0.0, t.deck_y + mast.height * 0.5, t.mast_z)
	)
	mast_mi.name = "Mast"
	root.add_child(mast_mi)
	var boom := Node3D.new()
	boom.name = "Boom"
	boom.position = Vector3(0.0, t.deck_y + t.boom_above_deck, t.mast_z)
	root.add_child(boom)
	var boom_mesh := BoxMesh.new()
	boom_mesh.size = Vector3(0.1, 0.14, t.boom_length + 0.15)
	boom.add_child(_instance(boom_mesh, SPAR, Vector3(0.0, 0.0, t.boom_length * 0.5)))
	var rigging: MeshInstance3D = _rigging(t)
	root.add_child(rigging)
	return {"boom": boom, "rudder": rudder, "mast": mast_mi, "rigging": rigging}


static func _hull(t: BoatType) -> MeshInstance3D:
	var stations: Array[Vector4] = t.stations
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var colors: Array[Color] = [WHITE, STRIPE, BOTTOM, BOTTOM]
	var n: int = (stations.size() - 1) * SUBDIV
	for i in n:
		var pa: Array[Vector3] = _profile(t, float(i) / SUBDIV, -1.0)
		var sa: Array[Vector3] = _profile(t, float(i) / SUBDIV, 1.0)
		var pb: Array[Vector3] = _profile(t, float(i + 1) / SUBDIV, -1.0)
		var sb: Array[Vector3] = _profile(t, float(i + 1) / SUBDIV, 1.0)
		for k in colors.size():
			_quad(st, sa[k], sa[k + 1], sb[k + 1], sb[k], colors[k])
			_quad(st, pa[k], pb[k], pb[k + 1], pa[k + 1], colors[k])
		_quad(st, pa[0], sa[0], sb[0], pb[0], DECK)
	# Transom.
	var sp: Array[Vector3] = _profile(t, float(stations.size() - 1), -1.0)
	var ss: Array[Vector3] = _profile(t, float(stations.size() - 1), 1.0)
	_quad(st, sp[0], ss[0], ss[1], sp[1], WHITE)
	_quad(st, sp[1], ss[1], ss[2], sp[2], STRIPE)
	_quad(st, sp[2], ss[2], ss[3], sp[3], BOTTOM)
	_tri(st, sp[3], ss[3], sp[4], BOTTOM)
	var mesh := st.commit()
	mesh.surface_set_material(0, hull_material())
	var mi := MeshInstance3D.new()
	mi.name = "Hull"
	mi.mesh = mesh
	return mi


## Smooth (Catmull-Rom) section at station coordinate u (0 = bow ... stations.size() - 1 =
## transom): z, half beam, deck height, keel height, flare, rake.
static func _section(t_type: BoatType, u: float) -> PackedFloat32Array:
	var last: int = t_type.stations.size() - 1
	var i: int = mini(int(u), last - 1)
	var t: float = u - i
	var out := PackedFloat32Array()
	for c in 6:
		var v: Array[float] = []
		for j in [i - 1, i, i + 1, i + 2]:
			v.append(_param(t_type, clampi(j, 0, last), c))
		var t2: float = t * t
		var t3: float = t2 * t
		out.append(
			(
				0.5
				* (
					2.0 * v[1]
					+ (v[2] - v[0]) * t
					+ (2.0 * v[0] - 5.0 * v[1] + 4.0 * v[2] - v[3]) * t2
					+ (3.0 * v[1] - v[0] - 3.0 * v[2] + v[3]) * t3
				)
			)
		)
	return out


static func _param(t: BoatType, i: int, c: int) -> float:
	match c:
		4:
			return t.flare[i]
		5:
			return t.rake[i]
		_:
			var s: Vector4 = t.stations[i]
			return [s.x, s.y, s.z, s.w][c]


## Deck edge, stripe top, stripe bottom, bilge, keel line for one section and side.
static func _profile(t: BoatType, u: float, side: float) -> Array[Vector3]:
	var s: PackedFloat32Array = _section(t, u)
	var half: float = maxf(s[1], 0.0)
	var f: float = s[4]
	var keel: float = s[3]
	var top: float = clampf(0.25, keel + 0.06, s[2] - 0.1)
	var bot: float = clampf(0.05, keel + 0.03, top - 0.02)
	var bilge: float = clampf(-0.2, keel + 0.015, bot - 0.02)
	var xs: Array[float] = [1.0, 0.96 - f, 0.92 - f * 1.5, 0.8 - f * 2.0, 0.0]
	if half < 0.001 and bilge - keel < 0.03:
		# On the stem line the bilge folds into the keel point (no sliver faces).
		bilge = keel
		xs[3] = 0.0
	var ys: Array[float] = [s[2], top, bot, bilge, keel]
	var out: Array[Vector3] = []
	for k in ys.size():
		out.append(Vector3(half * xs[k] * side, ys[k], s[0] + s[5] * (s[2] - ys[k])))
	return out


static func _rigging(t: BoatType) -> MeshInstance3D:
	var top := Vector3(0.0, t.mast_top_y, t.mast_z)
	var spreader := Vector3(0.0, t.mast_top_y * t.spreader_share, t.mast_z)
	var pts: Array[Vector3] = [
		t.jib_tack,
		top,
		top,
		t.backstay_foot,
		spreader,
		t.chainplate,
		spreader,
		t.chainplate * Vector3(-1.0, 1.0, 1.0),
	]
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for p in pts:
		im.surface_add_vertex(p)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.name = "Rigging"
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = RIG
	mi.material_override = mat
	return mi


## The hull's own material: vertex colours, single sided (the hull is a closed surface).
static func hull_material() -> StandardMaterial3D:
	if _hull_material == null:
		_hull_material = StandardMaterial3D.new()
		_hull_material.vertex_color_use_as_albedo = true
		_hull_material.roughness = 0.85
	return _hull_material


## One shared material: vertex colours, double sided, matte.
static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.roughness = 0.85
	return _material


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	for p: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_color(color)
		st.add_vertex(p)


static func _quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color
) -> void:
	_tri(st, a, b, c, color)
	_tri(st, a, c, d, color)


## A primitive mesh rebuilt flat shaded in one colour (for other boat parts).
static func flat(mesh: Mesh, color: Color, pos: Vector3) -> MeshInstance3D:
	return _instance(mesh, color, pos)


## A primitive mesh rebuilt flat shaded in one colour.
static func _instance(mesh: Mesh, color: Color, pos: Vector3) -> MeshInstance3D:
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if idx.is_empty():
		for i in range(0, verts.size() - 2, 3):
			_tri(st, verts[i], verts[i + 1], verts[i + 2], color)
	else:
		for i in range(0, idx.size() - 2, 3):
			_tri(st, verts[idx[i]], verts[idx[i + 1]], verts[idx[i + 2]], color)
	var out := st.commit()
	out.surface_set_material(0, material())
	var mi := MeshInstance3D.new()
	mi.mesh = out
	mi.position = pos
	return mi
