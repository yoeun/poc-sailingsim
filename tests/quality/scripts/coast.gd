extends QualityScript
## coast (ticket 71, the coast target of ticket 68): as ticket 04's test_coasting, a steady 8 kn
## true wind (no gusts) over calm water (the sea's minimum scale, as flat_calm: test_coasting
## runs in flat water; an 8 kn sea's orbital flow costs about 6 s), the bow held at TWA 45 with
## both sheets fully eased (the sails flog and feather), from a little over 6 kn until the boat
## is nearly stopped.
## Markers: coast_start, end.

const TWA_DEG: float = 45.0
const START_KN: float = 6.3
const STOP_KN: float = 1.0
const MAX_S: float = 150.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	set_wind(sc.wind_kn, sc.wind_from_deg, 0.0)
	Waves.sea_scale = Waves.cfg().sea_scale_min
	boat.physics.heading = heading_for_twa(TWA_DEG)
	boat.physics.u = START_KN * KN
	boat.physics.main_sheet = 1.0
	boat.physics.jib_sheet = 1.0
	boat.snap_visual()
	target_heading = boat.physics.heading
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	helm_on = true
	mark("coast_start")


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	if t >= MAX_S or (t > 20.0 and p.stw < STOP_KN * KN):
		mark("end")
		finish()
	drive()


func result() -> Dictionary:
	return {"twa_deg": TWA_DEG, "start_kn": START_KN}
