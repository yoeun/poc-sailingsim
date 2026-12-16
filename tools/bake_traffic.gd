extends Node
## Bakes a region's AI fleet (#66; the default region, or `-- --region=<id>`, #11):
##   godot --headless --path . res://tools/bake_traffic.tscn [-- --region=northwest]
## Writes res://data/traffic/<region id>.tres (TrafficFleet) and points the region's `traffic` at
## it. The fleet (types, sizes, colours, home slips, destinations, timetables) is listed per
## region in TrafficFleets (tools/traffic_fleets.gd); the routes are found here: inside the
## region's marina (Port Calder, Port Harlow) a fixed line (out of the slip, along the fairway,
## across the basin, out through the gap), outside an A* path on a
## DEPTH_CELL_M grid of water at least draft + 1 m (+ MARGIN_M) deep at chart datum and
## CLEAR_CELLS cells clear of shallower water, straightened where the straight line keeps
## LOS_SIDE_M clear on either side and SHAPE_CLEAR_M from every contact shape of the built
## islands (docks, moored boats). The game never bakes.

const OUT_DIR := "res://data/traffic/"
const DEPTH_CELL_M: float = 10.0
const MARGIN_M: float = 0.1
const CLEAR_CELLS: int = 2
const LOS_STEP_M: float = 2.0
const LOS_SIDE_M: float = 20.0
const SHAPE_CLEAR_M: float = 12.0
const LANE_BACK_M: float = 13.0  # slip centre to the fairway's centreline
const FAIRWAY_END_A: float = 52.0
const GAP_A: float = 165.0
const OUT_A: float = 225.0
const CHANNEL_IN_M: float = 150.0  # the channel polygon starts this far inside the gap ...
const CHANNEL_OUT_M: float = 450.0  # ... and runs this far out to sea
const CHANNEL_HALF_W_M: float = 75.0
## Where boats stop off a T-dock: along its heading, and across it per boat.
const DOCK_OFF_M: float = 55.0
const DOCK_SIDE_M: float = 40.0
const SHIP_DOCK_OFF_M: float = 220.0
const ANCHOR_SPREAD_M: float = 60.0
const STOP_CLEAR_M: float = 25.0  # a stop keeps this clear of contact shapes
const SLIP_AUTO: int = -2  # a fleet entry's slip: the first suitable one of SLIP_PREFERENCE
const SLIP_PREFERENCE: Array[int] = [2, 6, 14, 18, 1, 9, 17, 5, 10, 13, 3, 7, 11, 15, 19, 4]
const GROUND_MIN_M: float = 12.0  # a fishing ground is at least this deep (chart datum) ...
const GROUND_RING_M: float = 40.0  # ... found on rings this far apart around the hint ...
const GROUND_CLEAR_M: float = 120.0  # ... with this much depth all round its ends and middle
const GROUND_LANE_M: float = 400.0  # ... and this far from a ferry's route and other grounds

var _r: RegionData
var _marina: StringName
var _free_slips := PackedInt32Array()
var _used_slips: Array[int] = []
var _lanes: Array[PackedVector2Array] = []  # routes and work lines a ground keeps clear of
var _ms: IslandShapes.MarinaShape
var _grids: Dictionary = {}  # need (m, rounded) -> AStarGrid2D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var err: int = bake()
	get_tree().quit(0 if err == OK else 1)


func bake() -> int:
	var t0: int = Time.get_ticks_msec()  # bake time print only
	var region_path: String = RegionIndex.play_path()
	_r = RegionLoader.load_region(region_path)
	if _r == null:
		push_error("no region at " + region_path)
		return ERR_FILE_NOT_FOUND
	var out_path: String = OUT_DIR + String(_r.id) + ".tres"
	var spec: Dictionary = TrafficFleets.spec_for(_r.id)
	if spec.is_empty():
		push_error("no fleet listed for region %s in tools/traffic_fleets.gd" % _r.id)
		return ERR_FILE_NOT_FOUND
	_marina = spec["marina"]
	var root := Node3D.new()
	add_child(root)
	RegionLoader.build_islands(root, _r)  # the contact shapes (ContactWorld)
	_ms = IslandShapes.shape(_r.island(_marina)) as IslandShapes.MarinaShape
	if _ms == null:
		push_error("no marina " + _marina)
		return ERR_INVALID_DATA
	_free_slips = _ms.free_slips()
	var fleet := TrafficFleet.new()
	fleet.max_boats = int(spec.get("max_boats", 0))
	for f: Dictionary in spec["boats"]:
		var d: AiBoatData = _boat(f)
		if d == null:
			return ERR_INVALID_DATA
		fleet.boats.append(d)
	if spec.get("channel", true):
		fleet.channels.append(_channel())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var err: int = ResourceSaver.save(fleet, out_path)
	if err != OK:
		return err
	if _r.traffic == null or _r.traffic.resource_path != out_path:
		_r.traffic = load(out_path)
		err = ResourceSaver.save(_r, region_path)
	print(
		(
			"bake_traffic: %d boats in %.1f s"
			% [fleet.boats.size(), (Time.get_ticks_msec() - t0) / 1000.0]
		)
	)
	return err


func _boat(f: Dictionary) -> AiBoatData:
	var d := AiBoatData.new()
	d.id = StringName(str(f["id"]))
	d.type = int(f["type"])
	d.length_m = float(f["len"])
	d.beam_m = float(f["beam"])
	d.draft_m = float(f["draft"])
	d.mass_kg = float(f["mass"])
	d.speed_kn = float(f.get("kn", 6.0))
	d.hull_color = f["hull"]
	d.trim_color = f["trim"]
	d.home_island = _marina
	d.home_slip = _slip(int(f["slip"]))
	d.first_depart_h = float(f["first"])
	d.round_h = float(f.get("round", 0.0))
	var w: Vector2 = f.get("wait", Vector2(1.0, 3.0))
	var s: Vector2 = f["stop"]
	d.wait_h_min = w.x
	d.wait_h_max = w.y
	d.stop_h_min = s.x
	d.stop_h_max = s.y
	d.alternate = bool(f.get("alternate", false))
	d.anchor_at_stop = d.type == AiBoat.Type.SLOOP
	d.name_key = str(f.get("name", ""))
	d.at_dawn = bool(f.get("at_dawn", false))
	d.daily = bool(f.get("daily", false))
	d.day_to_h = float(f.get("day_to", 0.0))
	d.return_h = f.get("return_h", Vector2.ZERO)
	d.work_kn = float(f.get("work_kn", 3.0))
	d.trawl = bool(f.get("trawl", false))
	d.horn_on_depart = bool(f.get("horn", false))
	d.keep_route = bool(f.get("keep_route", false))
	d.single_lane = bool(f.get("lane", false))
	d.feels_current = bool(f.get("current", false))
	var harbour: PackedVector2Array = _harbour_leg(d)
	var need: float = d.draft_m + 1.0 + MARGIN_M
	if f.has("ground"):
		return _fishing_route(d, f, harbour, need)
	for dest: Variant in f["to"]:
		var stop: Vector2 = _stop_point(StringName(str(dest)), f, need)
		var open: PackedVector2Array = _open_leg(harbour[harbour.size() - 1], stop, need)
		if open.is_empty():
			push_error("bake_traffic: no route for %s to %s" % [d.id, dest])
			return null
		var route := PackedVector2Array(harbour)
		for i: int in range(1, open.size()):
			route.append(open[i])
		d.routes.append(route)
		d.route_names.append(str(dest))
		if d.type != AiBoat.Type.FISHING:
			_lanes.append(open)
	return d


## The slip index to use: a given one, or (-2) the first of SLIP_PREFERENCE that is neither a
## visitor berth (MarinaShape.free_slips, the player's) nor taken by an earlier boat.
func _slip(i: int) -> int:
	if i != SLIP_AUTO:
		return i
	for k: int in SLIP_PREFERENCE:
		if k not in _free_slips and k not in _used_slips:
			_used_slips.append(k)
			return k
	push_error("bake_traffic: no free home slip left")
	return 0


## A fishing boat's one route: out to its ground (the first end of a straight work line of
## work_len metres along work_dir, in water at least GROUND_MIN_M deep and clear of land) and the
## work line itself, which the boat runs up and down.
func _fishing_route(
	d: AiBoatData, f: Dictionary, harbour: PackedVector2Array, need: float
) -> AiBoatData:
	var line: PackedVector2Array = _ground(f, need)
	if line.is_empty():
		push_error("bake_traffic: no ground near %s for %s" % [f["ground"], d.id])
		return null
	var open: PackedVector2Array = _open_leg(harbour[harbour.size() - 1], line[0], need)
	if open.is_empty():
		push_error("bake_traffic: no route for %s to its ground" % d.id)
		return null
	var route := PackedVector2Array(harbour)
	for i: int in range(1, open.size()):
		route.append(open[i])
	d.routes.append(route)
	d.route_names.append("ground")
	d.work_route = line
	_lanes.append(line)
	return d


## The work line [a, b] nearest f["ground"], found on rings around it.
func _ground(f: Dictionary, need: float) -> PackedVector2Array:
	var hint: Vector2 = f["ground"]
	var half: float = float(f.get("work_len", 500.0)) * 0.5
	var ang: float = deg_to_rad(float(f.get("work_dir", 0.0)))
	var dir := Vector2(sin(ang), -cos(ang))
	for ring: int in 60:
		var n: int = maxi(1, ring * 6)
		for k: int in n:
			var t: float = TAU * float(k) / float(n)
			var c: Vector2 = hint + Vector2(cos(t), sin(t)) * float(ring) * GROUND_RING_M
			var a: Vector2 = c - dir * half
			var b: Vector2 = c + dir * half
			if _ground_ok(c, a, b, need):
				return PackedVector2Array([a, b])
	return PackedVector2Array()


func _dist_to_line(p: Vector2, line: PackedVector2Array) -> float:
	var best: float = INF
	for i: int in line.size() - 1:
		best = minf(
			best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]))
		)
	return best


func _ground_ok(c: Vector2, a: Vector2, b: Vector2, need: float) -> bool:
	if Seabed.depth_below_lat(c) < GROUND_MIN_M or not _los(a, b, need):
		return false
	for lane: PackedVector2Array in _lanes:
		for k: int in 5:
			if _dist_to_line(a.lerp(b, float(k) / 4.0), lane) < GROUND_LANE_M:
				return false
	for k: int in 8:  # open water around the line's ends and middle
		var t: float = TAU * float(k) / 8.0
		for p: Vector2 in [a, c, b]:
			var q: Vector2 = p + Vector2(cos(t), sin(t)) * GROUND_CLEAR_M
			if Seabed.depth_below_lat(q) < need or _near_shape(q, SHAPE_CLEAR_M):
				return false
	return true


## Home berth to 60 m outside the marina gap (sets the home pose).
func _harbour_leg(d: AiBoatData) -> PackedVector2Array:
	var out := PackedVector2Array()
	var xf: Transform3D
	if d.home_slip < 0:
		xf = _ms.world * _ms.freighter_xf()
		d.reverse_out = false
	else:
		xf = _ms.world * _ms.slips()[d.home_slip]
		d.reverse_out = true
	var home := Vector2(xf.origin.x, xf.origin.z)
	var bow3: Vector3 = -xf.basis.z
	var bow := Vector2(bow3.x, bow3.z).normalized()
	d.home_pos = home
	d.home_heading_deg = fposmod(rad_to_deg(atan2(bow.x, -bow.y)), 360.0)
	out.append(home)
	var gap_b: float = _ms.ENTRANCE.y
	if d.home_slip < 0:
		var h_ab: Vector2 = _ms.ab(_ms.to_local(home))
		out.append(_ms.world_ab(h_ab.x + 35.0, h_ab.y + 14.0))
		out.append(_ms.world_ab(135.0, gap_b - 8.0))
	else:
		var lane: Vector2 = home - bow * LANE_BACK_M
		out.append(lane)
		var l_ab: Vector2 = _ms.ab(_ms.to_local(lane))
		out.append(_ms.world_ab(FAIRWAY_END_A, l_ab.y))
		out.append(_ms.world_ab(130.0, lerpf(l_ab.y, gap_b, 0.7)))
	out.append(_ms.world_ab(GAP_A, gap_b))
	out.append(_ms.world_ab(OUT_A, gap_b))
	return out


func _stop_point(dest: StringName, f: Dictionary, need: float) -> Vector2:
	var p := Vector2.INF
	for dd: DockData in _r.docks:
		if dd.id == dest:
			var a: float = deg_to_rad(dd.heading_deg)
			var out := Vector2(sin(a), -cos(a))
			var across := Vector2(-out.y, out.x)
			if f.has("off"):
				p = dd.position + out * float(f["off"])
			elif int(f["type"]) == 2:
				p = dd.position + out * SHIP_DOCK_OFF_M
			else:
				p = (
					dd.position
					+ out * DOCK_OFF_M
					+ across * DOCK_SIDE_M * float(f.get("side", 0.0))
				)
	var an: AnchorageData = _r.anchorage(dest)
	if an != null:
		var k: float = float(f.get("spread", 0)) * PI * 0.5
		p = an.position + Vector2(cos(k), sin(k)) * ANCHOR_SPREAD_M
	if p == Vector2.INF:
		push_error("bake_traffic: unknown destination " + dest)
		return Vector2.ZERO
	# Clear of moored boats and docks: step further out until it is.
	var tries: int = 0
	var base: Vector2 = p
	while (_near_shape(p, STOP_CLEAR_M) or Seabed.depth_below_lat(p) < need) and tries < 12:
		tries += 1
		var ang: float = float(tries) * 2.4
		p = base + Vector2(cos(ang), sin(ang)) * STOP_CLEAR_M * (1.0 + tries * 0.5)
	if Seabed.depth_below_lat(p) < need:
		push_warning(
			(
				"bake_traffic: stop %s for %s is shallow (%.1f m)"
				% [dest, f["id"], Seabed.depth_below_lat(p)]
			)
		)
	return p


## A* from a to b through water at least `need` deep, straightened.
func _open_leg(a: Vector2, b: Vector2, need: float) -> PackedVector2Array:
	var g: AStarGrid2D = _grid(need)
	var ca: Vector2i = _cell(a)
	var cb: Vector2i = _cell(b)
	_open_around(g, ca, need)
	_open_around(g, cb, need)
	var cells: Array[Vector2i] = g.get_id_path(ca, cb)
	if cells.is_empty():
		print(
			(
				"no path: depth %.1f at %s, %.1f at %s, need %.1f"
				% [Seabed.depth_below_lat(a), a, Seabed.depth_below_lat(b), b, need]
			)
		)
		return PackedVector2Array()
	var pts := PackedVector2Array([a])
	for i: int in range(1, cells.size() - 1):
		pts.append(_centre(cells[i]))
	pts.append(b)
	return _straighten(pts, need)


## Clears the cells within CLEAR_CELLS + 1 of c that are deep enough themselves (the ends of a
## leg may lie close to shallow water: the harbour mouth, a dock).
func _open_around(g: AStarGrid2D, c: Vector2i, need: float) -> void:
	var r: int = CLEAR_CELLS + 1
	for dy: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var q := Vector2i(c.x + dx, c.y + dy)
			if g.is_in_boundsv(q) and Seabed.depth_below_lat(_centre(q)) >= need:
				g.set_point_solid(q, false)
	g.set_point_solid(c, false)


## Greedy: from each kept point, the furthest later point in clear line of sight.
func _straighten(pts: PackedVector2Array, need: float) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	var i: int = 0
	while i < pts.size() - 1:
		var j: int = pts.size() - 1
		while j > i + 1 and not _los(pts[i], pts[j], need):
			j -= 1
		out.append(pts[j])
		i = j
	return out


func _los(a: Vector2, b: Vector2, need: float) -> bool:
	var d: Vector2 = b - a
	var n: int = maxi(1, ceili(d.length() / LOS_STEP_M))
	var across := Vector2(-d.y, d.x).normalized() * LOS_SIDE_M
	for k: int in n + 1:
		var p: Vector2 = a + d * float(k) / float(n)
		for q: Vector2 in [p, p + across, p - across]:
			if Seabed.depth_below_lat(q) < need:
				return false
		if _near_shape(p, SHAPE_CLEAR_M):
			return false
	return true


func _near_shape(p: Vector2, r: float) -> bool:
	return not ContactWorld.query(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)).is_empty()


func _grid(need: float) -> AStarGrid2D:
	var key: int = roundi(need * 10.0)
	if _grids.has(key):
		return _grids[key]
	var rect: Rect2 = _r.rect()
	var nx: int = ceili(rect.size.x / DEPTH_CELL_M)
	var ny: int = ceili(rect.size.y / DEPTH_CELL_M)
	var wet := PackedByteArray()
	wet.resize(nx * ny)
	for y: int in ny:
		for x: int in nx:
			var p: Vector2 = _centre(Vector2i(x, y))
			var deep: bool = Seabed.depth_below_lat(p) >= need
			wet[y * nx + x] = 1 if deep and not _near_shape(p, SHAPE_CLEAR_M * 0.5) else 0
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, nx, ny)
	g.cell_size = Vector2(DEPTH_CELL_M, DEPTH_CELL_M)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.update()
	for y: int in ny:
		for x: int in nx:
			var ok: bool = true
			for dy: int in range(-CLEAR_CELLS, CLEAR_CELLS + 1):
				for dx: int in range(-CLEAR_CELLS, CLEAR_CELLS + 1):
					var xx: int = clampi(x + dx, 0, nx - 1)
					var yy: int = clampi(y + dy, 0, ny - 1)
					if wet[yy * nx + xx] == 0:
						ok = false
			if not ok:
				g.set_point_solid(Vector2i(x, y), true)
	_grids[key] = g
	return g


func _cell(p: Vector2) -> Vector2i:
	var o: Vector2 = _r.rect().position
	return Vector2i(floori((p.x - o.x) / DEPTH_CELL_M), floori((p.y - o.y) / DEPTH_CELL_M))


func _centre(c: Vector2i) -> Vector2:
	return _r.rect().position + (Vector2(c) + Vector2(0.5, 0.5)) * DEPTH_CELL_M


## The marina approach channel: CHANNEL_HALF_W_M either side of the entrance line, from
## CHANNEL_IN_M inside the gap to CHANNEL_OUT_M outside.
func _channel() -> PackedVector2Array:
	var g: float = _ms.ENTRANCE.y
	var a0: float = GAP_A - CHANNEL_IN_M
	var a1: float = GAP_A + CHANNEL_OUT_M
	var w: float = CHANNEL_HALF_W_M
	return PackedVector2Array(
		[
			_ms.world_ab(a0, g - w),
			_ms.world_ab(a1, g - w),
			_ms.world_ab(a1, g + w),
			_ms.world_ab(a0, g + w),
		]
	)
