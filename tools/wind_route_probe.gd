extends Node
## Wind route probe (issue #120): does a player who reads the wind on the chart arrive sooner? Sails
## three simulated cruisers in the Calder Islands region's real wind and prints a Markdown table of the
## time saved against the first one. Not part of check.sh:
##   godot --headless --path . res://tools/wind_route_probe.tscn -- [--seeds=20] [--kind=sunny] [--plan]
##
## Straight: the direct line. Reader: every 3 minutes the fastest route as if the wind shown now would
## stay (the main wind's swings averaged over the last 10 minutes), sailed in the real wind; it never
## sees later wind. Foresight: the fastest route through the real later wind, the ceiling (not a player).
##
## The boat, the same for all three and inside the route search: polar speed in the local wind.
## A direction closer to the wind than the best beat angle is sailed by tacking: the polar's best
## speed made good, plus the tacks of a boat that keeps within --corridor metres of its route. Past the
## best running angle it gybes likewise. A tack or gybe costs 20 s. Changing sides counts as one when
## the wind, its swings averaged, comes over the new side by at least half the best angle.
##
## --plan: the real Weather, with its changes of direction and kind, from a random time of day.
## --bend=0 and --islands=0 switch the pattern off, and the wind map with the island flow.
## --drift=, --bend_k=, --life_k= try a tuning (the last two multiply the weather kinds' ranges).
## --corridor=, --jobs=, --first= (first seed), --runs (one line per run).

const KN: float = 0.514444
const POLAR := "res://data/boats/cruiser40_polar.tres"
const FROM_DEG: float = 75.0
## Name, start, finish.
const COURSES: Array[Array] = [
	["upwind", Vector2(-2000, 2300), Vector2(2600, -1000)],
	["downwind", Vector2(3000, -2000), Vector2(-1700, -400)],
]
const WARM_UP_S: float = 600.0  # the wind's noises all start at zero at time 0
const LONGEST_S: float = 9000.0  # the wind is recorded this long
const DT: float = 1.0
const CORRIDOR_M: float = 750.0
const ROOM_M: float = 1400.0

var _args: Dictionary = {}
var _region: RegionData
var _boat: BoatModel
var _sea: SeaGrid


## The boat: seconds per metre by wind speed and angle, the tacks and gybes of a beat or run included.
class BoatModel:
	extends RefCounted
	const TURN_S: float = 20.0
	const TWS_PER_KN: float = 4.0
	const ROWS: int = 101  # 0 to 25 kn; the polar is flat from 20 kn
	const COLS: int = 181
	const LEAST_KN: float = 0.25  # she ghosts along in any calm

	var slow := PackedFloat32Array()  # s/m, by row x COLS + whole degrees
	var turns := PackedFloat32Array()  # tacks or gybes per metre, included in slow
	var either := PackedByteArray()  # 1 = so close to the wind's eye (or dead aft) that both sides serve

	func _init(polar: PolarTable, corridor_m: float) -> void:
		for r: int in ROWS:
			var tws: float = r / TWS_PER_KN
			var up: float = polar.best_upwind_twa(tws)
			var down: float = 180.0 - polar.best_downwind_twa(tws)
			for a: int in COLS:
				var kn: float = polar.speed_kn(tws, a)
				var per_m: float = 0.0
				var both: bool = false
				if a < up:
					kn = polar.speed_kn(tws, up) * cos(deg_to_rad(up)) / cos(deg_to_rad(a))
					per_m = _turns_per_m(up, a, corridor_m)
					both = a < up * 0.5
				elif 180 - a < down:
					var off: float = 180.0 - a
					kn = polar.speed_kn(tws, 180.0 - down)
					kn *= cos(deg_to_rad(down)) / cos(deg_to_rad(off))
					per_m = _turns_per_m(down, off, corridor_m)
					both = off < down * 0.5
				slow.append(1.0 / (maxf(kn, LEAST_KN) * KN) + per_m * TURN_S)
				turns.append(per_m)
				either.append(1 if both or a == 0 or a == 180 else 0)

	## Boards at `best` degrees either side of the axis, along a route `off` degrees from it, each
	## board crossing from one edge of the corridor (corridor_m either side) to the other.
	static func _turns_per_m(best: float, off: float, corridor_m: float) -> float:
		var b: float = deg_to_rad(best)
		var o: float = deg_to_rad(off)
		return sin(b - o) * sin(b + o) / (corridor_m * sin(2.0 * b))

	## The table index for wind velocity w (m/s) and unit direction of travel h.
	static func index(w: Vector2, h: Vector2) -> int:
		var mps: float = w.length()
		var r: int = mini(int(mps / KN * TWS_PER_KN + 0.5), ROWS - 1)
		var c: float = -w.dot(h) / maxf(mps, 0.001)
		return r * COLS + int(rad_to_deg(acos(clampf(c, -1.0, 1.0))) + 0.5)


## The region as 64 m squares: which are land (or close to it), and the 32 ways from one to the next.
class SeaGrid:
	extends RefCounted
	const CELL_M: float = 64.0
	const CLEAR_M: float = 48.0  # a square with land this near its centre is blocked
	const SMOOTH_M: float = 100.0  # a route's corners smaller than this are the grid's, not the plan's
	var nx: int
	var ny: int
	var origin: Vector2
	var blocked := PackedByteArray()
	var step_x := PackedInt32Array()
	var step_y := PackedInt32Array()
	var step_dir := PackedVector2Array()
	var step_m := PackedFloat32Array()

	func _init(rect: Rect2) -> void:
		nx = floori(rect.size.x / CELL_M)
		ny = floori(rect.size.y / CELL_M)
		origin = rect.position
		for n: int in nx * ny:
			blocked.append(1 if _near_land(centre(n)) else 0)
		for y: int in range(-3, 4):
			for x: int in range(-3, 4):
				if (x == 0 and y == 0) or _gcd(absi(x), absi(y)) != 1:
					continue
				step_x.append(x)
				step_y.append(y)
				step_dir.append(Vector2(x, y).normalized())
				step_m.append(Vector2(x, y).length() * CELL_M)

	func centre(n: int) -> Vector2:
		return origin + Vector2(n % nx + 0.5, n / nx + 0.5) * CELL_M

	func cell(p: Vector2) -> int:
		var q: Vector2 = (p - origin) / CELL_M
		return clampi(floori(q.y), 0, ny - 1) * nx + clampi(floori(q.x), 0, nx - 1)

	func line_blocked(a: Vector2, b: Vector2) -> bool:
		var n: int = ceili(a.distance_to(b) / (CELL_M * 0.25))
		for i: int in n + 1:
			if blocked[cell(a.lerp(b, float(i) / maxi(n, 1)))] == 1:
				return true
		return false

	## points without those that lie within SMOOTH_M of the line between the kept ones.
	func smoothed(points: PackedVector2Array) -> PackedVector2Array:
		if points.size() < 3:
			return points
		var a: Vector2 = points[0]
		var b: Vector2 = points[-1]
		var far: int = 1
		var far_m: float = -1.0
		for i: int in range(1, points.size() - 1):
			var near: Vector2 = Geometry2D.get_closest_point_to_segment(points[i], a, b)
			if points[i].distance_to(near) > far_m:
				far_m = points[i].distance_to(near)
				far = i
		if far_m <= SMOOTH_M and not line_blocked(a, b):
			return PackedVector2Array([a, b])
		var out: PackedVector2Array = smoothed(points.slice(0, far + 1))
		out.append_array(smoothed(points.slice(far)).slice(1))
		return out

	## values at p, bilinear between the squares' centres.
	func lookup(values: PackedVector2Array, p: Vector2) -> Vector2:
		var fx: float = clampf((p.x - origin.x) / CELL_M - 0.5, 0.0, nx - 1.001)
		var fy: float = clampf((p.y - origin.y) / CELL_M - 0.5, 0.0, ny - 1.001)
		var i: int = int(fy) * nx + int(fx)
		var tx: float = fx - int(fx)
		var top: Vector2 = values[i].lerp(values[i + 1], tx)
		return top.lerp(values[i + nx].lerp(values[i + nx + 1], tx), fy - int(fy))

	static func _near_land(p: Vector2) -> bool:
		for y: int in range(-2, 3):
			for x: int in range(-2, 3):
				if Seabed.is_land(p + Vector2(x, y) * CLEAR_M * 0.5):
					return true
		return false

	static func _gcd(a: int, b: int) -> int:
		return a if b == 0 else _gcd(b, a % b)


## One seed of one weather kind: its wind, recorded on the main thread, then both courses on a
## worker thread. The boats sail in the recorded wind itself, every layer and gust included; only the
## route search works on a 64 m grid. For Foresight that grid is sampled every slice_s, with a
## straight line between.
class Run:
	extends RefCounted
	const CHECK_POINTS: int = 200  # per moment of the grid check
	const TICK_S: float = 10.0  # between records of the wind's state
	const SLICE_MAX_S: float = 120.0
	const SLICE_MIN_S: float = 40.0
	const REPLAN_S: float = 180.0
	const LEAD: int = 60  # records from before the start: the 10 minutes of _main_so_far()
	const SAIL_M: float = 25.0  # distance sailed between looks at the wind

	var kind: StringName
	var seed_no: int = 0
	var slice_s: float = SLICE_MAX_S
	var check: bool = false  # also compare the grid with velocity_at
	var boat: BoatModel
	var sea: SeaGrid
	var wind: Wind  # every layer; put back to a record before use
	var flow: IslandFlow
	var map: WindMap
	var out: Array[Dictionary] = []  # per course: seconds and turns of the three boats
	var turn_errors := PackedFloat32Array()  # grid check, degrees
	var speed_errors := PackedFloat32Array()  # grid check, fraction

	var _main: Wind  # the main wind alone
	var _t0: float = 0.0  # wind time of the first record
	var _records: Array[Dictionary] = []
	var _layers: Dictionary[int, PackedVector2Array] = {}  # _layers_at() so far, by record
	var _swings: Dictionary[int, float] = {}  # _swing_back() so far, by record
	var _side: int = 0  # of the boat being sailed: 1 = wind from starboard, 0 = port, -1 = not yet set
	var _turns: float = 0.0

	func record() -> void:
		if _records.is_empty():
			_t0 = wind.t + LEAD * TICK_S
			_main = Wind.new(wind.seed_value(), wind.base_from, wind.base_speed, wind.gustiness)
		_records.append({"wind": wind.to_dict(), "flow": flow.to_dict() if flow != null else {}})

	## Samples so often that the pattern's small layer drifts less than a fifth of its size between two.
	func set_slices(longest: float) -> void:
		var c: WindConfig = wind.config
		var mps: float = c.pattern_drift * c.pattern_small_drift * wind.base_speed
		var step: float = 0.2 * c.pattern_small_size * float(wind.pattern.values()["size_m"])
		slice_s = clampf(floorf(step / mps / 20.0) * 20.0, SLICE_MIN_S, longest)

	func sail_all(courses: Array[Array]) -> void:
		for c: Array in courses:
			var a: int = sea.cell(c[1])
			var b: int = sea.cell(c[2])
			var r := {"course": c[0]}
			_start_boat()
			var line := PackedVector2Array([sea.centre(a), sea.centre(b)])
			r["straight"] = _sail(line, 0.0, INF).z
			r["straight_turns"] = _turns
			_start_boat()
			r["reader"] = _sail_reader(a, b)
			r["reader_turns"] = _turns
			_start_boat()
			r["foresight"] = _sail(_route(line[0], b, 0.0, PackedVector2Array()), 0.0, INF).z
			r["foresight_turns"] = _turns
			out.append(r)
		if check:
			_check_grid()
		_layers.clear()
		_records.clear()

	func _start_boat() -> void:
		_side = -1
		_turns = 0.0

	func _sail_reader(a: int, b: int) -> float:
		var at := Vector3(sea.centre(a).x, sea.centre(a).y, 0.0)
		var goal: Vector2 = sea.centre(b)
		while Vector2(at.x, at.y) != goal:
			var p := Vector2(at.x, at.y)
			var look: float = floorf(at.z / REPLAN_S) * REPLAN_S
			var route: PackedVector2Array = _route(p, b, look, _layers_at(roundi(look / TICK_S)))
			at = _sail(route, at.z, look + REPLAN_S)
		return at.z

	## Sails the points from time t in the real wind until the last one or time `until`. Returns
	## where she is then and the time (z).
	func _sail(points: PackedVector2Array, t: float, until: float) -> Vector3:
		for i: int in range(1, points.size()):
			var a: Vector2 = points[i - 1]
			var b: Vector2 = points[i]
			var n: int = ceili(a.distance_to(b) / SAIL_M)
			var d: float = a.distance_to(b) / maxi(n, 1)
			var h: Vector2 = a.direction_to(b)
			for k: int in n:
				if t >= until:
					var p: Vector2 = a.lerp(b, float(k) / n)
					return Vector3(p.x, p.y, t)
				var w: Vector2 = _wind_at(a.lerp(b, (k + 0.5) / n), t)
				var j: int = BoatModel.index(w, h)
				var steady: Vector2 = w.rotated(_swing_back(t))
				if boat.either[BoatModel.index(steady, h)] == 0:
					var side: int = 1 if h.cross(steady) < 0.0 else 0
					if _side >= 0 and side != _side:
						t += BoatModel.TURN_S
						_turns += 1.0
					_side = side
				t += boat.slow[j] * d
				_turns += boat.turns[j] * d
		return Vector3(points[-1].x, points[-1].y, t)

	## The fastest route from start at time t0 to square b (Dijkstra with a distance bound, on
	## square and side of the wind). `now`: the layers shown now, taken to stay, with the main wind
	## of _main_so_far(); empty = the real later wind. Gusts are left out: they pass in seconds.
	func _route(start: Vector2, b: int, t0: float, now: PackedVector2Array) -> PackedVector2Array:
		var fixed: bool = not now.is_empty()
		var nx: int = sea.nx
		var ny: int = sea.ny
		var best := PackedFloat32Array()
		best.resize(nx * ny * 2)
		best.fill(INF)
		var from := PackedInt32Array()
		from.resize(nx * ny * 2)
		from.fill(-1)
		var done := PackedByteArray()
		done.resize(nx * ny * 2)
		var heap := Heap.new()
		var a: int = sea.cell(start)
		var slow: PackedFloat32Array = boat.slow
		var either: PackedByteArray = boat.either
		var blocked: PackedByteArray = sea.blocked
		var step_x: PackedInt32Array = sea.step_x
		var step_y: PackedInt32Array = sea.step_y
		var step_dir: PackedVector2Array = sea.step_dir
		var step_m: PackedFloat32Array = sea.step_m
		var least: float = slow[0]
		for s: float in slow:
			least = minf(least, s)
		least *= SeaGrid.CELL_M
		var gx: int = b % nx
		var gy: int = b / nx
		for side: int in 2:
			if _side < 0 or side == _side:
				best[a * 2 + side] = 0.0
				heap.push(0.0, a * 2 + side)
		var main: Vector2 = _main_so_far(t0) if fixed else Vector2.ZERO
		var l0: PackedVector2Array = now
		var l1: PackedVector2Array = now
		var f: float = 0.0
		var node: int = -1
		while not heap.is_empty():
			node = heap.pop()
			if done[node] == 1:
				continue
			done[node] = 1
			var n: int = node >> 1
			if n == b:
				break
			var side: int = node & 1
			var g: float = best[node]
			if not fixed:
				var t: float = t0 + g
				main = _main_wind(t)
				l0 = _slice(int(t / slice_s))
				l1 = _slice(int(t / slice_s) + 1)
				f = fposmod(t, slice_s) / slice_s
			var x: int = n % nx
			var y: int = n / nx
			var here: Vector2 = l0[n] if fixed else l0[n].lerp(l1[n], f)
			for i: int in 32:
				var mx: int = x + step_x[i]
				var my: int = y + step_y[i]
				if mx < 0 or my < 0 or mx >= nx or my >= ny:
					continue
				var m: int = my * nx + mx
				if blocked[m] == 1 or blocked[((y + my) >> 1) * nx + ((x + mx) >> 1)] == 1:
					continue
				var there: Vector2 = l0[m] if fixed else l0[m].lerp(l1[m], f)
				var w: Vector2 = _turned(main, (here + there) * 0.5)
				var h: Vector2 = step_dir[i]
				var j: int = BoatModel.index(w, h)
				var new_side: int = side
				if either[j] == 0:
					new_side = 1 if h.cross(w) < 0.0 else 0
				var to: int = m * 2 + new_side
				if done[to] == 1:
					continue
				var c: float = g + slow[j] * step_m[i]
				if new_side != side:
					c += BoatModel.TURN_S
				if c < best[to]:
					best[to] = c
					from[to] = node
					heap.push(c + sqrt((mx - gx) ** 2 + (my - gy) ** 2) * least, to)
		var points := PackedVector2Array()
		while node >= 0:
			points.append(sea.centre(node >> 1))
			node = from[node]
		points.reverse()
		points[0] = start
		if points.size() == 1:  # she is in the last square
			points.append(sea.centre(b))
		return sea.smoothed(points)

	## Air velocity at p, t seconds after the start: the last record, stepped on to t.
	func _wind_at(p: Vector2, t: float) -> Vector2:
		var tick: int = floori(t / TICK_S)
		_put_back(tick)
		wind.step(t - tick * TICK_S)
		if flow != null:
			flow.step(t - tick * TICK_S)
		return wind.velocity_at(p)

	## The main wind without gusts.
	func _main_wind(t: float) -> Vector2:
		_set_main(t)
		var v: Vector2 = _main.velocity_at(Vector2.ZERO)
		return v.limit_length(_main.main_speed - _main.base_speed * _main.gust_at(Vector2.ZERO))

	## The main wind now, its swings averaged over the last 10 minutes: the whole map swings to and
	## fro by some degrees in seconds to 4 minutes, and nobody plans on one swing.
	func _main_so_far(t: float) -> Vector2:
		var now: Dictionary = _record_at(floori(t / TICK_S))["wind"]
		var sum := Vector2.ZERO
		for i: int in LEAD + 1:
			var v: Vector2 = _main_wind(t - i * TICK_S) * (now["base_speed"] / _main.base_speed)
			sum += v.rotated(angle_difference(_main.base_from, now["base_from"])) / (LEAD + 1)
		return sum

	## Radians from the main wind's direction now to that of _main_so_far(): nobody tacks or gybes
	## for one swing.
	func _swing_back(t: float) -> float:
		var tick: int = floori(t / TICK_S)
		if not _swings.has(tick):
			var steady: Vector2 = _main_so_far(tick * TICK_S)
			_swings[tick] = _main_wind(tick * TICK_S).angle_to(steady)
		return _swings[tick]

	func _set_main(t: float) -> void:
		var d: Dictionary = _record_at(floori(t / TICK_S))["wind"]
		_main.t = _t0 + t
		_main.base_from = d["base_from"]
		_main.base_speed = d["base_speed"]
		_main.gustiness = d["gustiness"]

	## v turned and scaled by l (x = along v, y = to its right).
	static func _turned(v: Vector2, l: Vector2) -> Vector2:
		return Vector2(v.x * l.x - v.y * l.y, v.x * l.y + v.y * l.x)

	func _slice(k: int) -> PackedVector2Array:
		return _layers_at(roundi(k * slice_s / TICK_S))

	## What the layers do to the main wind at every square, as _turned() takes it, `tick` records
	## after the start.
	func _layers_at(tick: int) -> PackedVector2Array:
		if _layers.has(tick):
			return _layers[tick]
		_put_back(tick)
		var down := Vector2.from_angle(wind.main_from() + PI * 0.5)
		var l := PackedVector2Array()
		l.resize(sea.nx * sea.ny)
		for n: int in l.size():
			var v: Vector2 = wind.velocity_at(sea.centre(n)) / wind.main_speed
			l[n] = Vector2(v.dot(down), down.cross(v))
		_layers[tick] = l
		return l

	func _record_at(tick: int) -> Dictionary:
		return _records[clampi(tick + LEAD, 0, _records.size() - 1)]

	func _put_back(tick: int) -> void:
		var r: Dictionary = _record_at(tick)
		wind.from_dict(r["wind"])
		if flow != null:
			flow.from_dict(r["flow"])

	## Half way between two slices, where the grid is worst.
	func _check_grid() -> void:
		var rng := RandomNumberGenerator.new()
		for k: int in 10:
			var tick: int = roundi((k * 2 + 0.5) * slice_s / TICK_S)
			for i: int in CHECK_POINTS:
				var p := Vector2(rng.randf() * sea.nx, rng.randf() * sea.ny)
				p = sea.origin + p * SeaGrid.CELL_M
				if sea.blocked[sea.cell(p)] == 1:
					continue
				var real: Vector2 = _wind_at(p, tick * TICK_S)
				_set_main(tick * TICK_S)
				var l0: Vector2 = sea.lookup(_slice(k * 2), p)
				var l: Vector2 = l0.lerp(sea.lookup(_slice(k * 2 + 1), p), 0.5)
				var got: Vector2 = _turned(_main.velocity_at(p), l)
				turn_errors.append(absf(rad_to_deg(real.angle_to(got))))
				speed_errors.append(absf(got.length() / real.length() - 1.0))


## Smallest key first.
class Heap:
	extends RefCounted
	var _keys := PackedFloat32Array()
	var _ids := PackedInt32Array()

	func is_empty() -> bool:
		return _keys.is_empty()

	func push(key: float, id: int) -> void:
		var i: int = _keys.size()
		_keys.append(key)
		_ids.append(id)
		while i > 0:
			var up: int = (i - 1) >> 1
			if _keys[up] <= key:
				break
			_keys[i] = _keys[up]
			_ids[i] = _ids[up]
			i = up
		_keys[i] = key
		_ids[i] = id

	func pop() -> int:
		var top: int = _ids[0]
		var n: int = _keys.size() - 1
		var key: float = _keys[n]
		var id: int = _ids[n]
		_keys.resize(n)
		_ids.resize(n)
		if n == 0:
			return top
		var i: int = 0
		while true:
			var c: int = 2 * i + 1
			if c >= n:
				break
			if c + 1 < n and _keys[c + 1] < _keys[c]:
				c += 1
			if _keys[c] >= key:
				break
			_keys[i] = _keys[c]
			_ids[i] = _ids[c]
			i = c
		_keys[i] = key
		_ids[i] = id
		return top


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var started: int = Time.get_ticks_msec()
	_region = RegionLoader.load_region(RegionIndex.default_path())  # the Calder Islands
	_sea = SeaGrid.new(_region.rect().intersection(_courses_rect()))
	_boat = BoatModel.new(load(POLAR) as PolarTable, float(_args.get("corridor", CORRIDOR_M)))
	for c: Array in COURSES:
		if _sea.line_blocked(c[1], c[2]):
			push_error("The direct line of the %s course touches land" % c[0])
	print("wind route probe ", _args)
	print(
		(
			"\n| Kind | Course | Average saving | Smallest | Largest | Seeds at 5% or more "
			+ "| Foresight, average | Straight, min | Turns S / R / F |"
		)
	)
	print("|---|---|---|---|---|---|---|---|---|")
	var checks := PackedStringArray()
	for id: StringName in WeatherPlan.ORDER:
		if _args.has("kind") and id != StringName(str(_args["kind"])):
			continue
		var runs: Array[Run] = _run_kind(id)
		for i: int in COURSES.size():
			_print_row(id, runs, i)
		checks.append(_grid_check(id, runs[0]))
	print("\ngrid against velocity_at, half way between two samples in time:\n", "\n".join(checks))
	print("run time %.0f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	RegionLoader.clear()
	Wind.main = null
	get_tree().quit(0)


## Every seed of a kind: recorded here, sailed on worker threads, never more than --jobs at once.
func _run_kind(id: StringName) -> Array[Run]:
	var runs: Array[Run] = []
	var tasks: Array[int] = []
	var jobs: int = int(_args.get("jobs", maxi(OS.get_processor_count() - 3, 1)))
	var first: int = int(_args.get("first", 1))
	for s: int in range(first, first + int(_args.get("seeds", 20))):
		while tasks.size() >= jobs:
			for t: int in tasks.duplicate():
				if WorkerThreadPool.is_task_completed(t):
					WorkerThreadPool.wait_for_task_completion(t)
					tasks.erase(t)
			OS.delay_msec(20)
		var run: Run = _record_run(id, s)
		run.check = s == first
		runs.append(run)
		tasks.append(WorkerThreadPool.add_task(run.sail_all.bind(COURSES)))
	for t: int in tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	return runs


## The wind as World builds it for a Cruise start, in this kind's weather, recorded for LONGEST_S.
func _record_run(id: StringName, seed_no: int) -> Run:
	var wind_seed: int = seed_no * 1000
	var run := Run.new()
	run.kind = id
	run.seed_no = seed_no
	run.boat = _boat
	run.sea = _sea
	run.wind = Wind.new(wind_seed, deg_to_rad(FROM_DEG), 10.0 * KN)
	run.wind.config = run.wind.config.duplicate() as WindConfig  # threads sharing one are slow
	run.wind.config.pattern_drift = float(_args.get("drift", run.wind.config.pattern_drift))
	Wind.main = run.wind
	if str(_args.get("islands", "1")) != "0":
		run.map = WindMap.new()
		run.map.set_seed(wind_seed)
		run.map.load(_region.wind_map_path, _region)
		RegionLoader.wind_map = run.map
		RegionLoader.attach_wind(run.wind)
		run.flow = RegionLoader.attach_island_flow(run.wind)
	run.wind.attach_pattern(WindPattern.new(run.wind.config, wind_seed + 20))
	var weather := Weather.new()
	for k: WeatherKind in weather.kinds.values():
		weather.kinds[k.id] = _tuned(k)
	weather.set_kind_now(id, FROM_DEG)
	if run.flow != null:
		run.flow.skip_ahead()
	_step(run, WARM_UP_S)
	var plan: bool = _args.has("plan")
	if str(_args.get("bend", "1")) != "0":
		run.set_slices(60.0 if plan else Run.SLICE_MAX_S)  # with --plan rougher weather may follow
	if plan:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed_no, "start"])
		Clock.set_start(0, 8.0 + rng.randf() * Clock.config.weather_step_game_h)
		weather.setup(rng.randi(), _region)
	run.record()
	for i: int in roundi(LONGEST_S / Run.TICK_S) + Run.LEAD:
		_step(run, Run.TICK_S, weather if plan else null)
		run.record()
	weather.free()
	var fields: Array[Callable] = run.wind.extra_fields.duplicate()
	RegionLoader.detach_wind()  # the next run takes the loader's place; this wind keeps its layers
	run.wind.extra_fields = fields
	return run


func _step(run: Run, seconds: float, weather: Weather = null) -> void:
	for i: int in roundi(seconds / DT):
		if weather != null:
			Clock.advance(DT)
			weather.tick(DT)
		run.wind.step(DT)
		if run.flow != null:
			run.flow.step(DT)


## The courses with room around them for the routes.
func _courses_rect() -> Rect2:
	var r := Rect2(COURSES[0][1], Vector2.ZERO)
	for c: Array in COURSES:
		r = r.expand(c[1]).expand(c[2])
	return r.grow(ROOM_M)


func _grid_check(id: StringName, run: Run) -> String:
	run.turn_errors.sort()
	run.speed_errors.sort()
	var n: int = run.turn_errors.size()
	var out: String = "- %s, every %.0f s, %d points:" % [id, run.slice_s, n]
	for q: int in [50, 95]:
		var i: int = n * q / 100
		var speed: float = run.speed_errors[i] * 100.0
		out += " %dth percentile %.1f deg, %.1f%%;" % [q, run.turn_errors[i], speed]
	return out.trim_suffix(";")


## A copy of k with the command line's bend and life.
func _tuned(k: WeatherKind) -> WeatherKind:
	var out: WeatherKind = k.duplicate() as WeatherKind
	if _args.has("bend"):
		out.pattern_bend_deg = Vector2.ONE * float(_args["bend"])
	out.pattern_bend_deg *= float(_args.get("bend_k", 1.0))
	out.pattern_life_min *= float(_args.get("life_k", 1.0))
	return out


func _print_row(id: StringName, runs: Array[Run], course: int) -> void:
	var saved := PackedFloat32Array()
	var sums := {}
	var worthwhile: int = 0
	var foresight: float = 0.0
	for run: Run in runs:
		var r: Dictionary = run.out[course]
		for key: String in r:
			if key != "course":
				sums[key] = float(sums.get(key, 0.0)) + float(r[key]) / runs.size()
		var s: float = 100.0 * (1.0 - r["reader"] / r["straight"])
		saved.append(s)
		worthwhile += 1 if s >= 5.0 else 0
		foresight += 100.0 * (1.0 - r["foresight"] / r["straight"]) / runs.size()
		if maxf(r["straight"], r["reader"]) > LONGEST_S:
			push_warning("seed %d sailed past the end of the recorded wind" % run.seed_no)
		if _args.has("runs"):
			print("  seed %d saved %.1f%% %s" % [run.seed_no, s, r])
	saved.sort()
	var mean: float = 0.0
	for s: float in saved:
		mean += s / saved.size()
	print(
		(
			"| %s | %s | %.1f%% | %.1f%% | %.1f%% | %d%% | %.1f%% | %.0f | %.1f / %.1f / %.1f |"
			% [
				id,
				COURSES[course][0],
				mean,
				saved[0],
				saved[-1],
				roundi(100.0 * worthwhile / saved.size()),
				foresight,
				sums["straight"] / 60.0,
				sums["straight_turns"],
				sums["reader_turns"],
				sums["foresight_turns"],
			]
		)
	)
