class_name DrTool
extends PlotTool
## Dead reckoning (ticket 38): A starts a DR track from the newest fix along the boat's current
## heading (magnetic, whole degrees) at its current speed through the water (0.1 kn); the track
## (PlotLayer) runs on real elapsed time from the fix and is drawn dashed with a tick and the
## time every 5 minutes. A again restarts it from the newest fix. With no fix yet the tool asks
## for one.


func title() -> String:
	return tr_s("PLOT_TOOL_DR")


func press() -> void:
	status = ""
	var f: Dictionary = plot.last_fix()
	if f.is_empty():
		warn("PLOT_NEED_FIX")
		return
	plot.start_dr(f, boat_heading_m(), boat_stw_kn())


func lines() -> Array[String]:
	var out: Array[String] = []
	var f: Dictionary = plot.last_fix()
	if f.is_empty():
		out.append(tr_s("PLOT_NEED_FIX"))
		return out
	out.append(
		(
			tr_s("PLOT_DR_NOW")
			% [PlotLayer.deg_m_text(boat_heading_m()), roundf(boat_stw_kn() * 10.0) / 10.0]
		)
	)
	if not plot.dr_track.is_empty():
		var d: Dictionary = plot.dr_track
		(
			out
			. append(
				(
					tr_s("PLOT_DR_RUNNING")
					% [
						PlotLayer.deg_m_text(float(d["course_deg_m"])),
						float(d["speed_kn"]),
						NavUtil.format_clock(float(d["start_game_time"])),
					]
				)
			)
		)
	return out


func hints() -> Array:
	var a: String = tr_s("PLOT_HINT_DR") if plot.dr_track.is_empty() else tr_s("PLOT_HINT_DR_AGAIN")
	return [[&"engine", a], [&"reef_out", tr_s("PLOT_HINT_DONE")]]
