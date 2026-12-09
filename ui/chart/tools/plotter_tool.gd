class_name PlotterTool
extends PlotTool
## Plotter / parallel rule (ticket 38): A places a point; the right stick turns a line through it
## (30°/s at full stick, read in whole degrees), the bumpers by 1° a press, the mouse points it;
## the bearing shows in degrees magnetic. A draws it as a course line (3 nm from the point) and
## the next A places a new point.

const TURN_DEG_S: float = 30.0

var point: Vector2 = Vector2.INF
var bearing_m: float = 0.0  # magnetic degrees


func title() -> String:
	return tr_s("PLOT_TOOL_PLOTTER")


func press() -> void:
	status = ""
	if point == Vector2.INF:
		point = cursor()
		return
	plot.add_course(point, float(shown_deg()))
	point = Vector2.INF


func shown_deg() -> int:
	return posmod(roundi(bearing_m), 360)


func turn(x: float, dt: float) -> void:
	if point != Vector2.INF and absf(x) > 0.0:
		bearing_m = fposmod(bearing_m + x * TURN_DEG_S * dt, 360.0)


func fine(steps: int) -> void:
	if point != Vector2.INF:
		bearing_m = float(posmod(shown_deg() + steps, 360))


func aim(p: Vector2) -> void:
	if point != Vector2.INF and point.distance_to(p) > 1.0:
		bearing_m = NavUtil.to_magnetic_deg(NavUtil.bearing_true_deg(point, p))


func draw(view: ChartView) -> void:
	if point == Vector2.INF:
		return
	var d: Vector2 = PlotLayer.dir_true(PlotLayer.true_from_magnetic(float(shown_deg())))
	var len_m: float = PlotLayer.COURSE_NM * PlotLayer.NM_M
	var ci: Control = view.canvas()
	var a: Vector2 = view.world_to_view(point - d * len_m * 0.3)
	var b: Vector2 = view.world_to_view(point + d * len_m)
	preview(ci, a, b)
	var q: Vector2 = view.world_to_view(point)
	ci.draw_circle(q, 3.0, PlotLayer.PENCIL, true, -1.0, true)


func lines() -> Array[String]:
	if point == Vector2.INF:
		return [tr_s("PLOT_PLOTTER_HELP")]
	return [tr_s("PLOT_COURSE") % PlotLayer.deg_m_text(float(shown_deg()))]


func hints() -> Array:
	if point == Vector2.INF:
		return [[&"engine", tr_s("PLOT_HINT_POINT")], [&"reef_out", tr_s("PLOT_HINT_DONE")]]
	return [
		[&"cam_right", tr_s("PLOT_HINT_TURN")],
		[&"main_ease", tr_s("PLOT_HINT_FINE")],
		[&"engine", tr_s("PLOT_HINT_COURSE")],
		[&"reef_out", tr_s("PLOT_HINT_DONE")],
	]
