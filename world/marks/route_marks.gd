class_name RouteMarks
extends RefCounted
## Issue #17: the route buoys on a region's main routes, placed at bake time
## (MarkPlacer.route_marks, from RegionData.route_buoys) with the region's images loaded
## (Seabed). Deterministic: a fixed seed per region, never the game seed.
## - A main route is the straight segment between the entrance points (a marina's entrance point,
##   a T-dock's approach point) of two cargo docks on different islands, at most route_max_nm
##   long, every point of it at least route_shore_clear_m from every other island's shore (land,
##   or water under SHORE_DEPTH_M at chart datum, from the images), except within END_SKIP_M of
##   its own two ends. The two end islands' own shores do not count (decision 2026-12-09 at the
##   build: a large harbour island such as Port Calder lies within 300 m of a line leaving it
##   well past 400 m; see the ticket's notes).
## - The weather buoy (Kind.SPECIAL, "Fl(5) Y 20s") goes on the longest main route, in its middle
##   third, 150-250 m to one side of the line, in water at least 25 m deep, clear of the docks,
##   the anchorages, the AI traffic routes and the channel gates.
## - Float strings (Kind.FLOAT, unlit, not charted) lie 60-150 m off the other main routes, one
##   string per route (longest first, then round again), in 8-40 m of water: 3-5 floats 15 m
##   apart in a line along the route. Their label is the string's number (1, 2, ...).

const CONFIG_PATH: String = "res://data/encounter_config.tres"
const SHORE_DEPTH_M: float = 3.0
const END_SKIP_M: float = 400.0
const GRID_M: float = 20.0
const LINE_STEP_M: float = 20.0
const WEATHER_OFF_M := Vector2(150.0, 250.0)
const WEATHER_DEPTH_M: float = 25.0
const WEATHER_DOCK_EXTRA_M: float = 200.0  # + EncounterConfig.quiet_m from docks, anchorages
const TRAFFIC_CLEAR_M: float = 100.0  # from AI traffic routes and channel gates
const FLOAT_OFF_M := Vector2(60.0, 150.0)
const FLOAT_DEPTH_M := Vector2(8.0, 40.0)
const FLOAT_SPACING_M: float = 15.0
const STRING_APART_M: float = 300.0  # two strings on one route
const LIGHT_WEATHER: String = "Fl(5) Y 20s"
const SEED: int = 1010

const SEARCH_CAP_M: float = 600.0  # clearances are measured out to this

## Grid of distances (m) to the nearest shore cell, from the loaded images, and that cell's
## shore patch (a connected group of shore cells) in _near.
var _dist := PackedFloat32Array()
var _near := PackedInt32Array()
var _comp := PackedInt32Array()  # per cell: its patch (shore cells), -1 for water
var _comp_island: Array[StringName] = []  # patch -> the island it belongs to
var _w: int = 0
var _h: int = 0
var _origin := Vector2.ZERO
var _ent_cache: Dictionary = {}
var _ent_region: RegionData


## Cargo dock id -> [entrance point, island id]: a marina's entrance point, else the T-head's
## approach point (what the island builders fill at load, made here from the shapes).
static func dock_entrances(r: RegionData) -> Dictionary:
	IslandShapes.set_high_water(r.datum_m())
	var out: Dictionary = {}
	for d: IslandData in r.islands:
		var hs: IslandShapes.Shape = IslandShapes.shape(d)
		if d.type == IslandData.Type.MARINA:
			for dd: DockData in MarinaBuilder.docks(hs as IslandShapes.MarinaShape):
				out[dd.id] = [dd.entrance_point, d.id]
			continue
		var db: DockBuilder = hs.dock_builder()
		if db == null or d.dock_ids.is_empty():
			continue
		var ap: Vector3 = hs.world * db.approach_point()
		out[d.dock_ids[0]] = [Vector2(ap.x, ap.z), d.id]
	return out


## With the region's images loaded: the main routes, shortest first.
## [{a, b (dock ids), from, to (entrance points), nm, clear_m (smallest clearance)}]
func main_routes(r: RegionData, max_nm: float, clear_m: float) -> Array[Dictionary]:
	_build_grid(r)
	var ent: Dictionary = dock_entrances(r)
	var cargo: Array[DockData] = []
	for dd: DockData in r.docks:
		if dd.services.has("cargo") and ent.has(dd.id):
			cargo.append(dd)
	var out: Array[Dictionary] = []
	for i: int in cargo.size():
		for j: int in range(i + 1, cargo.size()):
			var a: DockData = cargo[i]
			var b: DockData = cargo[j]
			if a.island_id == b.island_id:
				continue
			var pa: Vector2 = ent[a.id][0]
			var pb: Vector2 = ent[b.id][0]
			var nm: float = pa.distance_to(pb) / 1852.0
			if nm > max_nm:
				continue
			var c: float = line_clearance(pa, pb, [a.island_id, b.island_id])
			if c < clear_m:
				continue
			out.append({"a": a.id, "b": b.id, "from": pa, "to": pb, "nm": nm, "clear_m": c})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["nm"] < y["nm"])
	return out


## Smallest distance (m, at most SEARCH_CAP_M) from the segment a-b to the shore of an island
## not in `ends`, leaving out END_SKIP_M at each end.
func line_clearance(a: Vector2, b: Vector2, ends: Array = []) -> float:
	var n: int = maxi(1, ceili(a.distance_to(b) / LINE_STEP_M))
	var best: float = SEARCH_CAP_M
	for k: int in n + 1:
		var p: Vector2 = a.lerp(b, float(k) / n)
		if p.distance_to(a) < END_SKIP_M or p.distance_to(b) < END_SKIP_M:
			continue
		best = minf(best, shore_distance(p, ends))
	return best


## Distance (m, at most SEARCH_CAP_M) from p to the nearest shore cell (land or under
## SHORE_DEPTH_M at datum) of an island not in `skip`.
func shore_distance(p: Vector2, skip: Array = []) -> float:
	var c := Vector2i(((p - _origin) / GRID_M).floor())
	if c.x < 0 or c.y < 0 or c.x >= _w or c.y >= _h:
		return 0.0
	var i: int = c.y * _w + c.x
	var d: float = minf(_dist[i], SEARCH_CAP_M)
	if d >= SEARCH_CAP_M or skip.is_empty():
		return d
	if not skip.has(_comp_island[_comp[_near[i]]]):
		return d
	# The nearest shore is an end island's: search the cells around for another island's.
	var r: int = ceili(SEARCH_CAP_M / GRID_M)
	var best: float = SEARCH_CAP_M
	for y: int in range(maxi(0, c.y - r), mini(_h, c.y + r + 1)):
		for x: int in range(maxi(0, c.x - r), mini(_w, c.x + r + 1)):
			var k: int = _comp[y * _w + x]
			if k < 0 or skip.has(_comp_island[k]):
				continue
			best = minf(best, Vector2(x - c.x, y - c.y).length() * GRID_M)
	return best


## The route buoys for region r (its route_buoys; [] when empty). Seabed must hold r's images.
func marks(r: RegionData) -> Array[MarkData]:
	var out: Array[MarkData] = []
	var spec: Dictionary = r.route_buoys
	if spec.is_empty():
		return out
	var cfg := load(CONFIG_PATH) as EncounterConfig
	if cfg == null:
		cfg = EncounterConfig.new()
	var routes: Array[Dictionary] = main_routes(r, cfg.route_max_nm, cfg.route_shore_clear_m)
	if routes.is_empty():
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + hash(String(r.id))
	var avoid: Array[PackedVector2Array] = _traffic_lines(r)
	var gates: PackedVector2Array = _gates(r)
	var weather_route: int = routes.size() - 1
	var w_n: int = int(spec.get("weather", 1))
	for k: int in w_n:
		var at: Vector2 = _weather_point(r, routes[weather_route], cfg, avoid, gates, k)
		if not at.is_finite():
			push_warning("route buoys: no place for the weather buoy on %s" % routes[weather_route])
			continue
		var m: MarkData = _mark(r, MarkData.Kind.SPECIAL, "weather_buoy", k + 1, at, "")
		m.light = LIGHT_WEATHER
		m.perch = StringName(String(spec.get("weather_perch", "")))
		var listed: bool = r.species_ids.is_empty() or r.species_ids.has("harbor_seal")
		if m.perch == &"harbor_seal" and not listed:
			m.perch = &""
		out.append(m)
	var others: Array[Dictionary] = routes.duplicate()
	if others.size() > 1:
		others.remove_at(weather_route)
	others.reverse()  # longest first
	var strings: int = int(spec.get("trap_strings", 3))
	var per: Vector2i = spec.get("floats_per_string", Vector2i(3, 5))
	var placed: PackedVector2Array = PackedVector2Array()
	var n_float: int = 0
	var float_perch: StringName = StringName(String(spec.get("float_perch", "")))
	for s: int in strings:
		var route: Dictionary = others[s % others.size()]
		var count: int = rng.randi_range(per.x, per.y)
		var pts: PackedVector2Array = _float_string(r, route, cfg, avoid, gates, placed, count, rng)
		if pts.is_empty():
			push_warning("route buoys: no place for float string %d" % (s + 1))
			continue
		placed.append(pts[0])
		for i: int in pts.size():
			n_float += 1
			var m: MarkData = _mark(r, MarkData.Kind.FLOAT, "float", n_float, pts[i], str(s + 1))
			if s == 0 and i == pts.size() - 1:
				m.perch = float_perch  # the first string's end float
			out.append(m)
	return out


## The route list as text for the bake's print.
static func describe(routes: Array[Dictionary]) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for rt: Dictionary in routes:
		lines.append(
			(
				"  %s - %s: %.2f nm, clearance %.0f m"
				% [rt["a"], rt["b"], float(rt["nm"]), float(rt["clear_m"])]
			)
		)
	return "\n".join(lines)


# ---------------------------------------------------------------- placement


static func _mark(
	r: RegionData, kind: MarkData.Kind, word: String, n: int, p: Vector2, label: String
) -> MarkData:
	var m := MarkData.new()
	m.id = StringName("%s_%s_%d" % [r.id, word, n])
	m.kind = kind
	m.position = p
	m.label = label
	m.generated = true
	return m


func _weather_point(
	r: RegionData,
	route: Dictionary,
	cfg: EncounterConfig,
	avoid: Array[PackedVector2Array],
	gates: PackedVector2Array,
	k: int
) -> Vector2:
	var a: Vector2 = route["from"]
	var b: Vector2 = route["to"]
	var side: Vector2 = (b - a).normalized().orthogonal()
	var dock_clear: float = cfg.quiet_m + WEATHER_DOCK_EXTRA_M
	# Search from the middle outward (the middle third), offsets 200 m first.
	var fracs: Array[float] = [0.5]
	for i: int in range(1, 9):
		fracs.append(0.5 + i / 48.0)
		fracs.append(0.5 - i / 48.0)
	var offs: Array[float] = [200.0, 175.0, 225.0, 150.0, 250.0]
	var sgn: float = 1.0 if k % 2 == 0 else -1.0
	for f: float in fracs:
		for o: float in offs:
			for s: float in [sgn, -sgn]:
				var p: Vector2 = a.lerp(b, f) + side * o * s
				if Seabed.depth_below_lat(p) < WEATHER_DEPTH_M:
					continue
				if not _clear(r, p, dock_clear, cfg.quiet_channel_m, avoid, gates):
					continue
				return p
	return Vector2.INF


func _float_string(
	r: RegionData,
	route: Dictionary,
	cfg: EncounterConfig,
	avoid: Array[PackedVector2Array],
	gates: PackedVector2Array,
	placed: PackedVector2Array,
	count: int,
	rng: RandomNumberGenerator
) -> PackedVector2Array:
	var a: Vector2 = route["from"]
	var b: Vector2 = route["to"]
	var along: Vector2 = (b - a).normalized()
	var side: Vector2 = along.orthogonal()
	var length: float = a.distance_to(b)
	var start_f: float = rng.randf_range(0.35, 0.65)
	var off0: float = rng.randf_range(FLOAT_OFF_M.x + 10.0, FLOAT_OFF_M.y - 10.0)
	var sgn: float = 1.0 if rng.randf() < 0.5 else -1.0
	var steps: int = ceili(length / LINE_STEP_M)
	for i: int in steps:
		# Outward from start_f, alternating ahead and behind.
		var d: float = float((i + 1) / 2) * LINE_STEP_M * (1.0 if i % 2 == 0 else -1.0)
		var f: float = start_f + d / length
		if f < 0.0 or f > 1.0:
			continue
		for s: float in [sgn, -sgn]:
			for o: float in [off0, FLOAT_OFF_M.x + 5.0, FLOAT_OFF_M.y - 5.0]:
				var c: Vector2 = a.lerp(b, f) + side * o * s
				var pts: PackedVector2Array = _string_at(
					r, c, along, count, cfg, avoid, gates, placed
				)
				if not pts.is_empty():
					return pts
	return PackedVector2Array()


func _string_at(
	r: RegionData,
	c: Vector2,
	along: Vector2,
	count: int,
	cfg: EncounterConfig,
	avoid: Array[PackedVector2Array],
	gates: PackedVector2Array,
	placed: PackedVector2Array
) -> PackedVector2Array:
	for q: Vector2 in placed:
		if q.distance_to(c) < STRING_APART_M:
			return PackedVector2Array()
	var pts := PackedVector2Array()
	for i: int in count:
		var p: Vector2 = c + along * (float(i) - float(count - 1) * 0.5) * FLOAT_SPACING_M
		var dep: float = Seabed.depth_below_lat(p)
		if dep < FLOAT_DEPTH_M.x or dep > FLOAT_DEPTH_M.y:
			return PackedVector2Array()
		if not _clear(r, p, cfg.quiet_m, cfg.quiet_channel_m, avoid, gates):
			return PackedVector2Array()
		pts.append(p)
	return pts


## Inside the region, in water, dock_m from docks and anchorages (and mooring fields),
## channel_m from lateral marks, TRAFFIC_CLEAR_M from traffic routes and channel gates.
func _clear(
	r: RegionData,
	p: Vector2,
	dock_m: float,
	channel_m: float,
	avoid: Array[PackedVector2Array],
	gates: PackedVector2Array
) -> bool:
	if not r.rect().grow(-50.0).has_point(p) or Seabed.is_land(p):
		return false
	var near := PackedVector2Array()  # points to keep dock_m from
	for dd: DockData in r.docks:
		near.append(dd.position)
	for e: Variant in dock_entrances_cached(r).values():
		near.append(e[0])
	for an: AnchorageData in r.anchorages:
		near.append(an.position)
	var lateral := PackedVector2Array(gates)
	for m: MarkData in r.marks:
		if m.kind == MarkData.Kind.MOORING:
			near.append(m.position)
		elif m.channel_id != &"":
			lateral.append(m.position)
	if _within(near, p, dock_m) or _within(lateral, p, maxf(channel_m, TRAFFIC_CLEAR_M)):
		return false
	for line: PackedVector2Array in avoid:
		for i: int in range(1, line.size()):
			var q: Vector2 = Geometry2D.get_closest_point_to_segment(p, line[i - 1], line[i])
			if q.distance_to(p) < TRAFFIC_CLEAR_M:
				return false
	return true


static func _within(points: PackedVector2Array, p: Vector2, r: float) -> bool:
	for q: Vector2 in points:
		if q.distance_to(p) < r:
			return true
	return false


func dock_entrances_cached(r: RegionData) -> Dictionary:
	if _ent_region != r:
		_ent_region = r
		_ent_cache = dock_entrances(r)
	return _ent_cache


## The AI fleet's baked route polylines.
static func _traffic_lines(r: RegionData) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var fleet := r.traffic as TrafficFleet
	if fleet == null:
		return out
	for d: AiBoatData in fleet.boats:
		for line: PackedVector2Array in d.routes:
			out.append(line)
	return out


## Channel gates: the midpoints of the fleet's channel polygons' edges and the lateral marks.
static func _gates(r: RegionData) -> PackedVector2Array:
	var out := PackedVector2Array()
	var fleet := r.traffic as TrafficFleet
	if fleet != null:
		for poly: PackedVector2Array in fleet.channels:
			for p: Vector2 in poly:
				out.append(p)
	return out


func _build_grid(r: RegionData) -> void:
	_origin = r.rect().position
	_w = ceili(r.size_m.x / GRID_M)
	_h = ceili(r.size_m.y / GRID_M)
	var n: int = _w * _h
	_dist = PackedFloat32Array()
	_dist.resize(n)
	_near = PackedInt32Array()
	_near.resize(n)
	_comp = PackedInt32Array()
	_comp.resize(n)
	_comp.fill(-1)
	var big: float = 1.0e6
	for y: int in _h:
		for x: int in _w:
			var p: Vector2 = _origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * GRID_M
			var shore: bool = Seabed.is_land(p) or Seabed.depth_below_lat(p) < SHORE_DEPTH_M
			var i: int = y * _w + x
			_dist[i] = 0.0 if shore else big
			_near[i] = i if shore else -1
			_comp[i] = -2 if shore else -1
	_label_patches(r)
	_chamfer()


## Connected shore patches (4-neighbours), each given to the island nearest its first cell.
func _label_patches(r: RegionData) -> void:
	_comp_island.clear()
	var stack := PackedInt32Array()
	for i0: int in _w * _h:
		if _comp[i0] != -2:
			continue
		var k: int = _comp_island.size()
		var p: Vector2 = _origin + (Vector2(i0 % _w, i0 / _w) + Vector2(0.5, 0.5)) * GRID_M
		_comp_island.append(_nearest_island(r, p))
		_comp[i0] = k
		stack.append(i0)
		while not stack.is_empty():
			var i: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			var x: int = i % _w
			var y: int = i / _w
			for j: int in [i - 1 if x > 0 else -1, i + 1 if x < _w - 1 else -1, i - _w, i + _w]:
				if j >= 0 and j < _w * _h and _comp[j] == -2:
					_comp[j] = k
					stack.append(j)


static func _nearest_island(r: RegionData, p: Vector2) -> StringName:
	var best: float = INF
	var id: StringName = &""
	for d: IslandData in r.islands:
		var it: Dictionary = {
			"from": d.position,
			"radius": d.radius_m,
			"fjord": d.type == IslandData.Type.FJORD,
			"rot": deg_to_rad(d.rotation_deg),
			"half_len": clampf(d.radius_m, 600.0, 2500.0),
		}
		var dist: float = LayoutMap.shore_distance(it, p)
		if dist < best:
			best = dist
			id = d.id
	return id


## Two-pass chamfer distance (1, sqrt 2 cells) carrying the nearest shore cell.
func _chamfer() -> void:
	var d1: float = GRID_M
	var d2: float = GRID_M * sqrt(2.0)
	var fwd: Array[Vector3i] = [Vector3i(-1, 0, 0), Vector3i(0, -1, 0), Vector3i(-1, -1, 1)]
	fwd.append(Vector3i(1, -1, 1))
	var back: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 1, 1)]
	back.append(Vector3i(-1, 1, 1))
	for pass_i: int in 2:
		var offs: Array[Vector3i] = fwd if pass_i == 0 else back
		for yy: int in _h:
			var y: int = yy if pass_i == 0 else _h - 1 - yy
			for xx: int in _w:
				var x: int = xx if pass_i == 0 else _w - 1 - xx
				var i: int = y * _w + x
				for o: Vector3i in offs:
					var nx: int = x + o.x
					var ny: int = y + o.y
					if nx < 0 or ny < 0 or nx >= _w or ny >= _h:
						continue
					var j: int = ny * _w + nx
					var v: float = _dist[j] + (d2 if o.z == 1 else d1)
					if v < _dist[i]:
						_dist[i] = v
						_near[i] = _near[j]
