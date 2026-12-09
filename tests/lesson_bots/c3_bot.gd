extends MarinaBot
## C3 Piloting out (ticket 64): close the chart, start the engine, cast off from the fuel dock,
## back off it, motor out through the entrance channel's gate and on to the safe-water buoy.
## Chart questions: 2 of 3 right. Faults: "wrong_side" leaves the green can on the wrong side;
## "chart" gets only 1 of 3 chart questions right.

const OUTSIDE_GREEN := Vector2(-585.0, 160.0)  # beyond the green can (the wrong side leaving)


func faults() -> Dictionary:
	return {&"wrong_side": "SKILL_CHANNEL_FAIL", &"chart": "LESSON_C3_FAIL_CHART"}


func quiz_answers() -> Array[bool]:
	if fault == &"chart":
		return [true, false, false]
	return [true, true, false]


func _drive() -> void:
	match phase:
		0:
			var fc: FullChart = world.get(&"full_chart") as FullChart
			if fc != null and fc.is_open:
				if queue_empty() and phase_t > 1.0:
					cmd("chart_close")
				return
			if start_engine():
				go(1)
		1:
			cast_off()
			if docking().state == ManualDocking.State.FREE:
				mem["start"] = p.pos
				go(2)
		2:
			throttle_to(1)
			helm_astern(deg_to_rad(215.0))  # stern away from the pontoon on the port side
			if dist(mem["start"]) > 22.0:
				go(3)
		3:
			throttle_to(3)
			if p.u > -0.1 or phase_t > 5.0:
				go(4)
		4:
			var route: Array = [ENTRANCE_GAP + Vector2(40, 0), ENTRANCE_GAP, ENTRANCE_POINT]
			if fault == &"wrong_side":
				route.append(Vector2(-560.0, 150.0))
				route.append(OUTSIDE_GREEN)
				route.append(Vector2(-620.0, 175.0))
			else:
				route.append(OUT_GATE)
				route.append(OUT_GATE + Vector2(-40.0, 14.0))
			route.append(SAFE_WATER)
			follow(route, 4, 12.0, 30.0)
	log_every(
		4.0,
		(
			"pos %s hd %.0f u %.2f step %d wp %d"
			% [p.pos.round(), rad_to_deg(p.heading), p.u, motor.step_index, _wp]
		)
	)
