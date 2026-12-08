class_name CurrentArrows
extends RefCounted
## Chart overlay (ticket 39): tidal current arrows over the passes, shown with the wind lines.
## Arrows every 70 px along each atoll pass (at its centre and outward while the baked jet is
## strong) and on a 70 px grid (offset half a cell from the wind arrows) wherever the baked
## current at peak flood is over PEAK_MIN_MPS. Each points where the water flows now
## (Waves.current: the ebb reverses it), 10-30 px long for 0-2 kn, teal at opacity 0.5. Use
## `draw` as a ChartView overlay and call `tick` every frame.

const REFRESH_S: float = 0.5
const KN: float = 0.514444
const PEAK_MIN_MPS: float = 0.25  # baked peak flood current that counts as "a pass"
const NOW_MIN_KN: float = 0.05  # slack water: no arrow
const MAX_KN: float = 2.0
const MIN_PX: float = 10.0
const MAX_PX: float = 30.0
const LINE_PX: float = 2.0
const HEAD_PX: float = 6.0
const PASS_REACH: int = 4  # arrows either side of a pass centre, every grid step

var enabled: bool = true
var _arrows: PackedVector2Array = PackedVector2Array()  # from, to pairs in view pixels
var _age: float = INF
var _key: Array = []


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
	if not enabled or RegionLoader.current_field == null:
		return
	var a: PackedVector2Array = arrows(view)
	var ci: Control = view.canvas()
	var col: Color = ChartStyle.CURRENT_LINE
	for i: int in range(0, a.size(), 2):
		var p0: Vector2 = a[i]
		var p1: Vector2 = a[i + 1]
		var d: Vector2 = (p1 - p0).normalized()
		var n := Vector2(-d.y, d.x)
		ci.draw_line(p0, p1 - d * HEAD_PX * 0.5, col, LINE_PX, true)
		ci.draw_colored_polygon(
			PackedVector2Array(
				[p1, p1 - d * HEAD_PX + n * HEAD_PX * 0.5, p1 - d * HEAD_PX - n * HEAD_PX * 0.5]
			),
			col
		)


static func _compute(view: ChartView) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cf: CurrentField = RegionLoader.current_field
	if cf == null:
		return out
	var g: float = ChartStyle.WIND_GRID_PX
	var screen := Rect2(Vector2.ZERO, view.size)
	var nx: int = ceili(view.size.x / g) + 1
	var ny: int = ceili(view.size.y / g) + 1
	for j: int in ny:
		for i: int in nx:
			var c := Vector2(i * g, j * g)
			var p: Vector2 = view.view_to_world(c)
			if cf.field(p).length() >= PEAK_MIN_MPS:
				_add(out, view, c, p)
	if Seabed.region == null:
		return out
	var step_m: float = g * view.m_per_px
	for ps: Dictionary in CurrentField.atoll_passes(Seabed.region):
		var into: Vector2 = ps["into"]
		for k: int in range(-PASS_REACH, PASS_REACH + 1):
			var p: Vector2 = (ps["centre"] as Vector2) + into * step_m * k
			var c: Vector2 = view.world_to_view(p)
			if screen.has_point(c) and (k == 0 or cf.field(p).length() >= PEAK_MIN_MPS):
				_add(out, view, c, p)
	return out


## One arrow at view point c (world p), centred on c, when the water there moves.
static func _add(out: PackedVector2Array, view: ChartView, c: Vector2, p: Vector2) -> void:
	var v: Vector2 = Waves.current(p)
	var kn: float = v.length() / KN
	if kn < NOW_MIN_KN:
		return
	var len_px: float = lerpf(MIN_PX, MAX_PX, clampf(kn / MAX_KN, 0.0, 1.0))
	var dir: Vector2 = v.normalized().rotated(view.rotation_rad)
	out.append(c - dir * len_px * 0.5)
	out.append(c + dir * len_px * 0.5)
