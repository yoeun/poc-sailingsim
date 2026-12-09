extends RoadChecker
## Lesson K5 Rules of the road (ticket 64): six encounters, one at a time (RoadChecker,
## EncounterJudge): head-on under power (spawns once the engine runs in gear), crossing from
## starboard under power, overtaking, port tack meets starboard tack (spawns once the engine is
## off and the boat on port tack), windward boat, ship in a channel. Pass: all six.

const KINDS: Array[StringName] = [
	&"head_on_power",
	&"crossing_power_starboard",
	&"overtaking",
	&"sail_port_starboard",
	&"sail_windward_leeward",
	&"ship_in_channel",
]


func _build_steps() -> void:
	for i: int in KINDS.size():
		add_step("LESSON_K5_STEP_%d" % (i + 1))


func kinds() -> Array[StringName]:
	return KINDS


func ready_for(i: int) -> bool:
	var m: Motor = boat().motor
	if i == 0:
		if m.state != Motor.State.RUNNING or absf(m.lever()) < 1e-6:
			show_hint("LESSON_K5_HINT_ENGINE")
			return false
	elif i == 3:
		if m.state != Motor.State.OFF or twa_deg() >= 0.0:
			show_hint("LESSON_K5_HINT_SAIL")
			return false
	return true


## The windward boat closes slowly: start it far enough off to leave room to keep clear.
func relative_for(i: int) -> Dictionary:
	return {"min_m": 500.0} if KINDS[i] == &"sail_windward_leeward" else {}
