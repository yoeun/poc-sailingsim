extends EmergBot
## C13_prop (ticket 64): motor out, back down at full astern to stop (the line wraps), stop the
## engine at once, unroll the jib and run off 200 m. Fault "run_on": the engine keeps running.


func faults() -> Dictionary:
	return {&"run_on": "MSG_EMERG_ENGINE_DAMAGED"}


func _drive() -> void:
	helm_twa(-150.0 if twa_deg() < 0.0 else 150.0)
	var wrapped: float = float(cval(&"_prop_wrapped_at"))
	if wrapped < 0.0:
		if t > 5.0:
			throttle_to(0)  # back down: full astern
		return
	if fault == &"run_on":
		return
	if motor.state == Motor.State.RUNNING and queue_empty() and not mem.has("off"):
		mem["off"] = true
		cmd("engine_toggle")
	elif motor.state == Motor.State.OFF and p.jib_furl < 0.05 and not mem.has("jib"):
		mem["jib"] = true
		cmd("furl_tap")
	trim()
