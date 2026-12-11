class_name HullMesh
extends RefCounted
## Procedural low-poly Sloop 32: hull with boot stripe, sheer stripe, cove line and the name on
## the transom (#111: colours from the Livery, paint()), deck, teak cockpit, cabin, keel,
## rudder, mast and boom (wheel steering: boat/details/wheel.gd). Flat shaded, vertex
## coloured. Bow points to -Z, waterline y = 0.
## Visual sizes only; the physics lives in BoatConfig. #110: every size comes from the
## BoatType (data/boats/<id>.tres).

const SUBDIV: int = 3  # smooth sections per station interval

const WHITE := Color(0.957, 0.945, 0.918)
const NAVY := Color(0.1, 0.16, 0.34)
const BOTTOM := Color(0.12, 0.17, 0.3)
const DECK := Color(0.86, 0.86, 0.82)
const TEAK := Color(0.62, 0.45, 0.27)
const SPAR := Color(0.75, 0.76, 0.78)
const LEAD := Color(0.2, 0.2, 0.22)
const RIG := Color(0.15, 0.15, 0.15)
const CANVAS := Color(0.16, 0.22, 0.38)  # dodger and bimini cloth (#8)

## Issue #111: hull surfaces, one per colour region (livery: the first four).
const TOPSIDES_R: int = 0
const SHEER_R: int = 1
const COVE_R: int = 2
const BOOT_R: int = 3
const BOTTOM_R: int = 4
const DECK_R: int = 5
const REGION_COUNT: int = 6
## The region of each band between consecutive _profile points.
const BANDS: Array[int] = [SHEER_R, TOPSIDES_R, COVE_R, TOPSIDES_R, BOOT_R, BOTTOM_R, BOTTOM_R]
const DEFAULT_COLORS: Array[Color] = [WHITE, NAVY, NAVY, NAVY, BOTTOM, DECK]
## Below the deck edge: sheer stripe bottom, cove line top, cove line bottom (m).
const STRIPE_DEPTHS: Array[float] = [0.09, 0.15, 0.175]
const NAME_FONT: String = "res://ui/fonts/Barlow-SemiBold.ttf"
const NAME_FONT_PX: int = 96
const NAME_EM_M: float = 0.3  # the name's font size on the transom
const NAME_OFF_M: float = 0.008  # off the transom face
const NAME_WIDTH_SHARE: float = 0.8  # of the transom's width the longest name may take

static var _material: StandardMaterial3D
static var _hull_material: StandardMaterial3D


## Builds the boat under `root`; returns {"boom": Node3D pivot, "rudder": Node3D pivot, "mast":
## MeshInstance3D, "rigging": MeshInstance3D, "hull": MeshInstance3D} (#86's RigVisuals
## drops the mast; #111's paint() colours the hull), in the type's default livery.
## t: the boat type (null = the default).
static func build(root: Node3D, t: BoatType = null) -> Dictionary:
	if t == null:
		t = BoatTypes.default_type()
	var hull: MeshInstance3D = _hull(t)
	root.add_child(hull)
	var cabin := BoxMesh.new()
	cabin.size = t.cabin_size
	root.add_child(_instance(cabin, DECK, t.cabin_pos))
	_add_canvas(root, t)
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
	return {"boom": boom, "rudder": rudder, "mast": mast_mi, "rigging": rigging, "hull": hull}


## Issue #8: the dodger (a box over the companionway) and the bimini (a slab on four posts),
## where the type has them.
static func _add_canvas(root: Node3D, t: BoatType) -> void:
	if t.dodger_size != Vector3.ZERO:
		var dodger := BoxMesh.new()
		dodger.size = t.dodger_size
		var mi: MeshInstance3D = _instance(dodger, CANVAS, t.dodger_pos)
		mi.name = "Dodger"
		root.add_child(mi)
	if t.bimini_size != Vector3.ZERO:
		var bimini := BoxMesh.new()
		bimini.size = t.bimini_size
		var top: MeshInstance3D = _instance(bimini, CANVAS, t.bimini_pos)
		top.name = "Bimini"
		root.add_child(top)
		var base_y: float = t.deck_y
		var h: float = t.bimini_pos.y - base_y
		var post := BoxMesh.new()
		post.size = Vector3(0.05, h, 0.05)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var p := Vector3(
					sx * (t.bimini_size.x * 0.5 - 0.05),
					base_y + h * 0.5,
					t.bimini_pos.z + sz * (t.bimini_size.z * 0.5 - 0.05)
				)
				root.add_child(_instance(post, SPAR, p))


static func _hull(t: BoatType) -> MeshInstance3D:
	var stations: Array[Vector4] = t.stations
	var sts: Array[SurfaceTool] = []
	for r in REGION_COUNT:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts.append(st)
	var n: int = (stations.size() - 1) * SUBDIV
	for i in n:
		var pa: Array[Vector3] = _profile(t, float(i) / SUBDIV, -1.0)
		var sa: Array[Vector3] = _profile(t, float(i) / SUBDIV, 1.0)
		var pb: Array[Vector3] = _profile(t, float(i + 1) / SUBDIV, -1.0)
		var sb: Array[Vector3] = _profile(t, float(i + 1) / SUBDIV, 1.0)
		for k in BANDS.size():
			var st: SurfaceTool = sts[BANDS[k]]
			var c: Color = DEFAULT_COLORS[BANDS[k]]
			_quad(st, sa[k], sa[k + 1], sb[k + 1], sb[k], c)
			_quad(st, pa[k], pb[k], pb[k + 1], pa[k + 1], c)
		_quad(sts[DECK_R], pa[0], sa[0], sb[0], pb[0], DECK)
	# Transom.
	var sp: Array[Vector3] = _profile(t, float(stations.size() - 1), -1.0)
	var ss: Array[Vector3] = _profile(t, float(stations.size() - 1), 1.0)
	var last: int = BANDS.size() - 1
	for k in last:
		_quad(sts[BANDS[k]], sp[k], ss[k], ss[k + 1], sp[k + 1], DEFAULT_COLORS[BANDS[k]])
	_tri(sts[BANDS[last]], sp[last], ss[last], sp[last + 1], BOTTOM)
	var mesh := ArrayMesh.new()
	for r in REGION_COUNT:
		sts[r].commit(mesh)
		mesh.surface_set_material(r, _region_material(r))
	var mi := MeshInstance3D.new()
	mi.name = "Hull"
	mi.mesh = mesh
	mi.add_child(_name_label(sp, ss))
	paint(mi, Livery.for_type(t))
	return mi


## Issue #111: paints a hull built by build() (its "Hull" MeshInstance3D) in livery l: topsides,
## sheer stripe, cove line, boot stripe and the name on the transom. Bottom and deck keep their
## colours. Cheap: only material colours and the label change.
static func paint(hull: MeshInstance3D, l: Livery) -> void:
	var cols: Array[Color] = [l.hull, l.sheer_stripe, l.cove_line, l.boot_stripe]
	for r in cols.size():
		(hull.mesh.surface_get_material(r) as StandardMaterial3D).albedo_color = cols[r]
	var label := hull.get_node_or_null(^"BoatName") as Label3D
	if label == null:
		return
	label.text = l.name
	label.visible = l.name != ""
	label.modulate = l.name_color
	# Shrink a long name to the transom's width.
	var w: float = label.font.get_string_size(l.name, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_PX).x
	var max_w: float = float(label.get_meta(&"max_w", 2.0))
	label.pixel_size = NAME_EM_M / NAME_FONT_PX
	if w * label.pixel_size > max_w and w > 0.0:
		label.pixel_size = max_w / w


## The region's colour from the livery (topsides and stripes; per hull) or the shared
## vertex-coloured material (bottom, deck).
static func _region_material(r: int) -> Material:
	if r >= BOTTOM_R:
		return hull_material()
	var m := StandardMaterial3D.new()
	m.roughness = 0.85
	m.albedo_color = DEFAULT_COLORS[r]
	return m


## The boat's name, flat on the transom between the cove line and the boot stripe, reading
## left to right from astern. sp, ss: the transom's port and starboard profile points.
static func _name_label(sp: Array[Vector3], ss: Array[Vector3]) -> Label3D:
	var label := Label3D.new()
	label.name = "BoatName"
	label.font = load(NAME_FONT) as Font
	label.font_size = NAME_FONT_PX
	label.pixel_size = NAME_EM_M / NAME_FONT_PX
	label.shaded = true
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	label.outline_size = 0
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var top: int = 3  # cove line bottom
	var bot: int = 4  # boot stripe top
	var a: Vector3 = (sp[top] + ss[top]) * 0.5
	var b: Vector3 = (sp[bot] + ss[bot]) * 0.5
	var c: Vector3 = (a + b) * 0.5
	var across: Vector3 = (ss[top] - sp[top]).normalized()
	var out: Vector3 = (b - a).cross(across).normalized()
	if out.z < 0.0:
		out = -out
	label.transform = Transform3D(Basis(across, out.cross(across), out), c + out * NAME_OFF_M)
	var w: float = minf(ss[top].x - sp[top].x, ss[bot].x - sp[bot].x)
	label.set_meta(&"max_w", w * NAME_WIDTH_SHARE)
	return label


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


## Deck edge, sheer stripe bottom, cove line top and bottom, boot stripe top and bottom, bilge,
## keel line for one section and side. The sheer stripe and cove line lie on the straight
## topsides between the deck edge and the boot stripe (#111 added them).
static func _profile(t: BoatType, u: float, side: float) -> Array[Vector3]:
	var s: PackedFloat32Array = _section(t, u)
	var half: float = maxf(s[1], 0.0)
	var f: float = s[4]
	var keel: float = s[3]
	var top: float = clampf(0.25, keel + 0.06, s[2] - 0.1)
	var bot: float = clampf(0.05, keel + 0.03, top - 0.02)
	var bilge: float = clampf(-0.2, keel + 0.015, bot - 0.02)
	var x_top: float = 0.96 - f
	var xs: Array[float] = [1.0, x_top, 0.92 - f * 1.5, 0.8 - f * 2.0, 0.0]
	if half < 0.001 and bilge - keel < 0.03:
		# On the stem line the bilge folds into the keel point (no sliver faces).
		bilge = keel
		xs[3] = 0.0
	var ys: Array[float] = [s[2], top, bot, bilge, keel]
	# Stripes on the topsides, scaled down where the freeboard is low.
	var free: float = s[2] - top
	var k_scale: float = minf(1.0, free * 0.6 / STRIPE_DEPTHS[STRIPE_DEPTHS.size() - 1])
	for j in range(STRIPE_DEPTHS.size() - 1, -1, -1):
		var y: float = s[2] - STRIPE_DEPTHS[j] * k_scale
		ys.insert(1, y)
		xs.insert(1, lerpf(1.0, x_top, (s[2] - y) / maxf(free, 1e-6)))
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
