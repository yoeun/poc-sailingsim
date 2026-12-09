class_name Channels
extends RefCounted
## Marked channels (ticket 37): the lateral marks (red nuns, green cans) of the loaded region
## grouped by MarkData.channel_id and sorted by channel_order (1 = the seaward pair). Red right
## returning (IALA region B): returning = moving toward higher order (from sea toward the
## harbour or lagoon); a red mark is kept to starboard when returning and to port when leaving,
## green the opposite. Safe-water, isolated-danger and every other mark kind are not lateral.
## Also the auto-sail route through a channel (route_via): a leg that would cross a channel's
## gates goes in on the centreline instead.

const LEAD_M: float = 60.0  # auto-sail's lead-in and lead-out points, this far off the end gates
const GATE_EXTEND_M: float = 60.0  # a leg crossing a gate this far outside its marks is rerouted

static var _region: RegionData = null
static var _count: int = -1
static var _by_id: Dictionary = {}  # channel id -> Array[MarkData], sorted by channel_order


static func is_lateral(m: MarkData) -> bool:
	return (
		m != null
		and m.channel_id != &""
		and (m.kind == MarkData.Kind.RED_NUN or m.kind == MarkData.Kind.GREEN_CAN)
	)


## The channel ids of the loaded region (Seabed.region), sorted.
static func ids() -> Array[StringName]:
	_refresh()
	var out: Array[StringName] = []
	for k: StringName in _by_id:
		out.append(k)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## The lateral marks of channel id, sorted by channel_order (empty for an unknown id).
static func channel_marks(id: StringName) -> Array[MarkData]:
	_refresh()
	var out: Array[MarkData] = []
	if _by_id.has(id):
		out.assign(_by_id[id])
	return out


## Every lateral mark of the loaded region.
static func lateral_marks() -> Array[MarkData]:
	_refresh()
	var out: Array[MarkData] = []
	for k: StringName in _by_id:
		out.append_array(_by_id[k] as Array)
	return out


## +1 = keep the mark to starboard, −1 = to port; 0 for a mark that is not lateral.
static func correct_side(mark: MarkData, returning: bool) -> int:
	if mark == null:
		return 0
	match mark.kind:
		MarkData.Kind.RED_NUN:
			return 1 if returning else -1
		MarkData.Kind.GREEN_CAN:
			return -1 if returning else 1
	return 0


## +1 if the mark is on the boat's starboard side (heading: radians, 0 = north, clockwise).
static func pass_side(mark_pos: Vector2, boat_pos: Vector2, boat_heading: float) -> int:
	var fwd := Vector2(sin(boat_heading), -cos(boat_heading))
	var stb := Vector2(-fwd.y, fwd.x)
	return 1 if (mark_pos - boat_pos).dot(stb) > 0.0 else -1


## The channel's returning direction (unit) at the mark's order: along the channel line from
## order n to n + 1 (the last pair: from n − 1 to n); a one-pair channel: across its gate, with
## the red mark to starboard. ZERO when it cannot be told.
static func inward(mark: MarkData) -> Vector2:
	var g: Array[Dictionary] = gates(mark.channel_id)
	for i: int in g.size():
		if int(g[i]["order"]) == mark.channel_order:
			return g[i]["inward"]
	return Vector2.ZERO


## The channel's gates, seaward first: { order, centre, inward (unit), across (unit, green to
## red), half (half the gate's width, m) }. A gate with one mark has its centre on the mark.
static func gates(id: StringName) -> Array[Dictionary]:
	var marks: Array[MarkData] = channel_marks(id)
	var out: Array[Dictionary] = []
	var i: int = 0
	while i < marks.size():
		var order: int = marks[i].channel_order
		var red := Vector2.INF
		var green := Vector2.INF
		var sum := Vector2.ZERO
		var n: int = 0
		while i < marks.size() and marks[i].channel_order == order:
			if marks[i].kind == MarkData.Kind.RED_NUN:
				red = marks[i].position
			else:
				green = marks[i].position
			sum += marks[i].position
			n += 1
			i += 1
		var across := Vector2.ZERO
		var half: float = 0.0
		if red != Vector2.INF and green != Vector2.INF:
			across = (red - green).normalized()
			half = red.distance_to(green) * 0.5
		out.append({"order": order, "centre": sum / n, "across": across, "half": half})
	for k: int in out.size():
		var dir := Vector2.ZERO
		if k + 1 < out.size():
			dir = (out[k + 1]["centre"] as Vector2) - (out[k]["centre"] as Vector2)
		elif k > 0:
			dir = (out[k]["centre"] as Vector2) - (out[k - 1]["centre"] as Vector2)
		else:
			var a: Vector2 = out[k]["across"]
			dir = Vector2(a.y, -a.x)  # starboard of this direction is `across` (red)
		out[k]["inward"] = dir.normalized()
		if (out[k]["across"] as Vector2) == Vector2.ZERO:
			var d: Vector2 = out[k]["inward"]
			out[k]["across"] = Vector2(-d.y, d.x)
	return out


## Auto-sail's waypoints for the leg from -> to (ticket 37): when the leg would cross a
## channel's gates (each extended GATE_EXTEND_M past its marks), it goes through them on the
## centreline instead: a lead-in point LEAD_M before the first gate (unless the boat is already
## past it), each gate's centre in the direction of travel, and a lead-out point LEAD_M past
## the last (unless the destination is nearer). Empty when no channel is in the way.
static func route_via(from: Vector2, to: Vector2) -> Array[Vector2]:
	var legs: Array[Array] = []  # [t along the leg, Array[Vector2]]
	for id: StringName in ids():
		var g: Array[Dictionary] = gates(id)
		if not _crosses(g, from, to):
			continue
		var pts: Array[Vector2] = _through(g, from, to)
		if pts.is_empty():
			continue
		var d: Vector2 = to - from
		var t: float = (pts[0] - from).dot(d) / maxf(d.length_squared(), 1e-6)
		legs.append([t, pts])
	legs.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out: Array[Vector2] = []
	for l: Array in legs:
		out.append_array(l[1] as Array)
	return out


static func _crosses(g: Array[Dictionary], from: Vector2, to: Vector2) -> bool:
	for e: Dictionary in g:
		var c: Vector2 = e["centre"]
		var a: Vector2 = e["across"]
		var r: float = float(e["half"]) + GATE_EXTEND_M
		if Geometry2D.segment_intersects_segment(from, to, c - a * r, c + a * r) != null:
			return true
	return false


## The gates the leg crosses from their outer to their inner side (or back), in order of
## travel, with the lead-in and lead-out points.
static func _through(g: Array[Dictionary], from: Vector2, to: Vector2) -> Array[Vector2]:
	var mid: Dictionary = g[g.size() / 2]
	var returning: bool = (to - from).dot(mid["inward"] as Vector2) >= 0.0
	var seq: Array[Dictionary] = g.duplicate()
	if not returning:
		seq.reverse()
	var picked: Array[Dictionary] = []
	for e: Dictionary in seq:
		var c: Vector2 = e["centre"]
		var dir: Vector2 = (e["inward"] as Vector2) * (1.0 if returning else -1.0)
		if (from - c).dot(dir) < 0.0 and (to - c).dot(dir) > 0.0:
			picked.append(e)
	var out: Array[Vector2] = []
	if picked.is_empty():
		return out
	var first: Dictionary = picked[0]
	var last: Dictionary = picked[picked.size() - 1]
	var d0: Vector2 = (first["inward"] as Vector2) * (1.0 if returning else -1.0)
	var d1: Vector2 = (last["inward"] as Vector2) * (1.0 if returning else -1.0)
	var lead_in: Vector2 = (first["centre"] as Vector2) - d0 * LEAD_M
	if (from - lead_in).dot(d0) < 0.0:
		out.append(lead_in)
	for e: Dictionary in picked:
		out.append(e["centre"])
	var lead_out: Vector2 = (last["centre"] as Vector2) + d1 * LEAD_M
	if (to - lead_out).dot(d1) > 0.0:
		out.append(lead_out)
	return out


static func _refresh() -> void:
	var r: RegionData = Seabed.region
	var n: int = r.marks.size() if r != null else -1
	if r == _region and n == _count:
		return
	_region = r
	_count = n
	_by_id.clear()
	if r == null:
		return
	for m: MarkData in r.marks:
		if not is_lateral(m):
			continue
		if not _by_id.has(m.channel_id):
			_by_id[m.channel_id] = [] as Array[MarkData]
		(_by_id[m.channel_id] as Array[MarkData]).append(m)
	for k: StringName in _by_id:
		(_by_id[k] as Array[MarkData]).sort_custom(_by_order)


static func _by_order(a: MarkData, b: MarkData) -> bool:
	if a.channel_order != b.channel_order:
		return a.channel_order < b.channel_order
	return String(a.id) < String(b.id)
