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
const DECK := Color(0.56, 0.545, 0.49)  # #6: warm grey, not blown out in full sun
const TEAK := Color(0.62, 0.45, 0.27)
const SPAR := Color(0.75, 0.76, 0.78)
const LEAD := Color(0.2, 0.2, 0.22)
const RIG := Color(0.15, 0.15, 0.15)
const DECK_SHADER := preload("res://shaders/deck.gdshader")  # #6: deck and teak
const WINDOW := Color(0.1, 0.13, 0.18)  # #6: portlights
const CABIN_TOP_SHARE: float = 0.82  # #6: the coachroof top's width share of its base
const CANVAS := Color(0.16, 0.22, 0.38)  # dodger and bimini cloth (#8)

## Issue #111: hull surfaces, one per colour region (livery: the first four).
const TOPSIDES_R: int = 0
const SHEER_R: int = 1
const COVE_R: int = 2
const BOOT_R: int = 3
const BOTTOM_R: int = 4
const DECK_R: int = 5
const DODGER_ALPHA: float = 0.45
const WELL_WALL_M: float = 0.04  # #6: the cockpit well's walls
const WELL_COAMING_M: float = 0.2  # ... and how far its side and forward walls stand above the deck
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
static var _deck_material: ShaderMaterial
static var _teak_material: ShaderMaterial


## Builds the boat under `root`; returns {"boom": Node3D pivot, "rudder": Node3D pivot, "mast":
## MeshInstance3D, "rigging": MeshInstance3D, "hull": MeshInstance3D} (#86's RigVisuals
## drops the mast; #111's paint() colours the hull), in the type's default livery.
## t: the boat type (null = the default).
static func build(root: Node3D, t: BoatType = null) -> Dictionary:
	if t == null:
		t = BoatTypes.default_type()
	var hull: MeshInstance3D = _hull(t)
	root.add_child(hull)
	var cabin_mi := MeshInstance3D.new()
	cabin_mi.name = "Coachroof"
	cabin_mi.mesh = _cabin_mesh(t)
	cabin_mi.position = t.cabin_pos
	root.add_child(cabin_mi)
	_add_cabin_detail(root, t)
	_add_canvas(root, t)
	_add_well(root, t)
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


## #6: the coachroof's details: the companionway (teak washboards in a dark frame in its aft
## face, and a sliding hatch on top).
static func _add_cabin_detail(root: Node3D, t: BoatType) -> void:
	var c: Vector3 = t.cabin_pos
	var sz: Vector3 = t.cabin_size
	var top: float = c.y + sz.y * 0.5
	var aft: float = c.z + sz.z * 0.5
	var parts: Array = []  # [size, colour, centre]
	var cw: float = minf(0.65, sz.x * 0.35)
	# The companionway: teak washboards (planked) in a dark frame.
	var frame := Vector3(0.0, top - sz.y * 0.43, aft + 0.004)
	parts.append([Vector3(cw + 0.08, sz.y * 0.85, 0.015), WINDOW, frame])
	var boards := BoxMesh.new()
	boards.size = Vector3(cw, sz.y * 0.75, 0.02)
	var boards_mi: MeshInstance3D = _instance(
		boards, TEAK, Vector3(0.0, top - sz.y * 0.45, aft + 0.008)
	)
	boards_mi.mesh.surface_set_material(0, teak_material())
	root.add_child(boards_mi)
	var hatch_l: float = minf(0.8, sz.z * 0.3)
	var hatch := Vector3(0.0, top + 0.025, aft - hatch_l * 0.5)
	parts.append([Vector3(cw + 0.12, 0.05, hatch_l), DECK.darkened(0.08), hatch])
	for p: Array in parts:
		var b := BoxMesh.new()
		b.size = p[0]
		root.add_child(_instance(b, p[1], p[2]))


## #6: the coachroof: its sides lean in (the top CABIN_TOP_SHARE of the base's width), its front
## is raked, and dark portlights run along both sides. Deck material (non-skid on top).
static func _cabin_mesh(t: BoatType) -> ArrayMesh:
	var sz: Vector3 = t.cabin_size
	var hw: float = sz.x * 0.5
	var tw: float = hw * CABIN_TOP_SHARE
	var y0: float = -sz.y * 0.5
	var y1: float = sz.y * 0.5
	var zf: float = -sz.z * 0.5
	var za: float = sz.z * 0.5
	var tf: float = zf + minf(0.45, sz.z * 0.15)  # the raked front's top edge
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tl := Vector3(-tw, y1, tf)
	var tr := Vector3(tw, y1, tf)
	var tla := Vector3(-tw, y1, za)
	var tra := Vector3(tw, y1, za)
	var bl := Vector3(-hw, y0, zf)
	var br := Vector3(hw, y0, zf)
	var bla := Vector3(-hw, y0, za)
	var bra := Vector3(hw, y0, za)
	_quad(st, tl, tr, tra, tla, DECK)  # top
	_quad(st, bl, br, tr, tl, DECK)  # front
	_quad(st, bla, tla, tra, bra, DECK)  # aft
	for side: Array in [[bl, bla, tla, tl, -1.0], [br, tr, tra, bra, 1.0]]:
		_quad(st, side[0], side[1], side[2], side[3], DECK)
		# A portlight band on the side: 45-75% up, 20-80% along, just off the face.
		var out := Vector3(float(side[4]) * 0.006, 0.0, 0.0)
		var lo: float = 0.45
		var hi: float = 0.75
		var f0: Vector3 = bl if side[4] < 0.0 else br
		var a0: Vector3 = bla if side[4] < 0.0 else bra
		var f1: Vector3 = tl if side[4] < 0.0 else tr
		var a1: Vector3 = tla if side[4] < 0.0 else tra
		var pts: Array[Vector3] = []
		for uv: Vector2 in [
			Vector2(0.25, lo), Vector2(0.8, lo), Vector2(0.8, hi), Vector2(0.25, hi)
		]:
			var bottom: Vector3 = f0.lerp(a0, uv.x)
			var upper: Vector3 = f1.lerp(a1, uv.x)
			pts.append(bottom.lerp(upper, uv.y) + out)
		_quad(st, pts[0], pts[1], pts[2], pts[3], WINDOW)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, deck_material())
	return mesh


## #6: the cockpit well's footprint in the deck: x = half width, y = forward end z, z = aft end z.
static func well_rect(t: BoatType) -> Vector3:
	return Vector3(
		t.cockpit_size.x * 0.5,
		t.cockpit_pos.z - t.cockpit_size.z * 0.5,
		t.cockpit_pos.z + t.cockpit_size.z * 0.5
	)


## #6: the cockpit sole, cockpit_depth_m below deck_y.
static func sole_y(t: BoatType) -> float:
	return t.deck_y - t.cockpit_depth_m


## Deck height on the centreline at z (linear between the stations).
static func deck_height_at(t: BoatType, z: float) -> float:
	var st: Array[Vector4] = t.stations
	for i in st.size() - 1:
		if z <= st[i + 1].x:
			return lerpf(
				st[i].z, st[i + 1].z, clampf(inverse_lerp(st[i].x, st[i + 1].x, z), 0.0, 1.0)
			)
	return st[st.size() - 1].z


## #6: the cockpit well: a teak sole sole_y(t) down, gelcoat walls round it that stand
## WELL_COAMING_M above the deck at the sides and the forward end (the coamings), flush at the
## aft end. The deck strips leave its footprint open (_deck_strip).
static func _add_well(root: Node3D, t: BoatType) -> void:
	var w: Vector3 = well_rect(t)
	var floor_y: float = sole_y(t)
	var length: float = w.z - w.y
	var mid_z: float = (w.y + w.z) * 0.5
	var sole := BoxMesh.new()
	sole.size = Vector3(w.x * 2.0 + 0.02, 0.06, length + 0.02)
	var sole_mi: MeshInstance3D = _instance(sole, TEAK, Vector3(0.0, floor_y - 0.03, mid_z))
	sole_mi.name = "CockpitSole"
	sole_mi.mesh.surface_set_material(0, teak_material())
	root.add_child(sole_mi)
	var deck_hi: float = maxf(deck_height_at(t, w.y), deck_height_at(t, w.z))
	var side_top: float = deck_hi + WELL_COAMING_M
	for sx: float in [-1.0, 1.0]:
		var side := BoxMesh.new()
		side.size = Vector3(WELL_WALL_M, side_top - floor_y, length + WELL_WALL_M * 2.0)
		var mi: MeshInstance3D = _instance(
			side,
			DECK,
			Vector3(sx * (w.x + WELL_WALL_M * 0.5 - 0.005), (side_top + floor_y) * 0.5, mid_z)
		)
		root.add_child(mi)
	var ends: Array = [
		[w.y - WELL_WALL_M * 0.5 + 0.005, side_top],
		[w.z + WELL_WALL_M * 0.5 - 0.005, deck_height_at(t, w.z) + 0.01],
	]
	for e: Array in ends:
		var top: float = e[1]
		var wall := BoxMesh.new()
		wall.size = Vector3(w.x * 2.0, top - floor_y, WELL_WALL_M)
		root.add_child(_instance(wall, DECK, Vector3(0.0, (top + floor_y) * 0.5, e[0])))


## z shares (0-1, ascending) at which a deck strip from za to zb crosses the well's ends.
static func _well_cuts(za: float, zb: float, w: Vector3) -> Array[float]:
	var out: Array[float] = []
	if absf(zb - za) < 1e-6:
		return out
	for z: float in [w.y, w.z]:
		var f: float = (z - za) / (zb - za)
		if f > 1e-4 and f < 1.0 - 1e-4:
			out.append(f)
	out.sort()
	return out


## A deck edge from port p to starboard s: [p, s], or [p, x = -hw, x = +hw, s] where the deck is
## wider than the well (#6: the deck's columns meet the well's sides there).
static func _deck_edge(p: Vector3, s: Vector3, hw: float) -> Array[Vector3]:
	var width: float = s.x - p.x
	if width * 0.5 <= hw + 0.01:
		return [p, s]
	return [p, p.lerp(s, 0.5 - hw / width), p.lerp(s, 0.5 + hw / width), s]


## A convex polygon as a triangle fan from its first point (its winding kept).
static func _fan(st: SurfaceTool, pts: Array[Vector3], color: Color) -> void:
	for i in range(1, pts.size() - 1):
		_tri(st, pts[0], pts[i], pts[i + 1], color)


## One deck strip between two sections (a: port pa / starboard sa, b: pb / sb), split at the
## well's ends (cuts) and in three columns where the deck is wider than the well; inside the well
## the middle column is the well itself: walls down to a floor WELL_DEPTH below, closed, so the
## hull stays one closed surface. The teak sole and benches are drawn over it.
static func _deck_strip(
	st: SurfaceTool,
	pa: Vector3,
	sa: Vector3,
	sb: Vector3,
	pb: Vector3,
	w: Vector3,
	cuts: Array[float],
	floor_y: float
) -> void:
	var fs: Array[float] = [0.0]
	fs.append_array(cuts)
	fs.append(1.0)
	for i in fs.size() - 1:
		var ea: Array[Vector3] = _deck_edge(pa.lerp(pb, fs[i]), sa.lerp(sb, fs[i]), w.x)
		var eb: Array[Vector3] = _deck_edge(pa.lerp(pb, fs[i + 1]), sa.lerp(sb, fs[i + 1]), w.x)
		if ea.size() != eb.size():
			var poly: Array[Vector3] = ea.duplicate()
			var back: Array[Vector3] = eb.duplicate()
			back.reverse()
			poly.append_array(back)
			_fan(st, poly, DECK)
			continue
		var zm: float = lerpf(pa.z, pb.z, (fs[i] + fs[i + 1]) * 0.5)
		var in_well: bool = ea.size() == 4 and zm > w.y and zm < w.z
		for c in ea.size() - 1:
			if in_well and c == 1:
				continue
			_quad(st, ea[c], ea[c + 1], eb[c + 1], eb[c], DECK)
		if not in_well:
			continue
		var ip0: Vector3 = ea[1]
		var is0: Vector3 = ea[2]
		var ip1: Vector3 = eb[1]
		var is1: Vector3 = eb[2]
		var fl: float = floor_y
		var ip0d := Vector3(ip0.x, fl, ip0.z)
		var is0d := Vector3(is0.x, fl, is0.z)
		var ip1d := Vector3(ip1.x, fl, ip1.z)
		var is1d := Vector3(is1.x, fl, is1.z)
		_quad(st, ip1, ip0, ip0d, ip1d, DECK)  # port wall
		_quad(st, is0, is1, is1d, is0d, DECK)  # starboard wall
		_quad(st, ip0d, is0d, is1d, ip1d, DECK)  # floor
		if absf(ip0.z - w.y) < 1e-4:
			_quad(st, ip0, is0, is0d, ip0d, DECK)  # forward wall
		if absf(ip1.z - w.z) < 1e-4:
			_quad(st, is1, ip1, ip1d, is1d, DECK)  # aft wall


## Issue #8: the dodger (a box over the companionway) and the bimini (a slab on four posts),
## where the type has them.
static func _add_canvas(root: Node3D, t: BoatType) -> void:
	if t.dodger_size != Vector3.ZERO:
		var dodger := BoxMesh.new()
		dodger.size = t.dodger_size
		var mi: MeshInstance3D = _instance(dodger, CANVAS, t.dodger_pos)
		mi.name = "Dodger"
		# #6: clear vinyl windows: the seated helmsman looks through it at the bow and the jib.
		var clear := StandardMaterial3D.new()
		clear.vertex_color_use_as_albedo = true
		clear.albedo_color = Color(1.0, 1.0, 1.0, DODGER_ALPHA)
		clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		clear.cull_mode = BaseMaterial3D.CULL_DISABLED
		clear.roughness = 0.3
		mi.mesh.surface_set_material(0, clear)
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
	var w: Vector3 = well_rect(t)
	for i in n:
		var pa: Array[Vector3] = _profile(t, float(i) / SUBDIV, -1.0)
		var sa: Array[Vector3] = _profile(t, float(i) / SUBDIV, 1.0)
		var pb: Array[Vector3] = _profile(t, float(i + 1) / SUBDIV, -1.0)
		var sb: Array[Vector3] = _profile(t, float(i + 1) / SUBDIV, 1.0)
		var cuts: Array[float] = _well_cuts(pa[0].z, pb[0].z, w)
		for k in BANDS.size():
			var st: SurfaceTool = sts[BANDS[k]]
			var c: Color = DEFAULT_COLORS[BANDS[k]]
			if k == 0 and not cuts.is_empty():
				# #6: the deck edge carries the well's cut points; keep the surface closed.
				var s_poly: Array[Vector3] = [sa[1], sb[1], sb[0]]
				var p_poly: Array[Vector3] = [pb[1], pa[1], pa[0]]
				for j in range(cuts.size() - 1, -1, -1):
					s_poly.append(sa[0].lerp(sb[0], cuts[j]))
				for f: float in cuts:
					p_poly.append(pa[0].lerp(pb[0], f))
				s_poly.append(sa[0])
				p_poly.append(pb[0])
				_fan(st, s_poly, c)
				_fan(st, p_poly, c)
				continue
			_quad(st, sa[k], sa[k + 1], sb[k + 1], sb[k], c)
			_quad(st, pa[k], pb[k], pb[k + 1], pa[k + 1], c)
		_deck_strip(sts[DECK_R], pa[0], sa[0], sb[0], pb[0], w, cuts, sole_y(t) - 0.04)
	# Transom.
	var sp: Array[Vector3] = _profile(t, float(stations.size() - 1), -1.0)
	var ss: Array[Vector3] = _profile(t, float(stations.size() - 1), 1.0)
	var last: int = BANDS.size() - 1
	for k in last:
		var c: Color = DEFAULT_COLORS[BANDS[k]]
		if k == 0:  # #6: the deck edge is split where the well's sides run aft
			var top: Array[Vector3] = _deck_edge(sp[0], ss[0], w.x)
			var poly: Array[Vector3] = [sp[1]]
			poly.append_array(top)
			poly.append(ss[1])
			_fan(sts[BANDS[k]], poly, c)
			continue
		_quad(sts[BANDS[k]], sp[k], ss[k], ss[k + 1], sp[k + 1], c)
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
	if r == DECK_R:
		return deck_material()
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


## Backstay and shrouds; the forestay is its own child "Forestay", so the telltale view (#6) can
## fade the rest and keep the forestay solid.
static func _rigging(t: BoatType) -> MeshInstance3D:
	var top := Vector3(0.0, t.mast_top_y, t.mast_z)
	var spreader := Vector3(0.0, t.mast_top_y * t.spreader_share, t.mast_z)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = RIG
	var mi: MeshInstance3D = _lines(
		[top, t.backstay_foot, spreader, t.chainplate, spreader, t.chainplate * Vector3(-1, 1, 1)],
		mat
	)
	mi.name = "Rigging"
	var fore: MeshInstance3D = _lines([t.jib_tack, top], mat)
	fore.name = "Forestay"
	mi.add_child(fore)
	return mi


static func _lines(pts: Array[Vector3], mat: Material) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for p in pts:
		im.surface_add_vertex(p)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = mat
	return mi


## The hull's own material: vertex colours, single sided (the hull is a closed surface).
static func hull_material() -> StandardMaterial3D:
	if _hull_material == null:
		_hull_material = StandardMaterial3D.new()
		_hull_material.vertex_color_use_as_albedo = true
		_hull_material.roughness = 0.85
	return _hull_material


## The deck and coachroof (#6): vertex colours with a non-skid pattern on the walking surfaces.
static func deck_material() -> ShaderMaterial:
	if _deck_material == null:
		_deck_material = ShaderMaterial.new()
		_deck_material.shader = DECK_SHADER
	return _deck_material


## Teak (#6): vertex colours with planks and dark caulking (cockpit sole and seats).
static func teak_material() -> ShaderMaterial:
	if _teak_material == null:
		_teak_material = ShaderMaterial.new()
		_teak_material.shader = DECK_SHADER
		_teak_material.set_shader_parameter(&"planks", true)
	return _teak_material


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
