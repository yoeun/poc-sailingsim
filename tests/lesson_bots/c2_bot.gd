extends MarinaBot
## C2 Engine and leaving the slip (ticket 64): start in neutral, cast off, back out 15 m, motor
## to the marina entrance. Faults: "in_gear" presses start with the lever ahead; "touch" casts
## off and drives hard ahead into the slip's finger pier.


func faults() -> Dictionary:
	return {&"in_gear": "LESSON_C2_FAIL_IN_GEAR", &"touch": "LEARN_FAIL_HARD_TOUCH"}


func _drive() -> void:
	match phase:
		0:
			if fault == &"in_gear":
				throttle_to(3)
				if motor.step_index == 3:
					press_start()
				return
			if start_engine():
				go(1)
		1:
			cast_off()
			if docking().state == ManualDocking.State.FREE:
				mem["start"] = p.pos
				go(2)
		2:
			if fault == &"touch":
				throttle_to(5)
				rudder(1.0)
				return
			throttle_to(1)  # half astern, straight back out
			helm_astern(berth_heading("port_calder_visitor#0") + PI)
			if dist(mem["start"]) > 17.0:
				go(3)
		3:
			throttle_to(3)
			if absf(p.u) < 0.2 or phase_t > 4.0:
				go(4)
		4:
			follow([FAIRWAY + Vector2(-30, 0), ENTRANCE_GAP, ENTRANCE_POINT], 4)
	log_every(
		2.0,
		(
			"pos %s hd %.0f u %.2f step %d"
			% [p.pos.round(), rad_to_deg(p.heading), p.u, motor.step_index]
		)
	)
