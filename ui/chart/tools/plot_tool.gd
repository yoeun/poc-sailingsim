class_name PlotTool
extends RefCounted
## Base of the full chart's plotting tools (#68): the tool wheel makes one active and it
## stays active until B. The chart hands it A (press), the right stick's x (turn), the bumpers
## (fine) and the mouse position (aim); the tool draws its previews on the chart (draw) and
## fills the tool panel at the bottom of the chart (title, lines, hints).

const KN: float = 0.514444

var fc: FullChart
var plot: PlotLayer
var status: String = ""  # the last warning, shown in amber on the panel


func title() -> String:
	return ""


## The cursor snaps only to charted landmarks (marks, lighthouses, island peaks).
func landmarks_only() -> bool:
	return false


## A (left click).
func press() -> void:
	pass


## The right stick's x, -1..1 (the plotter turns its line).
func turn(_x: float, _dt: float) -> void:
	pass


## A bumper: +1 (right) or -1 (left).
func fine(_steps: int) -> void:
	pass


## The mouse moved; p is the cursor's world point.
func aim(_p: Vector2) -> void:
	pass


## Previews on the chart canvas (ChartView overlay).
func draw(_view: ChartView) -> void:
	pass


## The panel's text lines under the title.
func lines() -> Array[String]:
	return []


## The panel's button hints: [[action, text], ...] (A and B by default).
func hints() -> Array:
	return [[&"engine", tr_s("PLOT_HINT_A")], [&"reef_out", tr_s("PLOT_HINT_DONE")]]


## Shows a warning on the panel and as a message.
func warn(key: String) -> void:
	status = tr_s(key)
	Events.message.emit(status, &"warning")


static func tr_s(key: String) -> String:
	return TranslationServer.translate(key)


## The cursor's world point (snapped symbol or free).
func cursor() -> Vector2:
	return fc.cursor_world if fc != null else Vector2.ZERO


## The boat's heading in magnetic degrees and its speed through the water in knots.
func boat_heading_m() -> float:
	if fc == null or fc.physics == null:
		return 0.0
	return NavUtil.to_magnetic_deg(rad_to_deg(fc.physics.heading))


func boat_stw_kn() -> float:
	if fc == null or fc.physics == null:
		return 0.0
	return fc.physics.shown_stw / KN  # #135: DR runs at the speed the boat covers


## A soft dashed preview line in view pixels.
static func preview(ci: CanvasItem, a: Vector2, b: Vector2) -> void:
	if a.distance_to(b) > 1.0:
		ci.draw_dashed_line(a, b, PlotLayer.PENCIL_SOFT, PlotLayer.PENCIL_PX, 5.0, true, true)
