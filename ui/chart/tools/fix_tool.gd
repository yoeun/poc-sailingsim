class_name FixTool
extends BearingTool
## Two-bearing fix (ticket 38): two bearings with the hand-bearing compass (A takes, A again
## draws the line), on landmarks whose lines cross at 30° or more ("Pick landmarks further
## apart" otherwise: the second bearing is dropped). Where the two lines of position cross goes
## a fix symbol labelled with the time: the crossing, not the true position (the compass error
## shows). Then the next fix starts.

const MIN_CROSSING_DEG: float = 30.0

var first: Dictionary = {}  # the first bearing, its line drawn; empty = none yet


func title() -> String:
	return tr_s("PLOT_TOOL_FIX")


func press() -> void:
	status = ""
	if not pending.is_empty():
		var b: Dictionary = draw_lop()
		if first.is_empty():
			first = b
		else:
			complete(first, b)
			first = {}
		return
	var nb: Dictionary = take_at_cursor()
	if nb.is_empty():
		return
	if not first.is_empty() and not far_enough(first, nb):
		warn("PLOT_FURTHER_APART")
		return
	pending = nb
	Events.message.emit(tr_s("PLOT_BEARING") % PlotLayer.deg_m_text(nb["bearing_m"]), &"info")


static func far_enough(a: Dictionary, b: Dictionary) -> bool:
	return PlotLayer.crossing_deg(a["bearing_m"], b["bearing_m"]) >= MIN_CROSSING_DEG - 1e-6


## The crossing of two bearings' lines of position (Vector2.INF if parallel).
static func crossing(a: Dictionary, b: Dictionary) -> Vector2:
	var da: Vector2 = PlotLayer.dir_true(PlotLayer.true_from_magnetic(a["bearing_m"]))
	var db: Vector2 = PlotLayer.dir_true(PlotLayer.true_from_magnetic(b["bearing_m"]))
	return PlotLayer.intersect(a["landmark"], da, b["landmark"], db)


## Plots the fix of bearings a and b (b the later: its time and true position count).
func complete(a: Dictionary, b: Dictionary) -> Dictionary:
	var p: Vector2 = crossing(a, b)
	if p == Vector2.INF:
		warn("PLOT_FURTHER_APART")
		return {}
	return plot.add_fix(p, b["sim_time"], b["game_time"], b["true_pos"])


func lines() -> Array[String]:
	var out: Array[String] = []
	var one: Dictionary = first if not first.is_empty() else pending
	var two: Dictionary = pending if not first.is_empty() else {}
	out.append((tr_s("PLOT_FIX_N") % 1) + "  " + (bearing_line(one) if not one.is_empty() else "—"))
	out.append((tr_s("PLOT_FIX_N") % 2) + "  " + (bearing_line(two) if not two.is_empty() else "—"))
	return out
