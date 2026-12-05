extends QualityScript
## standstill (ticket 68): 12 kn, beam reach from rest with ideal trim, 120 s. Steady wind
## (gustiness 0) as ticket 04's test_standstill_to_speed (ticket 71: gusts made it too quick).

const TWA_DEG: float = 90.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	set_wind(sc.wind_kn, sc.wind_from_deg, 0.0)
	boat.physics.heading = heading_for_twa(TWA_DEG)
	boat.snap_visual()
	target_heading = boat.physics.heading
	helm_on = true
	mark("start")


func tick(_t: float) -> void:
	drive()


func result() -> Dictionary:
	return {"twa_deg": TWA_DEG}
