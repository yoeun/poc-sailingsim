class_name IslandFlow
extends RefCounted
## Islands bend the wind and shed swirls (#120), on top of the baked WindMap. Around each island the
## air follows the flow past a cylinder; behind the higher ones two slow swirls turn against each
## other, so the air between them runs back toward the island. All of it fades out near docks,
## moorings and anchorages. Also keeps the wind after the pattern, the WindMap and this layer within
## limit() times the main wind. Used as a Wind.extra_fields callable after the WindMap
## (RegionLoader.attach_island_flow).

const CELL_M := 500.0  # side of a lookup square
const SWIRL_REACH := 4.0  # core radii beyond which a swirl (0.2% of its peak) is left out
const PEAK_SAMPLES := 12  # height samples from an island's centre to its radius, each way

var _cfg: WindConfig
var _wind: Wind
var _cells: Dictionary[Vector2i, Cell] = {}  # only squares with something in them
var _swirls: Array[Swirl] = []
var _from: float = 0.0  # radians, the wind direction the swirls lie behind their islands in
var _swirls_t: float = NAN  # wind time the swirls were last placed for; NAN = place them again


## What can touch one lookup square.
class Cell:
	extends RefCounted
	var shores: Array[Shore] = []
	var swirls: Array[Swirl] = []
	var harbours: Array[Vector2] = []
	var anchorages: Array[Vector2] = []  # #120: a smaller calm, so a lee's swirls still show


## The flow around one island: that past a cylinder of radius R.
class Shore:
	extends RefCounted
	var centre := Vector2.ZERO
	var r2: float = 0.0  # R²
	var ease: float = 0.0  # from here out to the reach the bend eases to nothing, m
	var reach: float = 0.0
	var ease2: float = 0.0
	var reach2: float = 0.0
	var strength: float = 0.0  # at R, fraction of the local wind


## One of an island's two swirls.
class Swirl:
	extends RefCounted
	var island := Vector2.ZERO  # the island's centre
	var radius: float = 0.0  # the island's
	var side: float = 1.0  # 1 = right of the centre line, looking downwind, −1 = left
	var peak: float = 0.0  # mean top speed, fraction of base speed
	var core: float = 0.0  # radius of the top speed, m
	var falloff: float = 0.0  # 1 / (2 core²)
	var reach2: float = 0.0
	var phases := Vector3.ZERO  # strength, along, across
	# now:
	var centre := Vector2.ZERO
	var spin: float = 0.0  # clockwise speed per metre from the centre, per m/s of base speed


func _init(region: RegionData, wind: Wind) -> void:
	_wind = wind
	_cfg = wind.config
	_from = wind.base_from
	for i in region.islands.size():
		_add_island(region.islands[i], i)
	for d: DockData in region.docks:
		add_harbour(d.position)
		for b: Transform3D in d.berths:
			add_harbour(Vector2(b.origin.x, b.origin.z))
	for a: AnchorageData in region.anchorages:
		add_anchorage(a.position)
	for m: MarkData in region.marks:
		if m.kind == MarkData.Kind.MOORING:
			add_harbour(m.position)


## Keeps the island flow away from p: a dock, a mooring or an anchorage.
func add_harbour(p: Vector2) -> void:
	for c: Cell in _cells_within(p, _cfg.island_fade_to_m):
		if not c.harbours.has(p):
			c.harbours.append(p)


## Keeps the island flow away from an anchorage, closer in than from a harbour
## (WindConfig.anchorage_fade_from_m, anchorage_fade_to_m): room to swing at anchor, while the
## swirls of a lee that holds an anchorage still show.
func add_anchorage(p: Vector2) -> void:
	for c: Cell in _cells_within(p, _cfg.anchorage_fade_to_m):
		if not c.anchorages.has(p):
			c.anchorages.append(p)


## Turns the swirls' own wind direction toward the main wind's, slowly. Call after Wind.step().
func step(dt: float) -> void:
	var most: float = deg_to_rad(_cfg.swirl_turn_deg_s) * dt
	var diff: float = angle_difference(_from, _wind.base_from)
	_from = wrapf(_from + clampf(diff, -most, most), 0.0, TAU)
	_swirls_t = NAN


## Skip time: the swirls lie in the main wind's direction at once.
func skip_ahead() -> void:
	_from = _wind.base_from
	_swirls_t = NAN


## The wind direction (from, radians) the swirls lie in now.
func swirl_from() -> float:
	return _from


## 0 within WindConfig.island_fade_from_m of a harbour (anchorage_fade_from_m of an anchorage), 1
## from island_fade_to_m (anchorage_fade_to_m).
func harbour_fade(p: Vector2) -> float:
	var c: Cell = _cells.get(Vector2i((p / CELL_M).floor()))
	return 1.0 if c == null else _fade_in(c, p)


## The most the pattern, the WindMap and this layer together may make of the main wind's speed.
func limit() -> float:
	var along: float = 1.0 if _wind.pattern == null else _wind.pattern.along()
	return 1.0 + _cfg.wind_limit_gain * along


## The Wind.extra_fields callable: v bent by the shores, the swirls added, the speed limited.
func field(p: Vector2, t: float, v: Vector2) -> Vector2:
	if v == Vector2.ZERO:
		return v
	var out: Vector2 = v
	var c: Cell = _cells.get(Vector2i((p / CELL_M).floor()))
	if c != null:
		var fade: float = _fade_in(c, p)
		if fade > 0.0:
			out += _added(c, p, t, v) * fade
	var cap: float = _wind.main_speed * limit()
	return out if out.length_squared() <= cap * cap else out.limit_length(cap)


func to_dict() -> Dictionary:
	return {"swirl_from": WindPattern._enc(_from)}


## Restores to_dict(); without a usable direction the swirls start in the main wind's.
func from_dict(d: Dictionary) -> void:
	_from = wrapf(WindPattern._dec(d.get("swirl_from"), _wind.base_from), 0.0, TAU)
	_swirls_t = NAN


## The velocity all shores and swirls of a square add to v at p.
func _added(c: Cell, p: Vector2, t: float, v: Vector2) -> Vector2:
	var out := Vector2.ZERO
	for s in c.shores:
		var q: Vector2 = p - s.centre
		var d2: float = q.length_squared()
		if d2 < s.reach2 and d2 > 0.0:
			var k: float = s.strength * minf(1.0, s.r2 / d2)
			if d2 > s.ease2:
				k *= 1.0 - smoothstep(s.ease, s.reach, sqrt(d2))
			out += (v - q * (2.0 * v.dot(q) / d2)) * k
	if c.swirls.is_empty():
		return out
	if t != _swirls_t:
		_place_swirls(t)
	var around := Vector2.ZERO
	for s in c.swirls:
		var q: Vector2 = p - s.centre
		var d2: float = q.length_squared()
		if d2 < s.reach2:
			around += Vector2(-q.y, q.x) * (s.spin * exp(-d2 * s.falloff))
	return out + around * _wind.base_speed


func _fade_in(c: Cell, p: Vector2) -> float:
	var fade: float = 1.0
	if not c.harbours.is_empty():
		fade = _fade_near(c.harbours, p, _cfg.island_fade_from_m, _cfg.island_fade_to_m)
	if not c.anchorages.is_empty() and fade > 0.0:
		var a: float = _fade_near(
			c.anchorages, p, _cfg.anchorage_fade_from_m, _cfg.anchorage_fade_to_m
		)
		fade = minf(fade, a)
	return fade


## 0 within from_m of the nearest of points, 1 from to_m, smooth between.
static func _fade_near(points: Array[Vector2], p: Vector2, from_m: float, to_m: float) -> float:
	var d2: float = to_m * to_m
	for h in points:
		d2 = minf(d2, p.distance_squared_to(h))
	if d2 >= to_m * to_m:
		return 1.0
	if d2 <= from_m * from_m:
		return 0.0
	return smoothstep(from_m, to_m, sqrt(d2))


## Every swirl's place and strength at wind time t. They wander as sines of t, so they never jump.
func _place_swirls(t: float) -> void:
	_swirls_t = t
	var down := Vector2(sin(_from + PI), -cos(_from + PI))
	var right := Vector2(-down.y, down.x)
	var strength_w: float = TAU / _cfg.swirl_strength_period_s
	var along_w: float = TAU / _cfg.swirl_along_period_s
	var across_w: float = TAU / _cfg.swirl_across_period_s
	for s in _swirls:
		var along: float = (
			_cfg.swirl_along + _cfg.swirl_along_wander * sin(t * along_w + s.phases.y)
		)
		var across: float = (
			_cfg.swirl_across + _cfg.swirl_across_wander * sin(t * across_w + s.phases.z)
		)
		s.centre = s.island + (down * along + right * (across * s.side)) * s.radius
		var peak: float = s.peak * (1.0 + _cfg.swirl_vary * sin(t * strength_w + s.phases.x))
		s.spin = -s.side * peak * exp(0.5) / s.core  # the right one turns against the clock


func _add_island(d: IslandData, index: int) -> void:
	var weight: float = clampf(
		_peak_height(d) / _cfg.island_full_height_m, _cfg.island_min_weight, 1.0
	)
	if d.radius_m <= _cfg.island_small_radius_m:
		weight *= _cfg.island_small_factor
	var sh := Shore.new()
	var big_r: float = _cfg.shore_radius_k * d.radius_m
	var reach: float = _cfg.shore_reach * big_r
	sh.centre = d.position
	sh.r2 = big_r * big_r
	sh.ease = _cfg.shore_ease_from * big_r
	sh.reach = reach
	sh.ease2 = sh.ease * sh.ease
	sh.reach2 = reach * reach
	sh.strength = _cfg.shore_strength * weight
	for c: Cell in _cells_within(d.position, reach):
		c.shores.append(sh)
	if weight < _cfg.swirl_min_weight:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_wind.seed_value(), index])
	var phases := Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU
	var core: float = maxf(_cfg.swirl_core_min_m, _cfg.swirl_core_k * d.radius_m)
	var farthest: float = (
		Vector2(
			_cfg.swirl_along + _cfg.swirl_along_wander, _cfg.swirl_across + _cfg.swirl_across_wander
		)
		. length()
	)
	for side: float in [-1.0, 1.0]:
		var s := Swirl.new()
		s.island = d.position
		s.radius = d.radius_m
		s.side = side
		s.peak = _cfg.swirl_strength * weight
		s.core = core
		s.falloff = 0.5 / (core * core)
		s.reach2 = pow(SWIRL_REACH * core, 2.0)
		s.phases = phases
		_swirls.append(s)
		for c: Cell in _cells_within(d.position, farthest * d.radius_m + SWIRL_REACH * core):
			c.swirls.append(s)
		# the other side runs out of step: a third to two thirds of a period later
		phases += Vector3(1, 1, 1) * TAU / 3.0
		phases += Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU / 3.0


## The highest ground sampled within the island's radius, m above mean sea level.
static func _peak_height(d: IslandData) -> float:
	var top: float = 0.0
	for y in range(-PEAK_SAMPLES, PEAK_SAMPLES + 1):
		for x in range(-PEAK_SAMPLES, PEAK_SAMPLES + 1):
			var q: Vector2 = Vector2(x, y) / PEAK_SAMPLES
			if q.length_squared() <= 1.0:
				top = maxf(top, IslandShapes.height(d.type, d, d.position + q * d.radius_m))
	return top


## The lookup squares (made when missing) with a point within dist of p.
func _cells_within(p: Vector2, dist: float) -> Array[Cell]:
	var out: Array[Cell] = []
	var lo := Vector2i(((p - Vector2(dist, dist)) / CELL_M).floor())
	var hi := Vector2i(((p + Vector2(dist, dist)) / CELL_M).floor())
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var corner: Vector2 = Vector2(x, y) * CELL_M
			var nearest: Vector2 = p.clamp(corner, corner + Vector2(CELL_M, CELL_M))
			if nearest.distance_squared_to(p) > dist * dist:
				continue
			var key := Vector2i(x, y)
			if not _cells.has(key):
				_cells[key] = Cell.new()
			out.append(_cells[key])
	return out
