extends MobBot
## K7 Person overboard under sail (ticket 64): sail the broad reach until the dummy drops, call
## "Man overboard" by its number key, then the figure-8 recovery. Faults: no call, too fast
## (straight into the dummy at speed), the engine started, the 4 minutes running out.


func faults() -> Dictionary:
	return {
		&"no_call": "MOB_FAIL_NO_CALL",
		&"too_fast": "MOB_FAIL_TOO_FAST",
		&"engine": "MOB_FAIL_ENGINE",
		&"time": "MOB_FAIL_TIME",
	}


func max_s() -> float:
	return 400.0


func _drive() -> void:
	no_call = fault == &"no_call"
	rush = fault == &"too_fast"
	if not watch_drop():
		helm_twa(130.0 if twa_deg() >= 0.0 else -130.0)
		trim()
		return
	if fault == &"engine" and t - drop_seen > 3.0 and motor.state == Motor.State.OFF:
		if queue_empty():
			cmd("engine_toggle")
		return
	if fault == &"time":
		helm_twa(90.0)
		trim()
		return
	recover_sail()
