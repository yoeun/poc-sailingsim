extends MobBot
## C10 Person overboard (ticket 64): run 1 motoring with the sails down (turn back, approach
## into the wind, neutral for the last metres), run 2 under sail (the figure-8). Faults: "gear"
## keeps the prop turning into the dummy in run 1; "too_fast" rushes the dummy in run 2.


func faults() -> Dictionary:
	return {&"gear": "LESSON_C10_FAIL_PROP", &"too_fast": "MOB_FAIL_TOO_FAST"}


func max_s() -> float:
	return 800.0


func _drive() -> void:
	var r: int = mobc().run
	rush = (fault == &"gear" and r == 0) or (fault == &"too_fast" and r == 1)
	if not watch_drop():
		helm_twa(130.0 if twa_deg() >= 0.0 else -130.0)
		if r == 1:
			trim()
		return
	if r == 0:
		recover_power()
	else:
		recover_sail()
