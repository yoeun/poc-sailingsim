class_name DividersTool
extends PlotTool
## Dividers (ticket 38): A places point 1, A places point 2; the panel shows the distance in
## nautical miles (two decimals) and the bearing (magnetic) from 1 to 2. The third A starts again
## (it places a new point 1). Nothing is added to the plot.

var p1: Vector2 = Vector2.INF
var p2: Vector2 = Vector2.INF


func title() -> String:
	return tr_s("PLOT_TOOL_DIVIDERS")


func press() -> void:
	status = ""
	if p1 == Vector2.INF or p2 != Vector2.INF:
		p1 = cursor()
		p2 = Vector2.INF
	else:
		p2 = cursor()


## "1.00 nm · 047°M" from a to b.
static func measure(a: Vector2, b: Vector2) -> String:
	var brg: float = NavUtil.to_magnetic_deg(NavUtil.bearing_true_deg(a, b))
	return "%s · %s" % [PlotLayer.nm_text(a.distance_to(b)), PlotLayer.deg_m_text(brg)]


func _end() -> Vector2:
	return p2 if p2 != Vector2.INF else cursor()


func draw(view: ChartView) -> void:
	if p1 == Vector2.INF:
		return
	var ci: Control = view.canvas()
	var a: Vector2 = view.world_to_view(p1)
	var b: Vector2 = view.world_to_view(_end())
	if p2 == Vector2.INF:
		preview(ci, a, b)
	else:
		ci.draw_line(a, b, PlotLayer.PENCIL, 1.0, true)
	for q: Vector2 in [a, b]:
		ci.draw_circle(q, 3.0, PlotLayer.PAPER, true, -1.0, true)
		ci.draw_circle(q, 3.0, PlotLayer.PENCIL, false, 1.2, true)


func lines() -> Array[String]:
	if p1 == Vector2.INF:
		return [tr_s("PLOT_DIVIDERS_HELP")]
	return [measure(p1, _end())]


func hints() -> Array:
	var a: String = (
		tr_s("PLOT_HINT_POINT2")
		if p1 != Vector2.INF and p2 == Vector2.INF
		else tr_s("PLOT_HINT_POINT1")
	)
	return [[&"engine", a], [&"reef_out", tr_s("PLOT_HINT_DONE")]]
