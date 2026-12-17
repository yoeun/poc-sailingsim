class_name WindLines
extends RefCounted
## Chart underlay (#53, #120): the wind as short streaks that flow with it, so bends, strong streaks
## and the light air behind islands show. Each streak fades in, travels, fades out and starts again
## elsewhere; its head is the strongest part and its tail is where the head has been. Next to the
## main wind's streaks, stronger wind's are longer, faster, broader and more opaque, and lighter
## wind's are shorter, slower, thinner and fainter, as much in a light breeze as in a storm. Two
## limits: the lightest air still moves fast enough for a short tail that shows its direction, and
## when the main wind's own tail would be long, as in a gale, every tail is drawn shorter and paler
## by the same amount. Light air gets more streaks. Streaks belong to the map: panning and zooming
## leave them in place and only fill the uncovered part. They move in real time, at a speed for
## looks.
##
## The wind comes from Wind.main.velocity_at, sampled on a grid over the view (Grid) that is renewed
## a part at a time. Use `draw` as a ChartView underlay, call `tick` every frame and `restart` when
## the chart opens.

const KN: float = 0.514444
const POINTS: int = 4  # per streak: the head and the places it passed
const DROP_S: float = ChartStyle.STREAK_TAIL_S / (POINTS - 2)  # between two tail points
const MAX_STEP_S: float = 0.1  # longer frames are taken in steps
const MAX_FRAME_S: float = 5.0  # after a longer one the streaks start over
const LEAST_MAIN_MPS: float = 1.0  # a lighter main wind counts as this when compared with
## A streak looks up its wind, the shore ahead and the view's edge every so many steps, in turns.
const SAMPLE_EVERY: int = 4
const CALM_MPS: float = 0.01
const CANDIDATES: int = 6  # places tried for a new streak; the least crowded one wins
const CROWD: float = 5.0  # mean number of streaks in a square of the crowd count
const WATER_SAMPLES: int = 2  # points each way that tell how much of a crowd square is water
const JUMP: float = 1.6  # a zoom by more than this at once starts over
const QUAD: Array[int] = [0, 1, 2, 1, 3, 2]  # corners of one tail segment's two triangles
const SEED: int = 120  # its own random numbers, never the game's

static var _soft: ImageTexture

var enabled: bool = true:
	set(v):
		if v and not enabled:
			restart()
		enabled = v

var _rng := RandomNumberGenerator.new()
var _grid := Grid.new()
var _wind: Wind  # the wind the streaks were made for; null = start over
# The view the streaks were last fitted to:
var _size := Vector2.ZERO
var _m_per_px: float = 1.0
var _rotation: float = 0.0
var _to_view := Transform2D.IDENTITY
var _to_world := Transform2D.IDENTITY
var _area := Rect2()  # view pixels: the view and one grid cell around it, where the streaks live

var _count: int = 0
## World points, POINTS per streak, used as a ring. The newest point (_head) and the times the others
## were left behind (_dropped) are the same for all streaks.
var _points := PackedVector2Array()
var _head: int = 0
var _dropped := PackedFloat64Array()  # _now then
var _now: float = 0.0
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _wind_here := PackedVector2Array()  # m/s, at the head
var _strength := PackedFloat32Array()  # opacity of the head for that wind, 0 in a calm
var _width := PackedFloat32Array()  # view pixels, of the head for that wind
var _glow := PackedFloat32Array()  # opacity of the head now, fading in and out included
var _share := PackedFloat32Array()  # what it counts for in the crowd count, up to 1
var _step: int = 0
var _least_mps: float = 0.0  # lighter air moves its streaks as fast as this wind would
var _ashore := PackedByteArray()  # 1 = born on land, where the view has no water: never shown

## Streaks per square of the view, so new ones go where there are few.
var _crowd := PackedFloat32Array()
var _crowd_n := Vector2i.ONE
var _crowd_px: float = 1.0
var _water := PackedFloat32Array()  # the part of each square that is water, 0..1

## What draw() hands over, four lists kept from frame to frame, with room for every streak.
var _corners := PackedVector2Array()
var _colors := PackedColorArray()
var _drawn: int = 0  # corners in use
var _triangles := PackedInt32Array()
var _edge_uv := PackedVector2Array()


## The wind on a world grid that covers the view, interpolated between its points.
class Grid:
	extends RefCounted
	const RENEW_S: float = 0.9  # every point is sampled again within this time
	const CELL_RANGE := Vector2(0.8, 1.25)  # cells this many times the wanted size are kept

	var _v := PackedVector2Array()
	var _cell: float = 1.0  # m
	var _first := Vector2i.ZERO  # the first point, in cells from the world's origin
	var _n := Vector2i.ZERO
	var _next: int = 0  # the point to sample next

	func clear() -> void:
		_n = Vector2i.ZERO
		_v.clear()

	## Makes the grid cover the world rectangle r with cells of about cell metres. Ground it already
	## covered keeps its wind; only new ground is sampled.
	func cover(r: Rect2, cell: float) -> void:
		var old := Grid.new()
		old._v = _v
		old._cell = _cell
		old._first = _first
		old._n = _n
		if _n.x == 0 or _cell < cell * CELL_RANGE.x or _cell > cell * CELL_RANGE.y:
			_cell = cell
		var first := Vector2i((r.position / _cell).floor())
		var last := Vector2i((r.end / _cell).ceil())
		var known := Rect2i(_first, _n)
		var same: bool = _cell == old._cell
		if same and known.has_point(first) and known.has_point(last):
			return
		_first = first
		_n = last - first + Vector2i.ONE
		_v = PackedVector2Array()
		if same:
			_shift(old, known.intersection(Rect2i(_first, _n)))
		else:
			_rescale(old)
		_next %= _v.size()

	## Takes the points of kept from old, and samples the others.
	func _shift(old: Grid, kept: Rect2i) -> void:
		for y: int in range(_first.y, _first.y + _n.y):
			if y < kept.position.y or y >= kept.end.y:
				_sample_row(y, _first.x, _first.x + _n.x)
				continue
			_sample_row(y, _first.x, kept.position.x)
			var at: int = (y - old._first.y) * old._n.x + kept.position.x - old._first.x
			_v.append_array(old._v.slice(at, at + kept.size.x))
			_sample_row(y, kept.end.x, _first.x + _n.x)

	func _sample_row(y: int, from_x: int, to_x: int) -> void:
		for x: int in range(from_x, to_x):
			_v.append(Wind.main.velocity_at(Vector2(x, y) * _cell))

	## Other cells than old's: its wind between its points where it has any, until renewed.
	func _rescale(old: Grid) -> void:
		var ground := Rect2()
		if old._n.x > 0:
			ground = Rect2(old._first, old._n - Vector2i.ONE)
			ground = Rect2(ground.position * old._cell, ground.size * old._cell)
		_v.resize(_n.x * _n.y)
		for i: int in _v.size():
			var p: Vector2 = Vector2(_corner(i)) * _cell
			_v[i] = old.at(p) if ground.has_point(p) else Wind.main.velocity_at(p)

	## Samples the next points again, as many as a frame of dt seconds is due.
	func renew(dt: float) -> void:
		var size: int = _v.size()
		for i: int in mini(size, ceili(size * dt / RENEW_S)):
			_v[_next] = Wind.main.velocity_at(Vector2(_corner(_next)) * _cell)
			_next = (_next + 1) % size

	## Point i in cells from the world's origin.
	func _corner(i: int) -> Vector2i:
		@warning_ignore("integer_division")
		return _first + Vector2i(i % _n.x, i / _n.x)

	func at(p: Vector2) -> Vector2:
		var w: int = _n.x
		var fx: float = clampf(p.x / _cell - _first.x, 0.0, w - 1.001)
		var fy: float = clampf(p.y / _cell - _first.y, 0.0, _n.y - 1.001)
		var x: int = int(fx)
		var y: int = int(fy)
		var i: int = y * w + x
		fx -= x
		return _v[i].lerp(_v[i + 1], fx).lerp(_v[i + w].lerp(_v[i + w + 1], fx), fy - y)


func _init() -> void:
	_rng.seed = SEED


## Starts over at the next draw, with streaks of every age all over the view.
func restart() -> void:
	_wind = null


## Moves the streaks by a frame. They stand still while the game is paused.
func tick(delta: float) -> void:
	if not enabled or _wind == null or _wind != Wind.main or Clock.paused:
		return
	if delta > MAX_FRAME_S:
		restart()
		return
	_grid.renew(delta)
	var left: float = delta
	while left > 0.0:
		_advance(minf(left, MAX_STEP_S))
		left -= MAX_STEP_S


## The streaks to be seen, each from tail to head in view pixels (tests).
func streaks(view: ChartView) -> Array[PackedVector2Array]:
	_follow(view)
	var out: Array[PackedVector2Array] = []
	var trail: PackedInt32Array = _trail()
	var cut: float = _tail_cut(trail)
	for i: int in _count:
		if _glow[i] <= 0.0:
			continue
		var s := PackedVector2Array()
		for k: int in trail:
			s.append(_points[i * POINTS + k])
		s[-1] = s[-2].lerp(s[-1], cut)
		var scale: float = _tail_scale()
		for k: int in s.size():
			s[k] = s[0] + (s[k] - s[0]) * scale
		s.reverse()
		out.append(_to_view * s)
	return out


## Draws every streak as a wedge, broad and opaque at the head, thin and clear at the end of the
## tail, with soft edges from the texture. All of them are one batch, in world coordinates.
func draw(view: ChartView) -> void:
	if not enabled:
		return
	_follow(view)
	if _count == 0:
		return
	var trail: PackedInt32Array = _trail()
	var cut: float = _tail_cut(trail)
	var scale: float = _tail_scale()
	var short: bool = scale < 1.0
	var pale: float = lerpf(1.0, scale, ChartStyle.STREAK_LONG_FADE)
	var fade := PackedFloat32Array()  # opacity along the tail, part of the head's
	var taper := PackedFloat32Array()  # world metres to each side per pixel of the head's width
	for k: int in POINTS:
		var back: float = clampf(_ago(trail, k) / ChartStyle.STREAK_TAIL_S, 0.0, 1.0)
		fade.append((1.0 - back) * pale)
		taper.append(lerpf(1.0, ChartStyle.STREAK_END, back) * _m_per_px)  # the soft edge included
	var c: Color = ChartStyle.WIND_LINE
	var last: int = POINTS - 1
	var n: int = 0
	for i: int in _count:
		var glow: float = _glow[i]
		if glow <= 0.0:
			continue
		var base: int = i * POINTS
		var head: Vector2 = _points[base + _head]
		var end: Vector2 = _points[base + trail[-2]].lerp(_points[base + trail[-1]], cut)
		var side: Vector2 = (head - end).normalized().orthogonal()
		side *= _width[i]
		for k: int in POINTS:
			var p: Vector2 = end if k == last else _points[base + trail[k]]
			if short:
				p = head + (p - head) * scale
			var out: Vector2 = side * taper[k]
			_corners[n] = p - out
			_corners[n + 1] = p + out
			c.a = glow * fade[k]
			_colors[n] = c
			_colors[n + 1] = c
			n += 2
	for k: int in range(n, _drawn):
		_corners[k] = Vector2.ZERO  # left over from the last frame: no area
	_drawn = n
	if n == 0:
		return
	var ci: Control = view.canvas()
	ci.draw_set_transform_matrix(_to_view)
	RenderingServer.canvas_item_add_triangle_array(
		ci.get_canvas_item(),
		_triangles,
		_corners,
		_colors,
		_edge_uv,
		PackedInt32Array(),
		PackedFloat32Array(),
		_soft_line().get_rid()
	)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## Makes room in the batch for _count streaks; which corners make a triangle never changes.
func _make_batch() -> void:
	var n: int = _count * POINTS * 2
	_drawn = 0
	_corners.resize(n)
	_corners.fill(Vector2.ZERO)
	_colors.resize(n)
	if _edge_uv.size() == n:
		return
	_edge_uv.resize(n)
	for i: int in n:
		_edge_uv[i] = Vector2(0.5, i % 2)
	_triangles.clear()
	for i: int in _count:
		for k: int in POINTS - 1:
			for corner: int in QUAD:
				_triangles.append((i * POINTS + k) * 2 + corner)


## Clear, opaque, opaque, clear across a line: twice as wide as the line looks, with soft edges.
static func _soft_line() -> Texture2D:
	if _soft == null:
		var img := Image.create_empty(1, 4, false, Image.FORMAT_RGBA8)
		for y: int in 4:
			img.set_pixel(0, y, Color(1.0, 1.0, 1.0, 1.0 if y in [1, 2] else 0.0))
		_soft = ImageTexture.create_from_image(img)
	return _soft


## How many times its real length every tail is drawn (#120). Up to STREAK_LONG_PX the main wind's
## own tail is drawn whole; of what it has beyond that, only STREAK_LONG_PART. One scale for all
## streaks, so stronger wind stays longer than the main wind's, while a gale does not cover the chart.
func _tail_scale() -> float:
	var main_px: float = _main_tail_px()
	if main_px <= ChartStyle.STREAK_LONG_PX:
		return 1.0
	var over: float = main_px - ChartStyle.STREAK_LONG_PX
	return (ChartStyle.STREAK_LONG_PX + over * ChartStyle.STREAK_LONG_PART) / main_px


## The length of the main wind's tail before _tail_scale(), view pixels.
func _main_tail_px() -> float:
	if _wind == null:
		return 0.0
	return _wind.base_speed / KN * ChartStyle.STREAK_PX_S_PER_KN * ChartStyle.STREAK_TAIL_S


## Sets the pace of the lightest air: the wind whose tail is drawn STREAK_MIN_PX long, m/s. Lighter
## air moves its streaks as fast as that: the tail follows the air's real path, long enough to show
## which way it goes.
func _set_pace() -> void:
	var px_s: float = ChartStyle.STREAK_MIN_PX / (_tail_scale() * ChartStyle.STREAK_TAIL_S)
	_least_mps = px_s / ChartStyle.STREAK_PX_S_PER_KN * KN


## The points of a tail, head first.
func _trail() -> PackedInt32Array:
	var out := PackedInt32Array()
	for k: int in POINTS:
		out.append(posmod(_head - k, POINTS))
	return out


## How long ago a head was at point k of its tail, s.
func _ago(trail: PackedInt32Array, k: int) -> float:
	return 0.0 if k == 0 else _now - _dropped[trail[k]]


## How far along its last segment a tail ends, 0..1.
func _tail_cut(trail: PackedInt32Array) -> float:
	if _count == 0:
		return 0.0
	var from: float = _ago(trail, POINTS - 2)
	var to: float = _ago(trail, POINTS - 1)
	return clampf((ChartStyle.STREAK_TAIL_S - from) / maxf(to - from, 1e-6), 0.0, 1.0)


# --- the view ---


## Fits the streaks to the view: they stay where they are on the map, and those that end up outside
## go to the ground that was not covered.
func _follow(view: ChartView) -> void:
	if Wind.main == null:
		_count = 0
		_wind = null
		return
	var to_view := Transform2D(
		view.rotation_rad, Vector2.ONE / view.m_per_px, 0.0, view.world_to_view(Vector2.ZERO)
	)
	var fresh: bool = (
		_wind != Wind.main
		or view.size != _size
		or not is_equal_approx(view.rotation_rad, _rotation)
	)
	if not fresh and to_view == _to_view:
		return
	var area := Rect2(Vector2.ZERO, view.size).grow(ChartStyle.STREAK_GRID_PX)
	var was: Rect2 = (to_view * _to_world) * _area  # what the streaks cover, in the new view
	var zoom: float = view.m_per_px / _m_per_px
	fresh = fresh or zoom > JUMP or zoom < 1.0 / JUMP or not was.intersects(area)
	_size = view.size
	_m_per_px = view.m_per_px
	_rotation = view.rotation_rad
	_to_view = to_view
	_to_world = to_view.affine_inverse()
	_area = area
	if fresh:
		_grid.clear()
	_grid.cover(_to_world * _area, ChartStyle.STREAK_GRID_PX * _m_per_px)
	if fresh:
		_fill()
	else:
		_spread(was)


## Starts all streaks, of every age and all over the view.
func _fill() -> void:
	_wind = Wind.main
	_set_pace()
	_count = mini(roundi(_area.get_area() / ChartStyle.STREAK_AREA_PX2), ChartStyle.STREAK_MAX)
	_points.resize(_count * POINTS)
	_age.resize(_count)
	_life.resize(_count)
	_glow.resize(_count)
	_wind_here.resize(_count)
	_strength.resize(_count)
	_width.resize(_count)
	_share.resize(_count)
	_make_batch()
	_ashore.resize(_count)
	_now = 0.0
	_head = 0
	_dropped.resize(POINTS)
	for k: int in range(1, POINTS):
		_dropped[POINTS - k] = -DROP_S * k
	_crowd_px = sqrt(CROWD * _area.get_area() / maxi(_count, 1))
	_crowd_n = Vector2i((_area.size / _crowd_px).ceil())
	_crowd.resize(_crowd_n.x * _crowd_n.y)
	_crowd.fill(0.0)
	_find_water()
	for i: int in _count:
		_start(i, _free_place(_area), true)


## Spreads the streaks over a view that moved; they covered the view rectangle was.
func _spread(was: Rect2) -> void:
	_count_crowd()
	_find_water()
	var both: Rect2 = was.intersection(_area)
	# The uncovered strips left, right, above and below, and the ground covered already. That one
	# needs more streaks after zooming in and fewer after zooming out.
	var parts: Array[Rect2] = [
		Rect2(_area.position, Vector2(both.position.x - _area.position.x, _area.size.y)),
		Rect2(both.end.x, _area.position.y, _area.end.x - both.end.x, _area.size.y),
		Rect2(both.position.x, _area.position.y, both.size.x, both.position.y - _area.position.y),
		Rect2(both.position.x, both.end.y, both.size.x, _area.end.y - both.end.y),
		both,
	]
	var weights := PackedFloat32Array()
	for r: Rect2 in parts:
		weights.append(r.get_area())
	weights[-1] *= maxf(0.0, 1.0 - _area.get_area() / was.get_area())
	var keep: float = was.get_area() / _area.get_area()
	for i: int in _count:
		if _area.has_point(_to_view * _points[i * POINTS + _head]) and _rng.randf() <= keep:
			continue
		var r: Rect2 = parts[_rng.rand_weighted(weights)]
		_start(i, _free_place(r), true)


# --- the streaks ---


func _advance(dt: float) -> void:
	var from: int = _head
	if _now - _dropped[posmod(_head - 1, POINTS)] >= DROP_S:
		_dropped[_head] = _now
		_head = (_head + 1) % POINTS
		_count_crowd()
	_now += dt
	_set_pace()
	var step: float = _metres_per_mps() * dt
	_step += 1
	var fade: float = ChartStyle.STREAK_FADE_S
	# In turns: the wind where it is, and it ends at the shore or the view's edge it would be past at
	# its next turn.
	var ahead: float = step * SAMPLE_EVERY
	for i: int in range(_step % SAMPLE_EVERY, _count, SAMPLE_EVERY):
		if _ashore[i] == 1:
			continue
		var p: Vector2 = _points[i * POINTS + from]
		if not _area.has_point(_to_view * p):
			_life[i] = 0.0
			continue
		_feel(i, p)
		if Seabed.bottom_code(p + _wind_here[i] * ahead) == Seabed.CODE_LAND:
			_wind_here[i] = Vector2.ZERO
			_life[i] = minf(_life[i], _age[i] + dt + fade)
	for i: int in _count:
		var age: float = _age[i] + dt
		var life: float = _life[i]
		if age >= life:
			_start(i, _free_place(_area), false)
			continue
		_age[i] = age
		var at: int = i * POINTS
		if _ashore[i] == 0:
			_points[at + _head] = _points[at + from] + _wind_here[i] * step
			_glow[i] = _strength[i] * clampf(minf(age, life - age) / fade, 0.0, 1.0)
		else:
			_points[at + _head] = _points[at + from]


## Map metres a streak covers per second for each m/s of wind.
func _metres_per_mps() -> float:
	return ChartStyle.STREAK_PX_S_PER_KN / KN * _m_per_px


## Streak i meets the wind at world point p: how bold it is follows from that wind's speed next to
## the main wind's.
func _feel(i: int, p: Vector2) -> void:
	var v: Vector2 = _grid.at(p)
	var speed: float = v.length()
	if speed < CALM_MPS:
		_wind_here[i] = v
		_strength[i] = 0.0
		_share[i] = ChartStyle.STREAK_LEAST_SHARE
		return
	_wind_here[i] = v if speed >= _least_mps else v * (_least_mps / speed)  # as _paced()
	var ratio: float = speed / maxf(_wind.base_speed, LEAST_MAIN_MPS)
	_share[i] = clampf(ratio, ChartStyle.STREAK_LEAST_SHARE, 1.0)
	var at: Vector3 = ChartStyle.STREAK_RATIO
	var opacity: Vector3 = ChartStyle.STREAK_OPACITY
	var width: Vector3 = ChartStyle.STREAK_HEAD_PX
	if ratio < at.y:
		var t: float = maxf((ratio - at.x) / (at.y - at.x), 0.0)
		_strength[i] = lerpf(opacity.x, opacity.y, t)
		_width[i] = lerpf(width.x, width.y, t)
	else:
		var t: float = minf((ratio - at.y) / (at.z - at.y), 1.0)
		_strength[i] = lerpf(opacity.y, opacity.z, t)
		_width[i] = lerpf(width.y, width.z, t)


## The wind v as a streak moves with it: at least _least_mps, unless calm.
func _paced(v: Vector2) -> Vector2:
	var speed: float = v.length()
	return v if speed >= _least_mps or speed < CALM_MPS else v * (_least_mps / speed)


## A place for a new streak in the view rectangle r: the one of a few random ones on water with the
## fewest streaks for its square's water. Without that the upwind edge, the lee of islands, where no
## streak blows in, and the water along a shore, where they end early, would stay thin. Only when
## all of them are ashore is it one of those.
func _free_place(r: Rect2) -> Vector2:
	var best := Vector2.ZERO
	var fewest: float = INF
	for k: int in CANDIDATES:
		var q: Vector2 = r.position + Vector2(_rng.randf(), _rng.randf()) * r.size
		var at: int = _crowd_square(q)
		var water: float = _water[at]
		if water > 0.0 and Seabed.bottom_code(_to_world * q) != Seabed.CODE_LAND:
			var n: float = _crowd[at] / water
			if n < fewest:
				fewest = n
				best = q
		elif fewest == INF:
			best = q
	return best


func _crowd_square(q: Vector2) -> int:
	var c := Vector2i((q - _area.position) / _crowd_px).clamp(
		Vector2i.ZERO, _crowd_n - Vector2i.ONE
	)
	return c.y * _crowd_n.x + c.x


## How much of each square of the crowd count is water, from a few points in it.
func _find_water() -> void:
	_water.resize(_crowd.size())
	var part: float = 1.0 / (WATER_SAMPLES * WATER_SAMPLES)
	for i: int in _water.size():
		@warning_ignore("integer_division")
		var corner: Vector2 = _area.position + Vector2(i % _crowd_n.x, i / _crowd_n.x) * _crowd_px
		var water: float = 0.0
		for y: int in WATER_SAMPLES:
			for x: int in WATER_SAMPLES:
				var q: Vector2 = (
					corner + (Vector2(x, y) + Vector2(0.5, 0.5)) * (_crowd_px / WATER_SAMPLES)
				)
				if Seabed.bottom_code(_to_world * q) != Seabed.CODE_LAND:
					water += part
		_water[i] = water


func _count_crowd() -> void:
	_crowd.fill(0.0)
	for i: int in _count:
		var q: Vector2 = _to_view * _points[i * POINTS + _head]
		if _area.has_point(q):
			_crowd[_crowd_square(q)] += _share[i]


## Starts streak i at view point q: newly born, or grown: in mid-life, with the tail it would have.
func _start(i: int, q: Vector2, grown: bool) -> void:
	var p: Vector2 = _to_world * q
	var life: float = _rng.randf_range(ChartStyle.STREAK_LIFE_S.x, ChartStyle.STREAK_LIFE_S.y)
	var age: float = _rng.randf() * life if grown else 0.0
	var ashore: bool = Seabed.is_land(p)
	_life[i] = life
	_age[i] = age
	_ashore[i] = int(ashore)
	_feel(i, p)
	if ashore:
		_share[i] = 0.0
	_crowd[_crowd_square(q)] += _share[i]
	var ends: float = minf(age, life - age)
	_glow[i] = 0.0 if ashore else _strength[i] * minf(ends / ChartStyle.STREAK_FADE_S, 1.0)
	_points[i * POINTS + _head] = p
	var since: float = 0.0
	for k: int in range(1, POINTS):
		var at: int = posmod(_head - k, POINTS)
		if grown and not ashore:  # back along the wind, no longer than it has lived
			var ago: float = minf(_now - _dropped[at], age)
			var back: Vector2 = p - _paced(_grid.at(p)) * (_metres_per_mps() * (ago - since))
			since = ago
			if not Seabed.is_land(back):
				p = back
		_points[i * POINTS + at] = p
