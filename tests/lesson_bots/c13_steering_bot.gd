extends EmergBot
## C13_steering (ticket 64): sail the reach; when the wheel jams call "Rig emergency tiller" by
## its number key, wait for the tiller, then steer to the yellow mark. Fault "no_call": never
## call for the tiller.


func faults() -> Dictionary:
	return {&"no_call": "LESSON_C13_STEERING_FAIL"}


func _drive() -> void:
	var at: float = float(cval(&"started_at"))
	if at < 0.0:
		helm_twa(90.0)
		trim()
		return
	if fault != &"no_call" and not mem.has("called") and checker.elapsed - at > 3.0:
		mem["called"] = true
		call_crew(&"rig_emergency_tiller")
	helm_to(cval(&"mark_pos") as Vector2)
	trim()
	if systems().tiller != BoatSystems.Tiller.RIGGED:
		main_to(0.45)  # main eased: less weather helm while the rudder is jammed
	log_every(5.0, "dist %.0f tiller %d" % [dist(cval(&"mark_pos") as Vector2), systems().tiller])
