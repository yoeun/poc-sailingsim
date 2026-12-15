class_name MarkPlacer
extends RefCounted
## Generates the navigation marks of each island type (#91); tools/bake_region.gd writes
## them into the region file (ids "<island>_<kind>_<n>", MarkData.generated), so the charts, the
## Learn lessons and auto-sail read marks from data. Deterministic: positions come from the
## island shapes (IslandShapes, seeded per island), never from the game seed.
## Red right returning: entering a pass or harbour from sea is returning, so red marks (even
## numbers) lie to starboard going in, green (odd) to port.
## - ATOLL: two lateral pairs at the outer and inner reef edges of the pass, 22 m either side of
##   its centreline; a safe-water buoy 250 m outside; a lighthouse on the northern motu
##   (IslandData.lighthouse) or else an isolated-danger mark 30 m off the reef's most exposed
##   point; 9 mooring balls on a 40 m grid in the lagoon nearest the pass; an anchorage marker at
##   each of its anchorages; 3 practice marks on a 200 m triangle (IslandData.practice_marks).
## - MARINA: the breakwater head lights; a red and a green buoy 150 m out, 30 m either side of
##   the entrance line; a safe-water buoy 400 m out.
## - HARBOR (with a dock): a red and a green buoy 100 m off the T-head, 20 m either side of the
##   approach line.
## - Channels (#67): every lateral pair belongs to a channel (MarkData.channel_id): the
##   atoll's pass "<island>_pass" (outer pair order 1, inner pair 2), the marina's
##   "<island>_entrance" and the T-dock's "<island>_approach" (one pair, order 1).
## - Day beacons (region-wide, day_beacons): a rock shallower than 2 m within 1 km of a harbour
##   approach line, clear of the shore.

const PASS_MARK_OFF_M: float = 22.0
const PASS_SAFE_OUT_M: float = 250.0
const DANGER_OUT_M: float = 30.0
const DANGER_PASS_CLEAR_M: float = 120.0  # the isolated danger stays this far (arc) off the pass
const MOORINGS_GRID: int = 3
const MOORING_STEP_M: float = 40.0
const PRACTICE_SIDE_M: float = 200.0
const PRACTICE_ROTATIONS: int = 72
const MARINA_CHANNEL_OUT_M: float = 150.0
const MARINA_CHANNEL_OFF_M: float = 30.0
const MARINA_SAFE_OUT_M: float = 400.0
const HARBOR_PAIR_OUT_M: float = 100.0
const HARBOR_PAIR_OFF_M: float = 20.0
const BEACON_LINE_M: float = 1852.0  # the approach line runs this far out from the harbour
const BEACON_REACH_M: float = 1000.0  # rocks within this of the approach line
const BEACON_MAX_DEPTH_M: float = 2.0  # below chart datum
const BEACON_SHORE_CLEAR_M: float = 30.0  # no land this close (a detached rock, not the shore)
const BEACON_SPACING_M: float = 300.0
const BEACON_STEP_M: float = 5.0
const BEACONS_PER_LINE: int = 3

const LIGHT_LATERAL_R: String = "Fl R 4s"
const LIGHT_LATERAL_G: String = "Fl G 4s"
const LIGHT_SAFE_WATER: String = "Mo(A) W 8s"
const LIGHT_LIGHTHOUSE: String = "Fl W 10s"
const LIGHT_DANGER: String = "Fl(2) W 5s"
const LIGHT_BREAKWATER_R: String = "Fl R 3s"
const LIGHT_BREAKWATER_G: String = "Fl G 3s"


## The marks island `island` makes in `region` (empty for types without marks).
static func marks_for(island: IslandData, region: RegionData) -> Array[MarkData]:
	var out: Array[MarkData] = []
	var s: IslandShapes.Shape = IslandShapes.shape(island)
	match island.type:
		IslandData.Type.ATOLL:
			_atoll(out, s as IslandShapes.AtollShape, region)
		IslandData.Type.MARINA:
			_marina(out, s as IslandShapes.MarinaShape)
		IslandData.Type.HARBOR:
			if s.dock_builder() != null:
				var hc: Vector3 = s.world * s.dock_builder().head_center
				_pair(
					out,
					island.id,
					Vector2(hc.x, hc.z),
					s.dock_heading_deg(),
					HARBOR_PAIR_OUT_M,
					HARBOR_PAIR_OFF_M,
					channel_id(island.id, &"approach")
				)
	return out


## Issue #17: the route buoys of `region` (RegionData.route_buoys; RouteMarks): the weather
## buoy and the float strings on its main routes. Seabed must hold the region's images.
static func route_marks(region: RegionData) -> Array[MarkData]:
	return RouteMarks.new().marks(region)


## Issue #67: "<island>_<suffix>" (suffix pass, entrance or approach).
static func channel_id(island: StringName, suffix: StringName) -> StringName:
	return StringName("%s_%s" % [island, suffix])


## Issue #91: only atolls flagged in the region data get the lighthouse (and its keeper's hut).
static func atoll_has_lighthouse(d: IslandData) -> bool:
	return d.lighthouse


## Starboard (unit, world x, z) for a boat heading along unit `fwd` (world x, z).
static func starboard(fwd: Vector2) -> Vector2:
	return Vector2(-fwd.y, fwd.x)


static func _mark(
	out: Array[MarkData],
	island: StringName,
	kind: MarkData.Kind,
	p: Vector2,
	label: String,
	light: String
) -> MarkData:
	var n: int = 1
	var prefix: String = "%s_%s_" % [island, String(MarkData.Kind.keys()[kind]).to_lower()]
	for m: MarkData in out:
		if String(m.id).begins_with(prefix):
			n += 1
	var m := MarkData.new()
	m.id = StringName(prefix + str(n))
	m.kind = kind
	m.position = p
	m.label = label
	m.light = light
	m.generated = true
	out.append(m)
	return m


## A lateral pair `out_m` out from `centre` along compass heading `out_deg` (sea-ward), `off_m`
## either side: red "2" to starboard and green "1" to port for a boat coming in.
static func _pair(
	out: Array[MarkData],
	island: StringName,
	centre: Vector2,
	out_deg: float,
	out_m: float,
	off_m: float,
	channel: StringName
) -> void:
	var a: float = deg_to_rad(out_deg)
	var o := Vector2(sin(a), -cos(a))
	var c: Vector2 = centre + o * out_m
	var stb: Vector2 = starboard(-o)
	var r: MarkData = _mark(
		out, island, MarkData.Kind.RED_NUN, c + stb * off_m, "2", LIGHT_LATERAL_R
	)
	var g: MarkData = _mark(
		out, island, MarkData.Kind.GREEN_CAN, c - stb * off_m, "1", LIGHT_LATERAL_G
	)
	_in_channel(r, channel, 1)
	_in_channel(g, channel, 1)


static func _in_channel(m: MarkData, channel: StringName, order: int) -> void:
	m.channel_id = channel
	m.channel_order = order


static func _w(s: IslandShapes.Shape, l: Vector2) -> Vector2:
	var w: Vector3 = s.world * Vector3(l.x, 0.0, l.y)
	return Vector2(w.x, w.z)


static func _atoll(out: Array[MarkData], s: IslandShapes.AtollShape, region: RegionData) -> void:
	var id: StringName = s.data.id
	var side: Vector2 = s.side_dir()  # port entering (local)
	var rr: float = s.radius_at(s.pass_phi)
	var labels: Array[Array] = [["2", "1"], ["4", "3"]]
	var edges: Array[float] = [s.REEF_OUT, -s.REEF_IN]  # the outer reef edge first
	for k: int in 2:
		var c: Vector2 = s.pass_dir * (rr + edges[k])
		var red: Vector2 = _w(s, c - side * PASS_MARK_OFF_M)
		var green: Vector2 = _w(s, c + side * PASS_MARK_OFF_M)
		var rm: MarkData = _mark(out, id, MarkData.Kind.RED_NUN, red, labels[k][0], LIGHT_LATERAL_R)
		var gm: MarkData = _mark(
			out, id, MarkData.Kind.GREEN_CAN, green, labels[k][1], LIGHT_LATERAL_G
		)
		_in_channel(rm, channel_id(id, &"pass"), k + 1)
		_in_channel(gm, channel_id(id, &"pass"), k + 1)
	var safe: Vector2 = _w(s, s.pass_dir * (rr + PASS_SAFE_OUT_M))
	_mark(out, id, MarkData.Kind.SAFE_WATER, safe, "", LIGHT_SAFE_WATER)
	if s.data.lighthouse:
		var lh: Vector2 = _w(s, s.lighthouse_local())
		_mark(out, id, MarkData.Kind.LIGHTHOUSE, lh, s.data.display_name, LIGHT_LIGHTHOUSE)
	else:
		var p: Vector2 = _exposed_point(s, region)
		_mark(out, id, MarkData.Kind.ISOLATED_DANGER, _w(s, p), "", LIGHT_DANGER)
	var mf: Vector2 = s.mooring_field_local()
	var n: int = 0
	var half: float = (MOORINGS_GRID - 1) * 0.5
	for i: int in MOORINGS_GRID:
		for j: int in MOORINGS_GRID:
			n += 1
			var l: Vector2 = (
				mf + s.pass_dir * (i - half) * MOORING_STEP_M + side * (j - half) * MOORING_STEP_M
			)
			_mark(out, id, MarkData.Kind.MOORING, _w(s, l), str(n), "")
	for aid: StringName in s.data.anchorage_ids:
		var an: AnchorageData = region.anchorage(aid) if region != null else null
		if an != null:
			_mark(out, id, MarkData.Kind.ANCHORAGE, an.position, an.display_name, "")
	if s.data.practice_marks:
		var k: int = 0
		for l: Vector2 in practice_triangle(s):
			k += 1
			_mark(out, id, MarkData.Kind.PRACTICE, _w(s, l), str(k), "")


## The ring's most exposed point (facing the region's prevailing wind, kept clear of the pass),
## DANGER_OUT_M outside the reef's ocean edge (local).
static func _exposed_point(s: IslandShapes.AtollShape, region: RegionData) -> Vector2:
	var from_deg: float = region.prevailing_from_deg if region != null else 75.0
	var a: float = deg_to_rad(from_deg)
	var wd: Vector3 = s.world.basis.inverse() * Vector3(sin(a), 0.0, -cos(a))
	var th: float = atan2(wd.z, wd.x)
	var arc: float = s.pass_arc(th)
	if absf(arc) < DANGER_PASS_CLEAR_M:
		var sgn: float = 1.0 if arc >= 0.0 else -1.0
		th = s.pass_phi + sgn * DANGER_PASS_CLEAR_M / s.radius_at(th)
	return s.ring_point(th, s.REEF_OUT + DANGER_OUT_M)


## Three practice marks (local) on an equilateral triangle of PRACTICE_SIDE_M round the
## practice area's centre, turned to stay as far as possible from the patch reefs.
static func practice_triangle(s: IslandShapes.AtollShape) -> Array[Vector2]:
	var c: Vector2 = s.practice_local()
	var r: float = PRACTICE_SIDE_M / sqrt(3.0)
	var best: Array[Vector2] = []
	var best_clear: float = -INF
	for k: int in PRACTICE_ROTATIONS:
		var rot: float = TAU / 3.0 * k / PRACTICE_ROTATIONS
		var pts: Array[Vector2] = []
		var clear: float = INF
		for v: int in 3:
			var ang: float = rot + TAU * v / 3.0
			var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * r
			pts.append(p)
			for pr: Vector3 in s.patches:
				clear = minf(clear, p.distance_to(Vector2(pr.x, pr.z)) - pr.y * 1.6)
		if clear > best_clear + 0.01:
			best_clear = clear
			best = pts
	return best


static func _marina(out: Array[MarkData], s: IslandShapes.MarinaShape) -> void:
	var id: StringName = s.data.id
	var o3: Vector3 = s.world.basis * s.out_dir
	var o := Vector2(o3.x, o3.z).normalized()
	var stb: Vector2 = starboard(-o)
	var ent: Vector2 = s.world_ab(s.ENTRANCE.x, s.ENTRANCE.y)
	for h: Vector2 in s.heads():
		var hp: Vector2 = s.world_ab(h.x, h.y)
		var red: bool = (hp - ent).dot(stb) > 0.0
		var light: String = LIGHT_BREAKWATER_R if red else LIGHT_BREAKWATER_G
		_mark(out, id, MarkData.Kind.BREAKWATER_LIGHT, hp, s.data.display_name, light)
	var heading: float = fposmod(rad_to_deg(atan2(o.x, -o.y)), 360.0)
	_pair(
		out,
		id,
		ent,
		heading,
		MARINA_CHANNEL_OUT_M,
		MARINA_CHANNEL_OFF_M,
		channel_id(id, &"entrance")
	)
	_mark(out, id, MarkData.Kind.SAFE_WATER, ent + o * MARINA_SAFE_OUT_M, "", LIGHT_SAFE_WATER)


## Harbour approach lines (world): Vector4(start x, start z, unit out x, unit out z), one per
## T-dock (from its head along its heading) and per marina (from its entrance, out to sea).
static func approach_lines(region: RegionData) -> Array[Vector4]:
	var out: Array[Vector4] = []
	for d: IslandData in region.islands:
		var s: IslandShapes.Shape = IslandShapes.shape(d)
		var ms: IslandShapes.MarinaShape = s as IslandShapes.MarinaShape
		if ms != null:
			var e: Vector2 = ms.world_ab(ms.ENTRANCE.x, ms.ENTRANCE.y)
			var o3: Vector3 = ms.world.basis * ms.out_dir
			out.append(Vector4(e.x, e.y, o3.x, o3.z))
		elif s.dock_builder() != null:
			var hc: Vector3 = s.world * s.dock_builder().head_center
			var a: float = deg_to_rad(s.dock_heading_deg())
			out.append(Vector4(hc.x, hc.z, sin(a), -cos(a)))
	return out


## Day beacons on rocks shallower than BEACON_MAX_DEPTH_M (below chart datum) within
## BEACON_REACH_M of a harbour approach line and at least BEACON_SHORE_CLEAR_M from land.
## depth_lat(p) -> float and bottom(p) -> Seabed.Bottom read the baked images (Seabed).
static func day_beacons(
	region: RegionData, depth_lat: Callable, bottom: Callable
) -> Array[MarkData]:
	var out: Array[MarkData] = []
	var placed: Array[Vector2] = []
	var lines: Array[Vector4] = approach_lines(region)
	var owners: Array[StringName] = _line_owners(region)
	for li: int in lines.size():
		var ln: Vector4 = lines[li]
		var a := Vector2(ln.x, ln.y)
		var o := Vector2(ln.z, ln.w)
		var across := Vector2(-o.y, o.x)
		var cands: Array[Vector3] = []  # x, z, distance to the line
		var t: float = 0.0
		while t <= BEACON_LINE_M:
			var k: float = -BEACON_REACH_M
			while k <= BEACON_REACH_M:
				var p: Vector2 = a + o * t + across * k
				if region.rect().has_point(p) and _is_beacon_rock(p, depth_lat, bottom):
					cands.append(Vector3(p.x, p.y, absf(k)))
				k += BEACON_STEP_M
			t += BEACON_STEP_M
		cands.sort_custom(func(x: Vector3, y: Vector3) -> bool: return x.z < y.z)
		var n: int = 0
		for cnd: Vector3 in cands:
			if n >= BEACONS_PER_LINE:
				break
			var p := Vector2(cnd.x, cnd.y)
			var ok: bool = true
			for q: Vector2 in placed:
				ok = ok and q.distance_to(p) >= BEACON_SPACING_M
			if not ok or not _clear_of_land(p, bottom):
				continue
			placed.append(p)
			_mark(out, owners[li], MarkData.Kind.DAY_BEACON, p, "", "")
			n += 1
	return out


static func _line_owners(region: RegionData) -> Array[StringName]:
	var out: Array[StringName] = []
	for d: IslandData in region.islands:
		var s: IslandShapes.Shape = IslandShapes.shape(d)
		if s is IslandShapes.MarinaShape or s.dock_builder() != null:
			out.append(d.id)
	return out


static func _is_beacon_rock(p: Vector2, depth_lat: Callable, bottom: Callable) -> bool:
	if int(bottom.call(p)) != Seabed.Bottom.ROCK:
		return false
	return float(depth_lat.call(p)) < BEACON_MAX_DEPTH_M


static func _clear_of_land(p: Vector2, bottom: Callable) -> bool:
	for k: int in 16:
		var a: float = TAU * k / 16.0
		for r: float in [BEACON_SHORE_CLEAR_M * 0.5, BEACON_SHORE_CLEAR_M]:
			if int(bottom.call(p + Vector2(cos(a), sin(a)) * r)) == Seabed.Bottom.LAND:
				return false
	return true
