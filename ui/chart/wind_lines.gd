class_name WindLines
extends RefCounted
## Chart overlay (ticket 21): short arrows along the wind on a 70 px screen grid, so lighter
## wind behind islands shows. Each cell's arrow starts at the cell centre and points downwind
## (Wind.main.velocity_at: gusts and shadows included), 10-30 px long for 0-25 kn, 1.5 px
## #2b4a6a at opacity 0.45 with a 5 px head. Positions are recomputed every REFRESH_S and when
## the view moves. Use `draw` as a ChartView overlay and call `tick` every frame.

const REFRESH_S: float = 0.5
const KN: float = 0.514444

var enabled: bool = true
var _arrows: PackedVector2Array = PackedVector2Array()  # from, to pairs in view pixels
var _age: float = INF
var _key: Array = []  # view centre, scale and size the arrows were computed for


func tick(delta: float) -> void:
	_age += delta


## The arrows as (from, to) pairs in view pixels (tests).
func arrows(view: ChartView) -> PackedVector2Array:
	var key: Array = [view.center, view.m_per_px, view.size, view.rotation_rad]
	if _age >= REFRESH_S or key != _key:
		_key = key
		_age = 0.0
		_arrows = _compute(view)
	return _arrows


func draw(view: ChartView) -> void:
	if not enabled or Wind.main == null:
		return
	var a: PackedVector2Array = arrows(view)
	var ci: Control = view.canvas()
	var col: Color = ChartStyle.WIND_LINE
	var w: float = ChartStyle.WIND_LINE_PX
	var hp: float = ChartStyle.WIND_HEAD_PX
	for i: int in range(0, a.size(), 2):
		var p0: Vector2 = a[i]
		var p1: Vector2 = a[i + 1]
		var d: Vector2 = (p1 - p0).normalized()
		ci.draw_line(p0, p1, col, w, true)
		var n := Vector2(-d.y, d.x)
		ci.draw_colored_polygon(
			PackedVector2Array(
				[p1 + d * 1.5, p1 - d * hp + n * hp * 0.5, p1 - d * hp - n * hp * 0.5]
			),
			col
		)


static func _compute(view: ChartView) -> PackedVector2Array:
	var out := PackedVector2Array()
	if Wind.main == null:
		return out
	var g: float = ChartStyle.WIND_GRID_PX
	var nx: int = ceili(view.size.x / g)
	var ny: int = ceili(view.size.y / g)
	for j: int in ny:
		for i: int in nx:
			var c := Vector2((i + 0.5) * g, (j + 0.5) * g)
			var p: Vector2 = view.view_to_world(c)
			var v: Vector2 = Wind.main.velocity_at(p)
			var kn: float = v.length() / KN
			if kn < 0.05:
				continue
			var t: float = clampf(kn / ChartStyle.WIND_MAX_KN, 0.0, 1.0)
			var len_px: float = lerpf(ChartStyle.WIND_MIN_PX, ChartStyle.WIND_MAX_PX, t)
			var dir: Vector2 = v.normalized().rotated(view.rotation_rad)
			out.append(c)
			out.append(c + dir * len_px)
	return out
