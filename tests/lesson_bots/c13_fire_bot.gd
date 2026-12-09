extends EmergBot
## C13_fire (ticket 64): motoring; at the engine fire shut the fuel off in Systems, then the class
## B extinguisher from the crew wheel's extinguisher page. Fault "slow": do nothing for 30 s.


func faults() -> Dictionary:
	return {&"slow": "LESSON_C13_FIRE_FAIL"}


func _drive() -> void:
	helm_twa(60.0)
	var at: float = float(cval(&"started_at"))
	if at < 0.0 or fault == &"slow" or checker.elapsed - at < 3.0:
		return
	if systems_op("fuel", &"fuel", "systems_left") and not mem.has("ext"):
		mem["ext"] = true
		extinguisher(&"extinguisher_b")
