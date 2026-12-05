class_name HullMesh
extends RefCounted
## Procedural low-poly Sloop 32: hull with boot stripe, deck, teak cockpit, cabin, keel,
## rudder, mast and boom (wheel steering: boat/details/wheel.gd). Flat shaded, vertex
## coloured. Bow points to -Z, waterline y = 0.
## Visual sizes only; the physics lives in BoatConfig.

const WHITE := Color(0.93, 0.93, 0.9)
const STRIPE := Color(0.1, 0.3, 0.68)
const BOTTOM := Color(0.12, 0.17, 0.3)
const DECK := Color(0.86, 0.86, 0.82)
const TEAK := Color(0.62, 0.45, 0.27)
const SPAR := Color(0.75, 0.76, 0.78)
const LEAD := Color(0.2, 0.2, 0.22)
const RIG := Color(0.15, 0.15, 0.15)

const MAST_Z: float = -0.9  # SailRig.MAST_X forward of CoG
const MAST_TOP_Y: float = 14.2  # above the waterline
const DECK_Y: float = 0.85
const BOOM_ABOVE_DECK: float = 1.15  # gooseneck 2.0 m above the waterline
const BOOM_LENGTH: float = 4.2
const RUDDER_Z: float = 4.2
const JIB_TACK := Vector3(0.0, 1.2, -4.6)  # stemhead, SailRig.TACK
## Stations bow to stern: z, half beam, deck height, keel line height.
const STATIONS: Array[Vector4] = [
	Vector4(-4.9, 0.05, 1.1, 0.25),
	Vector4(-3.6, 0.95, 0.98, -0.35),
	Vector4(-1.8, 1.5, 0.9, -0.55),
	Vector4(0.2, 1.75, 0.85, -0.6),
	Vector4(2.4, 1.65, 0.85, -0.5),
	Vector4(4.85, 1.3, 0.9, -0.2),
]

static var _material: StandardMaterial3D


## Builds the boat under `root`; returns {"boom": Node3D pivot, "rudder": Node3D pivot}.
static func build(root: Node3D) -> Dictionary:
	root.add_child(_hull())
	var cabin := BoxMesh.new()
	cabin.size = Vector3(2.1, 0.5, 3.0)
	root.add_child(_instance(cabin, DECK, Vector3(0.0, DECK_Y + 0.25, -0.4)))
	var cockpit := BoxMesh.new()
	cockpit.size = Vector3(1.7, 0.06, 2.2)
	root.add_child(_instance(cockpit, TEAK, Vector3(0.0, DECK_Y + 0.03, 2.9)))
	var keel := BoxMesh.new()
	keel.size = Vector3(0.18, 1.0, 1.3)
	root.add_child(_instance(keel, BOTTOM, Vector3(0.0, -1.0, 0.0)))
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.4, 0.3, 1.8)
	root.add_child(_instance(bulb, LEAD, Vector3(0.0, -1.55, 0.1)))

	var rudder := Node3D.new()
	rudder.name = "Rudder"
	rudder.position = Vector3(0.0, 0.0, RUDDER_Z)
	root.add_child(rudder)
	var blade := BoxMesh.new()
	blade.size = Vector3(0.08, 1.3, 0.6)
	rudder.add_child(_instance(blade, BOTTOM, Vector3(0.0, -0.6, 0.3)))

	var mast := CylinderMesh.new()
	mast.top_radius = 0.06
	mast.bottom_radius = 0.09
	mast.height = MAST_TOP_Y - DECK_Y
	mast.radial_segments = 6
	mast.rings = 1
	root.add_child(_instance(mast, SPAR, Vector3(0.0, DECK_Y + mast.height * 0.5, MAST_Z)))
	var boom := Node3D.new()
	boom.name = "Boom"
	boom.position = Vector3(0.0, DECK_Y + BOOM_ABOVE_DECK, MAST_Z)
	root.add_child(boom)
	var boom_mesh := BoxMesh.new()
	boom_mesh.size = Vector3(0.1, 0.14, BOOM_LENGTH + 0.15)
	boom.add_child(_instance(boom_mesh, SPAR, Vector3(0.0, 0.0, BOOM_LENGTH * 0.5)))
	root.add_child(_rigging())
	return {"boom": boom, "rudder": rudder}


static func _hull() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in STATIONS.size() - 1:
		for side: float in [1.0, -1.0]:
			var a: Array[Vector3] = _profile(STATIONS[i], side)
			var b: Array[Vector3] = _profile(STATIONS[i + 1], side)
			var colors: Array[Color] = [WHITE, STRIPE, BOTTOM, BOTTOM]
			for k in colors.size():
				_quad(st, a[k], a[k + 1], b[k + 1], b[k], colors[k])
		var pa: Array[Vector3] = _profile(STATIONS[i], -1.0)
		var sa: Array[Vector3] = _profile(STATIONS[i], 1.0)
		var pb: Array[Vector3] = _profile(STATIONS[i + 1], -1.0)
		var sb: Array[Vector3] = _profile(STATIONS[i + 1], 1.0)
		_quad(st, pa[0], sa[0], sb[0], pb[0], DECK)
	# Transom.
	var sp: Array[Vector3] = _profile(STATIONS[STATIONS.size() - 1], -1.0)
	var ss: Array[Vector3] = _profile(STATIONS[STATIONS.size() - 1], 1.0)
	_quad(st, sp[0], ss[0], ss[1], sp[1], WHITE)
	_quad(st, sp[1], ss[1], ss[2], sp[2], STRIPE)
	_quad(st, sp[2], ss[2], ss[3], sp[3], BOTTOM)
	_tri(st, sp[3], ss[3], ss[4], BOTTOM)
	var mesh := st.commit()
	mesh.surface_set_material(0, material())
	var mi := MeshInstance3D.new()
	mi.name = "Hull"
	mi.mesh = mesh
	return mi


## Deck edge, stripe top, stripe bottom, bilge, keel line for one station and side.
static func _profile(s: Vector4, side: float) -> Array[Vector3]:
	return [
		Vector3(s.y * side, s.z, s.x),
		Vector3(s.y * 0.96 * side, 0.25, s.x),
		Vector3(s.y * 0.92 * side, 0.05, s.x),
		Vector3(s.y * 0.8 * side, -0.2, s.x),
		Vector3(0.0, s.w, s.x),
	]


static func _rigging() -> MeshInstance3D:
	var top := Vector3(0.0, MAST_TOP_Y, MAST_Z)
	var spreader := Vector3(0.0, MAST_TOP_Y * 0.7, MAST_Z)
	var pts: Array[Vector3] = [
		JIB_TACK,
		top,
		top,
		Vector3(0.0, 0.95, 4.8),
		spreader,
		Vector3(1.6, DECK_Y, -0.4),
		spreader,
		Vector3(-1.6, DECK_Y, -0.4),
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
