class_name DockPath
extends RefCounted
## Docking and cast-off curves (ticket 23), in world x, z. Each curve is a Curve2D of cubic
## segments through its points: the ends leave and arrive along the given headings, interior
## points take the bisector of their two chords, and handles are 0.35 of the chord (at most
## DockingConfig.handle_m, 12 m). sample() turns a curve into points every 0.5 m.
##
## Single docks: straight to the berth when that keeps clearance_m off every contact shape and
## min_depth_m of water, otherwise through the zone's approach point. Marinas (MarinaShape
## layout, in its (a, b) frame): through the gate and the fairway to the berth.

const CONFIG_PATH := "res://data/docking_config.tres"
const HANDLE_SHARE: float = 0.35
const MIN_GAP_M: float = 4.0  # through points closer than this to the previous one are dropped
const SLIP_LANE_B: float = 20.0  # a slip's fairway lane runs this far off its walkway's centreline
const SLIP_TURN_M: float = 15.0  # the lane point this far (along a) before the slip
const ALONGSIDE_LEAD_M: float = 35.0  # quay berths: the curve lines up this far (along a) out
const ALONGSIDE_OFF_M: float = 4.0  # ... and this far off the berth line
const GATE_LEAD_M: float = 25.0  # outside the gap: line up on the entrance this far out
const EXIT_CLEAR_M: float = 16.0  # T-dock cast off: along the berth heading past the T-head
const EXIT_TURN_M: float = 10.0  # ... then out this far before curving to open water
const ASTERN_OUT_M: float = 6.0  # backing out of a slip: straight back this far ...
const ASTERN_SWING_M: float = 6.0  # ... then swinging the stern this far toward the town

static var _cfg: DockingConfig


static func cfg() -> DockingConfig:
	if _cfg == null:
		_cfg = load(CONFIG_PATH) as DockingConfig
		if _cfg == null:
			_cfg = DockingConfig.new()
	return _cfg


## From the boat (tangent to its heading) to the berth marker with the berth heading.
static func approach(
	from_pos: Vector2, from_psi: float, dock: DockData, berth: Transform3D
) -> Curve2D:
	var m: IslandShapes.MarinaShape = marina_of(dock)
	if m != null:
		var pts := PackedVector2Array([from_pos])
		pts.append_array(_marina_in(m, from_pos, berth))
		return _build(pts + _end(berth), from_psi, berth_heading(berth))
	var psi_b: float = berth_heading(berth)
	var tail: PackedVector2Array = _end(berth)
	var direct: Curve2D = _build(PackedVector2Array([from_pos]) + tail, from_psi, psi_b)
	if clearance(sample(direct)) >= cfg().clearance_m:
		return direct
	var ap: Vector2 = approach_point(dock)
	return _build(PackedVector2Array([from_pos, ap]) + tail, from_psi, psi_b)


## Cast off, ahead from the berth (after exit_astern() when there is one): out along the dock
## heading to a point exit_m off the T-head, ending with the bow to open water; marinas out
## through the gate to the entrance point along the entrance heading.
static func exit(dock: DockData, berth: Transform3D) -> Curve2D:
	var m: IslandShapes.MarinaShape = marina_of(dock)
	if m != null:
		return _marina_out(m, berth)
	var b := Vector2(berth.origin.x, berth.origin.z)
	var fwd: Vector2 = heading_vec(berth_heading(berth))
	var out: Vector2 = heading_vec(deg_to_rad(dock.heading_deg))
	var end: Vector2 = dock.position + out * cfg().exit_m
	var p1: Vector2 = b + fwd * EXIT_CLEAR_M
	var pts := PackedVector2Array([b, p1, p1 + out * EXIT_TURN_M, end])
	return _build(pts, berth_heading(berth), deg_to_rad(dock.heading_deg))


## Marina slips only: the stern-first part of a cast off (the bow faces the walkway). Followed
## astern: the boat's heading is the curve's tangent + PI. Empty for every other berth.
static func exit_astern(dock: DockData, berth: Transform3D) -> Curve2D:
	var m: IslandShapes.MarinaShape = marina_of(dock)
	if m == null or not _is_slip(m, berth):
		return Curve2D.new()
	var q: Vector2 = _ab(m, berth.origin)
	var sgn: float = _slip_sign(m, q)
	var lane: float = _walkway_b(m, q) + sgn * SLIP_LANE_B
	var pts := PackedVector2Array(
		[
			m.world_ab(q.x, q.y),
			m.world_ab(q.x, q.y + sgn * ASTERN_OUT_M),
			m.world_ab(q.x - ASTERN_SWING_M, lane),
		]
	)
	var back: float = wrapf(berth_heading(berth) + PI, 0.0, TAU)  # the way the boat moves
	return _build(pts, back, _dir_heading(m, -1.0, 0.0))


## A curve through marina fairway points, ending on `end` (berth marker, −Z = bow).
static func through_points(points: PackedVector2Array, end: Transform3D) -> Curve2D:
	if points.is_empty():
		return Curve2D.new()
	var start_psi: float = berth_heading(end)
	if points.size() >= 1:
		var nxt: Vector2 = points[1] if points.size() > 1 else Vector2(end.origin.x, end.origin.z)
		start_psi = bearing(points[0], nxt)
	return _build(points + _end(end), start_psi, berth_heading(end))


## A curve from a pose to a pose (mooring pickups).
static func to_pose(from_pos: Vector2, from_psi: float, to_pos: Vector2, to_psi: float) -> Curve2D:
	return _build(PackedVector2Array([from_pos, to_pos]), from_psi, to_psi)


## Points along the curve every sample_m (0.5 m), the first and last exactly at its ends.
static func sample(c: Curve2D) -> PackedVector2Array:
	var out := PackedVector2Array()
	if c == null or c.point_count < 2:
		return out
	c.bake_interval = cfg().sample_m * 0.5
	var length: float = c.get_baked_length()
	var n: int = maxi(1, ceili(length / cfg().sample_m))
	for i: int in n + 1:
		out.append(c.sample_baked(length * float(i) / float(n), true))
	return out


## Smallest distance (m) from any of the points to a contact shape (ticket 65), INF with none
## near; a point in water shallower than min_depth_m counts as 0.
static func clearance(points: PackedVector2Array) -> float:
	var best: float = INF
	var r: float = cfg().clearance_m + 4.0
	for p: Vector2 in points:
		if Seabed.has_region() and Seabed.depth(p) < cfg().min_depth_m:
			return 0.0
		for sh: ContactShape in ContactWorld.query(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)):
			best = minf(best, shape_distance(sh, p))
	return best


## Distance from p to a contact shape's outline (0 inside).
static func shape_distance(sh: ContactShape, p: Vector2) -> float:
	var d: Vector2 = p - sh.center
	if sh.kind == ContactShape.Kind.CIRCLE:
		return maxf(d.length() - sh.radius, 0.0)
	var lx: float = maxf(absf(d.dot(sh.axis_x)) - sh.half_extents.x, 0.0)
	var lz: float = maxf(absf(d.dot(sh.axis_z)) - sh.half_extents.y, 0.0)
	return Vector2(lx, lz).length()


## Nearest point of a contact shape's outline to p (p itself when inside).
static func shape_closest(sh: ContactShape, p: Vector2) -> Vector2:
	var d: Vector2 = p - sh.center
	if sh.kind == ContactShape.Kind.CIRCLE:
		return sh.center + d.limit_length(sh.radius)
	var lx: float = clampf(d.dot(sh.axis_x), -sh.half_extents.x, sh.half_extents.x)
	var lz: float = clampf(d.dot(sh.axis_z), -sh.half_extents.y, sh.half_extents.y)
	return sh.center + sh.axis_x * lx + sh.axis_z * lz


## Compass heading (rad) of a berth marker's bow (−Z).
static func berth_heading(t: Transform3D) -> float:
	var f: Vector3 = -t.basis.z
	return wrapf(atan2(f.x, -f.z), 0.0, TAU)


static func heading_vec(psi: float) -> Vector2:
	return Vector2(sin(psi), -cos(psi))


static func bearing(a: Vector2, b: Vector2) -> float:
	var d: Vector2 = b - a
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


## The dock's approach point (30 m off the T-head along its heading when the builder set none).
static func approach_point(dock: DockData) -> Vector2:
	if dock.approach_point != Vector2.ZERO:
		return dock.approach_point
	return dock.position + 30.0 * heading_vec(deg_to_rad(dock.heading_deg))


## The marina layout a dock belongs to (Port Calder, Port Harlow), or null for a T-dock.
static func marina_of(dock: DockData) -> IslandShapes.MarinaShape:
	if dock == null or dock.entrance_point == Vector2.INF or Seabed.region == null:
		return null
	var isl: IslandData = Seabed.region.island(dock.island_id)
	if isl == null or isl.type != IslandData.Type.MARINA:
		return null
	return IslandShapes.shape(isl) as IslandShapes.MarinaShape


## Marina frame helpers (MarinaShape (a, b): +a out to sea, +b along side_dir).
static func gate_center(m: IslandShapes.MarinaShape) -> Vector2:
	return m.world_ab(m.ENTRANCE.x, m.ENTRANCE.y)


static func ab_of(m: IslandShapes.MarinaShape, p: Vector2) -> Vector2:
	return m.ab(m.to_local(p))


## Inside the breakwater (the basin between the quay and the outer wall).
static func in_basin(m: IslandShapes.MarinaShape, p: Vector2) -> bool:
	var q: Vector2 = ab_of(m, p)
	var bw: Vector4 = m.BREAKWATER[0]
	return q.x > m.QUAY_A and q.x < m.ENTRANCE.x and absf(q.y) < absf(bw.y)


# --- internals ---


static func _end(berth: Transform3D) -> PackedVector2Array:
	return PackedVector2Array([Vector2(berth.origin.x, berth.origin.z)])


static func _ab(m: IslandShapes.MarinaShape, p: Vector3) -> Vector2:
	return ab_of(m, Vector2(p.x, p.z))


static func _dir_heading(m: IslandShapes.MarinaShape, da: float, db: float) -> float:
	var w: Vector3 = m.world.basis * m.dir_ab(da, db)
	return wrapf(atan2(w.x, -w.z), 0.0, TAU)


## Slips lie across the walkways (bow along ±b); quay and fuel berths lie along a.
static func _is_slip(m: IslandShapes.MarinaShape, berth: Transform3D) -> bool:
	var along_b: float = absf(angle_difference(berth_heading(berth), _dir_heading(m, 0.0, 1.0)))
	return along_b < PI / 4.0 or along_b > PI * 0.75


static func _walkway_b(m: IslandShapes.MarinaShape, q: Vector2) -> float:
	var best: float = m.WALKWAYS[0].x
	for w: Vector3 in m.WALKWAYS:
		if absf(q.y - w.x) < absf(q.y - best):
			best = w.x
	return best


## +1 when the slip lies on the +b side of its walkway.
static func _slip_sign(m: IslandShapes.MarinaShape, q: Vector2) -> float:
	return 1.0 if q.y >= _walkway_b(m, q) else -1.0


## Fairway points in (world) from the boat to just before the berth.
static func _marina_in(
	m: IslandShapes.MarinaShape, from_pos: Vector2, berth: Transform3D
) -> PackedVector2Array:
	var out := PackedVector2Array()
	var e: Vector2 = m.ENTRANCE
	var qb: Vector2 = ab_of(m, from_pos)
	if qb.x > e.x + GATE_LEAD_M + 5.0:
		out.append(m.world_ab(e.x + GATE_LEAD_M, e.y))
	if qb.x > e.x + MIN_GAP_M:
		out.append(m.world_ab(e.x, e.y))
	var q: Vector2 = _ab(m, berth.origin)
	if _is_slip(m, berth):
		var lane: float = _walkway_b(m, q) + _slip_sign(m, q) * SLIP_LANE_B
		var lane_in: float = maxf(m.WALKWAYS[0].z, m.WALKWAYS[1].z) + 16.0
		if qb.x > lane_in + 5.0:
			out.append(m.world_ab(lane_in, lane))
		out.append(m.world_ab(q.x + SLIP_TURN_M, lane))
	else:
		var away: float = -signf(q.y)  # quay and fuel berths: the basin lies toward b = 0
		out.append(m.world_ab(q.x + ALONGSIDE_LEAD_M, q.y + away * ALONGSIDE_OFF_M))
	return out


## Cast off out of the marina: slips from the lane the stern-first part ended in; quay and fuel
## berths ahead in a U-turn into the basin; then the gate and the entrance point.
static func _marina_out(m: IslandShapes.MarinaShape, berth: Transform3D) -> Curve2D:
	var e: Vector2 = m.ENTRANCE
	var q: Vector2 = _ab(m, berth.origin)
	var pts := PackedVector2Array()
	var start_psi: float = berth_heading(berth)
	if _is_slip(m, berth):
		var lane: float = _walkway_b(m, q) + _slip_sign(m, q) * SLIP_LANE_B
		pts.append(m.world_ab(q.x - ASTERN_SWING_M, lane))
		pts.append(m.world_ab(maxf(m.WALKWAYS[0].z, m.WALKWAYS[1].z) + 16.0, lane))
		start_psi = _dir_heading(m, 1.0, 0.0)
	else:
		var away: float = -signf(q.y)
		pts.append(Vector2(berth.origin.x, berth.origin.z))
		pts.append(m.world_ab(q.x - 6.0, q.y + away * 6.0))
		pts.append(m.world_ab(q.x, q.y + away * 16.0))
		pts.append(m.world_ab(q.x + 10.0, q.y + away * 18.0))
	pts.append(m.world_ab(e.x, e.y))
	pts.append(m.world_ab(e.x + m.ENTRANCE_OUT_M, e.y))
	return _build(pts, start_psi, _dir_heading(m, 1.0, 0.0))


## Cubic segments through pts; the first leaves along start_psi, the last arrives along end_psi.
static func _build(raw: PackedVector2Array, start_psi: float, end_psi: float) -> Curve2D:
	var c := Curve2D.new()
	var pts := PackedVector2Array()
	for i: int in raw.size():  # points closer than MIN_GAP_M would kink the curve
		var last: bool = i == raw.size() - 1
		if not pts.is_empty() and raw[i].distance_to(pts[pts.size() - 1]) < MIN_GAP_M:
			if not last:
				continue
			if pts.size() > 1:
				pts.remove_at(pts.size() - 1)
		pts.append(raw[i])
	var n: int = pts.size()
	if n < 2:
		return c
	var h_max: float = cfg().handle_m
	var tangents: Array[Vector2] = []
	for i: int in n:
		if i == 0:
			tangents.append(heading_vec(start_psi))
		elif i == n - 1:
			tangents.append(heading_vec(end_psi))
		else:
			var a: Vector2 = (pts[i] - pts[i - 1]).normalized()
			var b: Vector2 = (pts[i + 1] - pts[i]).normalized()
			var t: Vector2 = a + b
			tangents.append(t.normalized() if t.length_squared() > 1e-6 else b)
	for i: int in n:
		var h_in: float = 0.0
		var h_out: float = 0.0
		if i > 0:
			h_in = minf(h_max, pts[i].distance_to(pts[i - 1]) * HANDLE_SHARE)
		if i < n - 1:
			h_out = minf(h_max, pts[i].distance_to(pts[i + 1]) * HANDLE_SHARE)
		c.add_point(pts[i], -tangents[i] * h_in, tangents[i] * h_out)
	return c
