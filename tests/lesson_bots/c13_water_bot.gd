extends EmergBot
## C13_water (ticket 64): sail the reach; at the bilge alarm open Systems and close the galley
## sink seacock; the electric pump empties the bilge. Fault "no_close": never close it.


func faults() -> Dictionary:
	return {&"no_close": "LESSON_C13_WATER_FAIL"}


func _drive() -> void:
	helm_twa(90.0)
	trim()
	var alarm: float = float(cval(&"alarm_at"))
	if fault != &"no_close" and alarm >= 0.0 and checker.elapsed - alarm > 4.0:
		systems_op("seacock", &"galley_sink", "systems_left")
