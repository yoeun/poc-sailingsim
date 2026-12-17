extends GutTest
## Issue #120: islands bend the wind and shed swirls (IslandFlow), on the Calder Islands region in 11 kn
## from 075°, gustiness 0 and pattern bend 0 unless a test says otherwise.

const KN: float = 0.514444
const SEED: int = 4242
const FROM_DEG: float = 75.0
const KINDS: Array[String] = ["sunny", "partly_cloudy", "cloudy", "rain", "stormy", "hurricane"]

var _r: RegionData
var _flow: IslandFlow


func before_all() -> void:
	_r = RegionLoader.load_region(RegionIndex.default_path())


func before_each() -> void:
	if RegionLoader.region() != _r:
		RegionLoader.load_data(_r)
	_set_wind()


func after_all() -> void:
	_flow = null
	RegionLoader.clear()
	Wind.main = null


## The main wind with the pattern (bend and along given), the wind map and the island flow.
func _set_wind(kn: float = 11.0, bend_deg: float = 0.0, along: float = 1.0) -> void:
	RegionLoader.detach_wind()
	Wind.main = Wind.new(SEED, deg_to_rad(FROM_DEG), kn * KN, 0.0)
	RegionLoader.attach_wind(Wind.main)
	_flow = RegionLoader.attach_island_flow(Wind.main)
	var pat := WindPattern.new(Wind.main.config, SEED)
	pat.set_now({"bend_deg": bend_deg, "size_m": 1500.0, "life_s": 900.0, "along": along})
	Wind.main.attach_pattern(pat)


func _step(seconds: float) -> void:
	Wind.main.step(seconds)
	_flow.step(seconds)


func _dir(bearing_deg: float) -> Vector2:
	var b: float = deg_to_rad(bearing_deg)
	return Vector2(sin(b), -cos(b))


## Degrees the wind at p is turned from the main wind, clockwise positive.
func _turn_deg(p: Vector2) -> float:
	return rad_to_deg(angle_difference(Wind.main.main_from(), Wind.main.speed_from_at(p).y))


## Metres from the island's centre to its last land along a bearing.
func _shore_m(d: IslandData, bearing_deg: float) -> float:
	var shore: float = 0.0
	for i: int in ceili(d.radius_m * 2.0 / 5.0):
		if Seabed.is_land(d.position + _dir(bearing_deg) * (i * 5.0)):
			shore = i * 5.0
	return shore


## Turns over the water within 600 m of Mount Ashby's shore, on the bearings lo..hi (degrees right
## of the wind's eye).
func _ashby_turns(lo: int, hi: int) -> Array[float]:
	var d: IslandData = _r.island(&"mount_ashby")
	var out: Array[float] = []
	for b: int in range(lo, hi + 1, 5):
		var shore: float = _shore_m(d, FROM_DEG + b)
		for off: int in range(25, 601, 25):
			var p: Vector2 = d.position + _dir(FROM_DEG + b) * (shore + off)
			if _flow.harbour_fade(p) == 1.0 and not Seabed.is_land(p):
				out.append(_turn_deg(p))
	return out


## Left and right for somebody on the island who looks into the wind, near Mount Ashby's shore;
## the bend weakens farther out and is gone past the shore bend's end (5 R, R = 1.15 x radius).
## The fade with Mount Ashby alone, because the walks also cross Blue Lagoon and its harbours' calm.
func test_shore_bends_both_ways() -> void:
	var left_deg: float = _ashby_turns(-100, -10).max()
	var right_deg: float = _ashby_turns(10, 100).min()
	gut.p("Mount Ashby's flanks: left %.1f deg, right %.1f deg" % [left_deg, right_deg])
	assert_gt(left_deg, 15.0)
	assert_lt(right_deg, -15.0)
	var d: IslandData = _r.island(&"mount_ashby")
	var alone := RegionData.new()
	alone.islands = [d]
	var flow := IslandFlow.new(alone, Wind.main)
	var big_r: float = 1.15 * d.radius_m
	var v: Vector2 = _dir(FROM_DEG + 180.0) * Wind.main.base_speed
	Wind.main.velocity_at(d.position)  # sets main_speed
	for b: int in [-45, 45]:
		var turns: Array[float] = []
		for r: float in [1.5, 3.0, 5.5]:
			var p: Vector2 = d.position + _dir(FROM_DEG + b) * r * big_r
			turns.append(absf(rad_to_deg(v.angle_to(flow.field(p, 0.0, v)))))
		gut.p(
			(
				"bearing %d: %.2f, %.2f, %.3f deg at 1.5, 3 and 5.5 R"
				% [b, turns[0], turns[1], turns[2]]
			)
		)
		assert_gt(turns[0], turns[1], "%d: weaker farther out" % b)
		assert_gt(turns[1], 1.0, "%d: still bent at 3 R" % b)
		assert_almost_eq(turns[2], 0.0, 1e-4, "%d: gone past 5 R" % b)


## Every dock, mooring (marks, and the buoys the islands build) and anchorage of a region.
func _harbours(r: RegionData, islands: Array[Island]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for d: DockData in r.docks:
		out.append(d.position)
		out.append(d.approach_point)
		for b: Transform3D in d.berths:
			out.append(Vector2(b.origin.x, b.origin.z))
	for a: AnchorageData in r.anchorages:
		out.append(a.position)
	for m: MarkData in r.marks:
		if m.kind == MarkData.Kind.MOORING:
			out.append(m.position)
	for isl: Island in islands:
		out.append_array(isl.mooring_points())
	return out


## The strict limit of the spec (1 + 0.6 x along of the main wind's speed) on the whole wind
## (pattern at its strongest bend, wind map and islands), over the islands' waters and at every
## harbour, through 10 minutes of the swirls moving.
func test_speed_limit() -> void:
	var pts: Array[Vector2] = _harbours(_r, [])
	for y: int in range(-4000, 4001, 400):
		for x: int in range(-4000, 4001, 400):
			pts.append(Vector2(x, y))
	for id: String in KINDS:
		var k: WeatherKind = load("res://data/weather/%s.tres" % id)
		_set_wind(k.wind_kn, k.pattern_bend_deg.y, k.pattern_along)
		var limit: float = 1.0 + 0.6 * k.pattern_along
		assert_almost_eq(_flow.limit(), limit, 1e-6)
		var top: float = 0.0
		var over: int = 0
		for i: int in 6:
			for p: Vector2 in pts:
				var speed: float = Wind.main.velocity_at(p).length()
				if speed > Wind.main.main_speed * limit + 0.01:
					over += 1
				top = maxf(top, speed / Wind.main.main_speed)
			_step(120.0)
		gut.p("%s: %.2f of %.2f" % [id, top, limit])
		assert_eq(over, 0, "%s: points over the limit" % id)
