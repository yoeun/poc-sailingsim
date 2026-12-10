class_name PartTags
extends RefCounted
## Boat parts for the K1 quiz (ticket 63): part id -> what glows on the display boat and where
## the picture's camera stands. A part is mesh nodes of the display boat (`nodes`: their meshes
## get a pulsing gold overlay), points (`points`: a glowing 0.25 m sphere each; the sail
## corners), lines (`lines`: glowing 4 cm polylines; the sail edges, stays, sheets) or areas
## (`polys`: a translucent gold fill with its outline; the sails, the sides, the cockpit) or
## see-through balls (`halos`: small fittings such as winches and cleats).
## build_boat() makes the display boat: the Sloop 32 model (HullMesh, the wheel, the cockpit
## detail, the sails set on starboard tack's leeward side) plus the deck gear the sailing model
## leaves out (spreaders, stanchions and lifelines, pulpits, cleats, vang, topping lift,
## traveler, companionway). Boat local space: starboard +X, up +Y, forward -Z, waterline y 0.
## Ticket 86: the display boat is the default boat type (the Sloop 32); the rig, deck and
## stations come from it, the label points below are the display model's.

const GOLD := Color("#e2b33c")
const PULSE_HZ: float = 1.0
const POINT_R: float = 0.125  # 0.25 m sphere
const LINE_R: float = 0.02  # 4 cm line
const HALO_R: float = 0.07  # the soft glow around a line
const HALO_BALL_R: float = 0.3  # the see-through glow around a small fitting
const BOOM_ANGLE: float = 0.3  # rad, boom to starboard (wind from port)
const JIB_ANGLE: float = 0.22
const GEAR := Color(0.78, 0.79, 0.8)
const DARK := Color(0.16, 0.17, 0.19)
const WIRE := Color(0.32, 0.33, 0.35)
const ROPE := Color(0.85, 0.83, 0.76)
const TUBE_R: float = 0.018
const STANCHION_Z: Array[float] = [-2.6, -1.2, 0.3, 1.8, 3.2]
const STANCHION_H: float = 0.62
const SPREADER_HALF: float = 0.85
const TRAVELLER_Z: float = 2.5
const TRAVELLER_Y: float = 1.3
const VANG_ALONG: float = 1.3
const MAST_FOOT := Vector3(0.0, 0.95, -0.82)
const BOW_CLEAT := Vector3(0.45, 1.14, -3.9)
const HATCH := Vector3(0.0, 1.1, 1.12)  # companionway, centre of the opening


## Every part id, in the K1 bank's order.
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: Variant in parts():
		out.append(StringName(k))
	return out


static func has(id: StringName) -> bool:
	return parts().has(id)


## Main sail corners and edges, jib corners (boat local) for the display boat's set sails.
static func sail_points() -> Dictionary:
	var t: BoatType = BoatTypes.default_type()
	var goose := Vector3(0.0, t.gooseneck_y(), t.mast_z)
	var bdir := Vector3(sin(BOOM_ANGLE), 0.0, cos(BOOM_ANGLE))
	var head: Vector3 = goose + Vector3.UP * t.physics.main_luff_m
	var tack: Vector3 = t.jib_tack
	var top: Vector3 = SailRig.bf(t.mast_x(), t.mast_top_y, 0.0)
	var jhead: Vector3 = tack + (top - tack).normalized() * t.jib_head_along
	var fdir := Vector3(sin(JIB_ANGLE), 0.0, cos(JIB_ANGLE))
	return {
		"tack": goose,
		"head": head,
		"head_aft": head + bdir * t.head_chord,
		"clew": goose + bdir * t.boom_length,
		"jib_tack": tack,
		"jib_head": jhead,
		"jib_clew": tack + fdir * t.jib_foot + Vector3.UP * t.jib_clew_rise,
		"masthead": top,
		"boom_dir": bdir,
	}


## part id -> { nodes?, points?, halos?, lines?, polys?, look: Vector3, eye: Vector3 }.
static func parts() -> Dictionary:
	var s: Dictionary = sail_points()
	var top: Vector3 = s["masthead"]
	var goose: Vector3 = s["tack"]
	var clew: Vector3 = s["clew"]
	var head: Vector3 = s["head"]
	var head_aft: Vector3 = s["head_aft"]
	var bdir: Vector3 = s["boom_dir"]
	var jt: Vector3 = s["jib_tack"]
	var jh: Vector3 = s["jib_head"]
	var jc: Vector3 = s["jib_clew"]
	var t: BoatType = BoatTypes.default_type()
	var dy: float = t.deck_y
	var spr: Vector3 = _spreader(t)
	var chainplate: Vector3 = t.chainplate
	var winch := Vector3(t.coaming_x + 0.1, CockpitDetail.coaming_top_y(t) + 0.1, -t.winch.x)
	var car := Vector3(0.0, TRAVELLER_Y, TRAVELLER_Z)
	var life_y: float = STANCHION_H
	var side_s: Array[Vector3] = _side(1.0)
	var side_p: Array[Vector3] = _side(-1.0)
	var mid: float = 0.5 * (head.y + goose.y)
	return {
		&"bow":
		{
			"lines":
			[
				[Vector3(0.62, 1.1, -4.2), Vector3(0.0, 1.22, -4.9), Vector3(-0.62, 1.1, -4.2)],
				[Vector3(0.0, 1.22, -4.9), Vector3(0.0, 0.1, -4.7)]
			],
			"look": Vector3(0.0, 0.9, -4.0),
			"eye": Vector3(6.5, 3.5, -10.0),
		},
		&"stern":
		{
			"lines":
			[
				[
					Vector3(1.55, 0.87, 3.3),
					Vector3(1.25, 0.95, 4.85),
					Vector3(-1.25, 0.95, 4.85),
					Vector3(-1.55, 0.87, 3.3)
				]
			],
			"look": Vector3(0.0, 0.9, 4.0),
			"eye": Vector3(6.5, 3.5, 10.5),
		},
		&"transom":
		{
			"polys":
			[
				[
					Vector3(-1.25, 0.95, 4.88),
					Vector3(1.25, 0.95, 4.88),
					Vector3(0.95, 0.1, 4.8),
					Vector3(0.0, -0.12, 4.76),
					Vector3(-0.95, 0.1, 4.8)
				]
			],
			"look": Vector3(0.0, 0.5, 4.8),
			"eye": Vector3(3.5, 2.5, 11.0),
		},
		&"hull":
		{"nodes": ["Hull"], "look": Vector3(0.0, 0.3, 0.0), "eye": Vector3(11.0, 3.0, 6.0)},
		&"port_side":
		{"polys": [side_p], "look": Vector3(-1.6, 0.5, 0.0), "eye": Vector3(-12.0, 3.0, -2.0)},
		&"starboard_side":
		{"polys": [side_s], "look": Vector3(1.6, 0.5, 0.0), "eye": Vector3(12.0, 3.0, -2.0)},
		&"keel":
		{"nodes": ["Keel", "Bulb"], "look": Vector3(0.0, -1.1, 0.0), "eye": Vector3(7.0, 0.2, 5.0)},
		&"rudder":
		{"nodes": ["Rudder"], "look": Vector3(0.0, -0.4, 4.4), "eye": Vector3(5.0, 0.6, 9.0)},
		&"wheel":
		{"nodes": ["Wheel"], "look": Vector3(0.0, 1.4, 3.3), "eye": Vector3(2.4, 3.0, 7.0)},
		&"cockpit":
		{
			"polys":
			[
				[
					Vector3(-0.85, dy + 0.1, 1.6),
					Vector3(0.85, dy + 0.1, 1.6),
					Vector3(0.85, dy + 0.1, 3.9),
					Vector3(-0.85, dy + 0.1, 3.9)
				]
			],
			"look": Vector3(0.0, 1.0, 2.7),
			"eye": Vector3(3.0, 5.0, 8.0),
		},
		&"companionway":
		{
			"polys":
			[
				[
					HATCH + Vector3(-0.32, -0.24, 0.02),
					HATCH + Vector3(0.32, -0.24, 0.02),
					HATCH + Vector3(0.32, 0.24, 0.02),
					HATCH + Vector3(-0.32, 0.24, 0.02)
				]
			],
			"look": HATCH,
			"eye": Vector3(1.6, 3.0, 5.6),
		},
		&"mast":
		{"nodes": ["Mast"], "look": Vector3(0.0, 7.0, -0.9), "eye": Vector3(15.0, 6.0, 6.0)},
		&"boom": {"nodes": ["Boom"], "look": goose + bdir * 2.0, "eye": Vector3(5.5, 4.2, 7.0)},
		&"spreaders": {"nodes": ["Spreaders"], "look": spr, "eye": Vector3(3.4, 10.8, 2.6)},
		&"shrouds":
		{
			"lines":
			[
				[top, spr + Vector3(SPREADER_HALF, 0, 0), chainplate],
				[top, spr - Vector3(SPREADER_HALF, 0, 0), _mx(chainplate)]
			],
			"look": Vector3(0.0, 7.0, -0.7),
			"eye": Vector3(11.0, 6.0, 6.0),
		},
		&"forestay":
		{"lines": [[jt, top]], "look": Vector3(0.0, 7.0, -2.9), "eye": Vector3(10.0, 6.0, -8.0)},
		&"backstay":
		{
			"lines": [[top, Vector3(0.0, 0.95, 4.8)]],
			"look": Vector3(0.0, 7.0, 2.0),
			"eye": Vector3(10.0, 6.0, 9.0),
		},
		&"boom_vang":
		{
			"lines": [[MAST_FOOT, goose + bdir * VANG_ALONG]],
			"look": Vector3(0.2, 1.7, -0.2),
			"eye": Vector3(4.6, 2.5, 1.9),
		},
		&"topping_lift":
		{
			"lines": [[top, clew]],
			"look": Vector3(0.6, 8.0, 1.0),
			"eye": Vector3(10.0, 8.0, 8.5),
		},
		&"traveler":
		{
			"lines": [[car - Vector3(0.8, 0, 0), car + Vector3(0.8, 0, 0)]],
			"look": car,
			"eye": Vector3(2.0, 3.2, 5.6),
		},
		&"mainsheet":
		{
			"lines": [[clew + Vector3.DOWN * 0.05, car]],
			"look": (clew + car) * 0.5,
			"eye": Vector3(3.2, 3.6, 6.6),
		},
		&"jib_sheet":
		{
			"lines": [[jc, winch]],
			"look": (jc + winch) * 0.5,
			"eye": Vector3(4.6, 3.6, 4.0),
		},
		&"winch": {"halos": [winch], "look": winch, "eye": Vector3(3.4, 2.7, 3.8)},
		&"cleat": {"halos": [BOW_CLEAT], "look": BOW_CLEAT, "eye": Vector3(2.4, 2.6, -1.6)},
		&"stanchion":
		{
			"lines":
			[
				[
					_stanchion_base(1.0, STANCHION_Z[2]),
					_stanchion_base(1.0, STANCHION_Z[2]) + Vector3.UP * STANCHION_H
				]
			],
			"look": _stanchion_base(1.0, STANCHION_Z[2]) + Vector3.UP * 0.3,
			"eye": Vector3(4.4, 2.0, 2.6),
		},
		&"lifeline":
		{
			"lines": [_lifeline(1.0, life_y)],
			"look": Vector3(1.6, 1.45, 0.0),
			"eye": Vector3(6.5, 3.2, 4.0),
		},
		&"bow_pulpit":
		{
			"lines": [_pulpit_line()],
			"look": Vector3(0.0, 1.5, -4.3),
			"eye": Vector3(3.0, 3.0, -7.6),
		},
		&"stern_rail":
		{
			"lines": [_stern_rail_line()],
			"look": Vector3(0.0, 1.5, 4.6),
			"eye": Vector3(3.0, 3.0, 8.0),
		},
		&"roller_furler":
		{"halos": [jt + Vector3.DOWN * 0.05], "look": jt, "eye": Vector3(2.0, 2.4, -7.0)},
		&"mainsail":
		{
			"polys": [[goose, head, head_aft, clew]],
			"look": Vector3(0.4, mid, 0.4),
			"eye": Vector3(-16.0, mid, 3.0),
		},
		&"jib":
		{
			"polys": [[jt, jh, jc]],
			"look": (jt + jh + jc) / 3.0,
			"eye": Vector3(14.0, 6.0, -4.0),
		},
		&"telltales":
		{
			"points": _telltales(jt, jh, jc),
			"look": jt.lerp(jh, 0.5) + (jc - jt) * 0.1,
			"eye": Vector3(9.5, 8.0, 2.0),
		},
		&"masthead_wind_indicator":
		{
			"halos": [top + Vector3.UP * 0.33],
			"look": top + Vector3.UP * 0.3,
			"eye": Vector3(3.0, 14.8, 3.0),
		},
		&"head": {"points": [head], "look": head, "eye": Vector3(-6.0, 11.5, 2.0)},
		&"tack": {"points": [goose], "look": goose, "eye": Vector3(-3.6, 3.4, 2.2)},
		&"clew": {"points": [clew], "look": clew, "eye": Vector3(-3.0, 4.0, 6.8)},
		&"luff":
		{
			"lines": [[goose, head]],
			"look": Vector3(0.0, mid, -0.9),
			"eye": Vector3(-15.0, mid, 2.0)
		},
		&"leech":
		{
			"lines": [[clew, head_aft]],
			"look": (clew + head_aft) * 0.5,
			"eye": Vector3(-15.0, mid, 3.0),
		},
		&"foot":
		{"lines": [[goose, clew]], "look": (goose + clew) * 0.5, "eye": Vector3(-5.5, 4.2, 4.0)},
	}


static func _mx(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, v.z)


## The spreaders' centre on the mast.
static func _spreader(t: BoatType) -> Vector3:
	return Vector3(0.0, t.mast_top_y * t.spreader_share, t.mast_z)


## Half beam and deck height of the hull at z (linear between the boat type's stations).
static func deck_at(z: float) -> Vector2:
	var st: Array[Vector4] = BoatTypes.default_type().stations
	for i: int in st.size() - 1:
		var a: Vector4 = st[i]
		var b: Vector4 = st[i + 1]
		if z >= a.x and z <= b.x:
			var f: float = (z - a.x) / (b.x - a.x)
			return Vector2(lerpf(a.y, b.y, f), lerpf(a.z, b.z, f))
	var e: Vector4 = st[0] if z < st[0].x else st[-1]
	return Vector2(e.y, e.z)


## The topsides of one side (s = 1 starboard, -1 port) from the sheer to just above the water.
static func _side(s: float) -> Array[Vector3]:
	var top: Array[Vector3] = []
	var low: Array[Vector3] = []
	for z: float in [-4.3, -3.3, -2.2, -0.9, 0.5, 1.9, 3.3, 4.75]:
		var d: Vector2 = deck_at(z)
		top.append(Vector3(s * (d.x + 0.03), d.y - 0.02, z))
		low.append(Vector3(s * (d.x * 0.93 + 0.03), 0.12, z))
	low.reverse()
	top.append_array(low)
	return top


static func _stanchion_base(s: float, z: float) -> Vector3:
	var d: Vector2 = deck_at(z)
	return Vector3(s * (d.x - 0.08), d.y, z)


static func _lifeline(s: float, h: float) -> Array[Vector3]:
	var out: Array[Vector3] = [Vector3(s * 0.5, 1.22 + 0.55, -4.0)]
	for z: float in STANCHION_Z:
		out.append(_stanchion_base(s, z) + Vector3.UP * h)
	out.append(Vector3(s * 1.2, 0.95 + 0.6, 4.4))
	return out


static func _pulpit_line() -> Array[Vector3]:
	return [
		Vector3(0.5, 1.12, -3.95),
		Vector3(0.5, 1.77, -4.0),
		Vector3(0.0, 1.8, -4.55),
		Vector3(-0.5, 1.77, -4.0),
		Vector3(-0.5, 1.12, -3.95),
	]


static func _stern_rail_line() -> Array[Vector3]:
	return [
		Vector3(1.25, 0.95, 4.55),
		Vector3(1.2, 1.55, 4.4),
		Vector3(-1.2, 1.55, 4.4),
		Vector3(-1.25, 0.95, 4.55),
	]


static func _telltales(jt: Vector3, jh: Vector3, jc: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for v: float in SailRig.TELLTALE_V:
		var l: Vector3 = jt.lerp(jh, v)
		var e: Vector3 = jc.lerp(jh, v)
		var aft: Vector3 = (e - l).normalized()
		out.append(l + aft * SailRig.TELLTALE_BEHIND)
	return out


# --- the display boat ---


## Builds the display boat under root (named nodes for `nodes` parts); returns root.
static func build_boat(root: Node3D) -> Node3D:
	var made: Dictionary = HullMesh.build(root)
	var names: Array[String] = ["Hull", "Cabin", "CockpitFloor", "Keel", "Bulb"]
	for i: int in names.size():
		root.get_child(i).name = names[i]
	var boom: Node3D = made["boom"]
	boom.rotation.y = BOOM_ANGLE
	var wheel := Wheel.new()
	wheel.name = "Wheel"
	root.add_child(wheel)
	var cockpit := CockpitDetail.new()
	cockpit.name = "CockpitDetail"
	cockpit.close_override = true
	root.add_child(cockpit)
	cockpit.visible = true
	_add_gear(root)
	var rig := SailRig.new()
	rig.name = "SailRig"
	rig.close_override = false
	rig.ready.connect(_set_sails.bind(rig), CONNECT_ONE_SHOT)
	root.add_child(rig)
	return root


## The sails drawn once, set for a close reach on starboard tack (wind from port).
static func _set_sails(rig: SailRig) -> void:
	var p := BoatPhysics.new(BoatTypes.default_type().physics)
	p.awa = deg_to_rad(-55.0)
	p.aws = 5.0
	p.main_aoa = deg_to_rad(12.0)
	p.jib_aoa = deg_to_rad(12.0)
	p.main_hoist = 1.0
	p.jib_furl = 1.0
	rig.update(p, null, BOOM_ANGLE, JIB_ANGLE)
	rig.set_process(false)


static func _add_gear(root: Node3D) -> void:
	var g := Node3D.new()
	g.name = "Gear"
	root.add_child(g)
	var s: Dictionary = sail_points()
	var top: Vector3 = s["masthead"]
	var goose: Vector3 = s["tack"]
	var bdir: Vector3 = s["boom_dir"]
	var t: BoatType = BoatTypes.default_type()
	var spr: Vector3 = _spreader(t)
	var spreaders := Node3D.new()
	spreaders.name = "Spreaders"
	root.add_child(spreaders)
	_tube(
		spreaders,
		spr + Vector3(-SPREADER_HALF, 0, 0),
		spr + Vector3(SPREADER_HALF, 0, 0),
		0.04,
		GEAR
	)
	for sd: float in [1.0, -1.0]:
		var tip: Vector3 = spr + Vector3(sd * SPREADER_HALF, 0, 0)
		var plate := Vector3(sd * t.chainplate.x, t.chainplate.y, t.chainplate.z)
		_tube(g, top, tip, 0.012, WIRE)
		_tube(g, tip, plate, 0.012, WIRE)
		var pts: Array[Vector3] = _lifeline(sd, STANCHION_H)
		for z: float in STANCHION_Z:
			var b: Vector3 = _stanchion_base(sd, z)
			_tube(g, b, b + Vector3.UP * STANCHION_H, TUBE_R, GEAR)
		for i: int in pts.size() - 1:
			_tube(g, pts[i], pts[i + 1], 0.008, WIRE)
	_tube(g, s["jib_tack"], top, 0.012, WIRE)
	_tube(g, top, Vector3(0.0, 0.95, 4.8), 0.012, WIRE)
	var pl: Array[Vector3] = _pulpit_line()
	for i: int in pl.size() - 1:
		_tube(g, pl[i], pl[i + 1], TUBE_R, GEAR)
	var sr: Array[Vector3] = _stern_rail_line()
	for i: int in sr.size() - 1:
		_tube(g, sr[i], sr[i + 1], TUBE_R, GEAR)
	_tube(g, MAST_FOOT, goose + bdir * VANG_ALONG, 0.035, DARK)
	_tube(g, top, s["clew"], 0.006, ROPE)
	var car := Vector3(0.0, TRAVELLER_Y, TRAVELLER_Z)
	_tube(g, car - Vector3(0.85, 0, 0), car + Vector3(0.85, 0, 0), 0.03, DARK)
	var block := BoxMesh.new()
	block.size = Vector3(0.14, 0.08, 0.1)
	g.add_child(HullMesh.flat(block, GEAR, car + Vector3.UP * 0.04))
	for p: Vector3 in [
		BOW_CLEAT, _mx(BOW_CLEAT), Vector3(1.15, 0.98, 4.2), Vector3(-1.15, 0.98, 4.2)
	]:
		_cleat(g, p)
	var hatch := BoxMesh.new()
	hatch.size = Vector3(0.62, 0.46, 0.04)
	g.add_child(HullMesh.flat(hatch, DARK, HATCH))
	var slide := BoxMesh.new()
	slide.size = Vector3(0.7, 0.06, 0.6)
	g.add_child(HullMesh.flat(slide, HullMesh.DECK, Vector3(0.0, 1.38, 0.85)))


static func _cleat(parent: Node3D, at: Vector3) -> void:
	var base := BoxMesh.new()
	base.size = Vector3(0.06, 0.06, 0.08)
	parent.add_child(HullMesh.flat(base, GEAR, at + Vector3.UP * 0.03))
	var horn := BoxMesh.new()
	horn.size = Vector3(0.05, 0.035, 0.26)
	parent.add_child(HullMesh.flat(horn, GEAR, at + Vector3.UP * 0.075))


static func _tube(parent: Node3D, a: Vector3, b: Vector3, r: float, col: Color) -> MeshInstance3D:
	var len: float = a.distance_to(b)
	if len < 1e-3:
		return null
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = len
	c.radial_segments = 6
	c.rings = 1
	var mi: MeshInstance3D = HullMesh.flat(c, col, (a + b) * 0.5)
	mi.basis = _basis_along((b - a) / len)
	parent.add_child(mi)
	return mi


static func _basis_along(up: Vector3) -> Basis:
	var side: Vector3 = (
		up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	)
	return Basis(side, up, side.cross(up))


# --- highlighting ---


## Makes part `id` glow on a display boat built by build_boat; returns the Glow node (its
## pulse runs on real frames, so it pulses while the clocks are stopped under the quiz card).
static func highlight(boat: Node3D, id: StringName) -> Glow:
	var e: Dictionary = parts().get(id, {})
	var glow := Glow.new()
	glow.name = "Glow"
	boat.add_child(glow)
	for n: String in e.get("nodes", []):
		var node: Node = boat.find_child(n, true, false)
		if node != null:
			glow.overlay(node)
	for p: Vector3 in e.get("points", []):
		glow.sphere(p)
	for p: Vector3 in e.get("halos", []):
		glow.halo(p)
	for l: Array in e.get("lines", []):
		glow.polyline(l)
	for poly: Array in e.get("polys", []):
		glow.area(poly)
	return glow


## Gold, pulsing 1 Hz between dim and bright, drawn over the boat.
class Glow:
	extends Node3D

	var on_top := StandardMaterial3D.new()
	var fill := StandardMaterial3D.new()
	var over := StandardMaterial3D.new()
	var t: float = 0.0

	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		for m: StandardMaterial3D in [on_top, fill, over]:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = PartTags.GOLD
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		on_top.no_depth_test = true
		on_top.render_priority = 10
		fill.no_depth_test = true
		fill.render_priority = 9
		_pulse()

	func _process(delta: float) -> void:
		t = fmod(t + delta, 1000.0)
		_pulse()

	## 0..1 at 1 Hz.
	func level() -> float:
		return 0.5 + 0.5 * sin(TAU * PartTags.PULSE_HZ * t)

	func _pulse() -> void:
		var k: float = level()
		on_top.albedo_color = Color(PartTags.GOLD.lightened(0.25 * k), lerpf(0.75, 1.0, k))
		fill.albedo_color = Color(PartTags.GOLD, lerpf(0.25, 0.5, k))
		over.albedo_color = Color(PartTags.GOLD.lightened(0.2 * k), lerpf(0.45, 0.85, k))

	func overlay(node: Node) -> void:
		if node is MeshInstance3D:
			(node as MeshInstance3D).material_overlay = over
		for c: Node in node.get_children():
			overlay(c)

	func sphere(p: Vector3) -> void:
		var m := SphereMesh.new()
		m.radius = PartTags.POINT_R
		m.height = PartTags.POINT_R * 2.0
		m.radial_segments = 12
		m.rings = 6
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.position = p
		mi.material_override = on_top
		add_child(mi)

	## A see-through glowing ball around a small fitting (winch, cleat, drum, wind indicator).
	func halo(p: Vector3) -> void:
		var m := SphereMesh.new()
		m.radius = PartTags.HALO_BALL_R
		m.height = PartTags.HALO_BALL_R * 2.0
		m.radial_segments = 16
		m.rings = 8
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.position = p
		mi.material_override = fill
		add_child(mi)

	func polyline(pts: Array) -> void:
		for i: int in pts.size() - 1:
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var len: float = a.distance_to(b)
			if len < 1e-3:
				continue
			var c := CylinderMesh.new()
			c.top_radius = PartTags.LINE_R
			c.bottom_radius = PartTags.LINE_R
			c.height = len
			c.radial_segments = 6
			c.rings = 1
			var mi := MeshInstance3D.new()
			mi.mesh = c
			mi.position = (a + b) * 0.5
			mi.basis = PartTags._basis_along((b - a) / len)
			mi.material_override = on_top
			add_child(mi)
			var h := CylinderMesh.new()
			h.top_radius = PartTags.HALO_R
			h.bottom_radius = PartTags.HALO_R
			h.height = len
			h.radial_segments = 8
			h.rings = 1
			var hi := MeshInstance3D.new()
			hi.mesh = h
			hi.transform = mi.transform
			hi.material_override = fill
			add_child(hi)

	func area(pts: Array) -> void:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var c: Vector3 = Vector3.ZERO
		for p: Vector3 in pts:
			c += p
		c /= float(pts.size())
		for i: int in pts.size():
			st.add_vertex(c)
			st.add_vertex(pts[i])
			st.add_vertex(pts[(i + 1) % pts.size()])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = fill
		add_child(mi)
		var loop: Array = pts.duplicate()
		loop.append(pts[0])
		polyline(loop)
