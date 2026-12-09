extends MarinaBot
## C14 Returning to the slip (ticket 64): motor to slip 3 (port_calder_visitor#2), creep in along
## its centreline, stop and secure. Faults: "touch" comes in without braking and meets the
## walkway at about 0.4 m/s; "slow" only drifts until the (shortened) time limit.

const BERTH := "port_calder_visitor#2"


func faults() -> Dictionary:
	return {&"touch": "LEARN_FAIL_HARD_TOUCH", &"slow": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 60.0 if fault == &"slow" else 0.0


func _drive() -> void:
	if fault == &"slow":
		return
	match phase:
		0:
			if dock_in(BERTH, 15.0, -1.0, 0.5 if fault == &"touch" else 0.0):
				go(1)
		1:
			throttle_to(2)
			if queue_empty() and not mem.has("secure"):
				mem["secure"] = true
				cmd("secure")
	log_every(
		2.0,
		(
			"pos %s hd %.0f u %.2f v %.2f step %d st %s s %.1f lat %.2f"
			% [
				p.pos.round(),
				rad_to_deg(p.heading),
				p.u,
				p.v,
				motor.step_index,
				mem.get("dock_stage", 0),
				mem.get("s", 0.0),
				mem.get("lat", 0.0)
			]
		)
	)
