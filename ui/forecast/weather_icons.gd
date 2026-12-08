class_name WeatherIcons
extends RefCounted
## The forecast board's weather icons (ticket 40), drawn in code on any CanvasItem: sun,
## sun and cloud, cloud, rain, storm and hurricane. Each fits a square of side `size` centred on
## `c`, reads on the dark board panels and at 28 px.

const SUN := Color("#ffd24a")
const CLOUD := Color("#e6edf2")
const CLOUD_GREY := Color("#9aa8b3")
const CLOUD_DARK := Color("#6c7883")
const RAIN := Color("#6fb8ff")
const BOLT := Color("#ffd24a")
const HURRICANE := Color("#ff5a4a")


static func draw(ci: CanvasItem, kind: StringName, c: Vector2, size: float) -> void:
	var s: float = size / 32.0  # drawn on a 32 px grid
	match kind:
		&"sunny":
			_sun(ci, c, 7.5 * s, s)
		&"partly_cloudy":
			_sun(ci, c + Vector2(5.0, -5.0) * s, 6.0 * s, s)
			_cloud(ci, c + Vector2(-2.0, 4.0) * s, 0.8 * s, CLOUD)
		&"cloudy":
			_cloud(ci, c + Vector2(4.0, -4.0) * s, 0.65 * s, CLOUD_GREY)
			_cloud(ci, c + Vector2(-1.0, 3.0) * s, 0.9 * s, CLOUD)
		&"rain":
			_cloud(ci, c + Vector2(0.0, -4.0) * s, 0.95 * s, CLOUD_GREY)
			_drops(ci, c + Vector2(0.0, 8.0) * s, s, RAIN)
		&"stormy":
			_cloud(ci, c + Vector2(0.0, -5.0) * s, 0.95 * s, CLOUD_DARK)
			_drops(ci, c + Vector2(0.0, 8.0) * s, s, RAIN)
			_bolt(ci, c + Vector2(1.0, 6.0) * s, s)
		&"hurricane":
			_hurricane(ci, c, s)
		_:
			_cloud(ci, c, 0.9 * s, CLOUD_GREY)


static func _sun(ci: CanvasItem, c: Vector2, r: float, s: float) -> void:
	for i in 8:
		var a: float = TAU * float(i) / 8.0
		var d := Vector2(cos(a), sin(a))
		ci.draw_line(c + d * (r + 2.5 * s), c + d * (r + 6.0 * s), SUN, maxf(1.5, 2.2 * s), true)
	ci.draw_circle(c, r, SUN, true, -1.0, true)


## A cloud of three puffs on a flat base, about 26 x 14 px at k = 1, centred on c.
static func _cloud(ci: CanvasItem, c: Vector2, k: float, col: Color) -> void:
	var outline := Color(0.0, 0.0, 0.0, 0.35)
	var puffs: Array[Vector3] = [
		Vector3(-7.0, 2.0, 5.5), Vector3(0.0, -2.0, 7.5), Vector3(7.5, 1.5, 6.0)
	]
	for p: Vector3 in puffs:
		ci.draw_circle(c + Vector2(p.x, p.y) * k, p.z * k + 1.0, outline, true, -1.0, true)
	ci.draw_rect(Rect2(c + Vector2(-12.5, 1.5) * k, Vector2(26.0, 7.0) * k).grow(1.0), outline)
	for p: Vector3 in puffs:
		ci.draw_circle(c + Vector2(p.x, p.y) * k, p.z * k, col, true, -1.0, true)
	ci.draw_rect(Rect2(c + Vector2(-12.5, 1.5) * k, Vector2(26.0, 7.0) * k), col)


static func _drops(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	for x: float in [-8.0, -1.5, 5.0]:
		var top: Vector2 = c + Vector2(x + 2.0, -3.0) * s
		ci.draw_line(top, top + Vector2(-2.5, 7.0) * s, col, maxf(1.5, 2.2 * s), true)


static func _bolt(ci: CanvasItem, c: Vector2, s: float) -> void:
	var pts := PackedVector2Array(
		[
			c + Vector2(-1.0, -9.0) * s,
			c + Vector2(4.0, -9.0) * s,
			c + Vector2(1.5, -3.0) * s,
			c + Vector2(5.0, -3.0) * s,
			c + Vector2(-3.0, 8.0) * s,
			c + Vector2(-0.5, 0.0) * s,
			c + Vector2(-4.0, 0.0) * s,
		]
	)
	ci.draw_colored_polygon(pts, BOLT)


## The hurricane symbol: a ring with two curved arms, in red.
static func _hurricane(ci: CanvasItem, c: Vector2, s: float) -> void:
	var w: float = maxf(2.0, 3.0 * s)
	ci.draw_arc(c, 5.0 * s, 0.0, TAU, 24, HURRICANE, w, true)
	ci.draw_arc(c + Vector2(-5.0, 0.0) * s, 10.0 * s, -PI * 0.5, 0.0, 12, HURRICANE, w, true)
	ci.draw_arc(c + Vector2(5.0, 0.0) * s, 10.0 * s, PI * 0.5, PI, 12, HURRICANE, w, true)
