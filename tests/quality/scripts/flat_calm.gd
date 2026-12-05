extends QualityScript
## flat_calm (ticket 68): no wind, sea_scale 0.15, the boat at rest. At 10 s the heel is set to
## 10 deg and released (roll period); at 40 s the pitch gets an impulse (pitch period).

const HEEL_AT_S: float = 10.0
const HEEL_DEG: float = 10.0
const PITCH_AT_S: float = 40.0
const PITCH_RATE_DPS: float = 6.0
const SEA_SCALE: float = 0.15


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	Waves.sea_scale = SEA_SCALE
	boat.controls.cmd_furl_tap()  # jib rolled away: nothing drives the boat
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.physics.main_sheet = 1.0


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	if t >= HEEL_AT_S and not has_mark("heel_release"):
		p.heel = deg_to_rad(HEEL_DEG)
		p.heel_rate = 0.0
		mark("heel_release")
	if t >= PITCH_AT_S and not has_mark("pitch_impulse"):
		p.vis_pitch_rate += deg_to_rad(PITCH_RATE_DPS)
		mark("pitch_impulse")


func result() -> Dictionary:
	return {"heel_deg": HEEL_DEG, "pitch_rate_dps": PITCH_RATE_DPS}
