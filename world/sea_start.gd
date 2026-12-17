class_name SeaStart
extends RefCounted
## Issue #126: a new Cruise game "Under sail" starts in open water just outside the start
## harbour (RegionData.sea_start_position / sea_start_heading_deg, or start_position /
## start_heading_deg when a region has none), already moving with the main up and the jib out.
## World._start_new_game calls apply() instead of docking, then turns auto-sail on as usual.

const KN: float = 0.514444
const START_KN: float = 5.0  # boat speed through the water at the start
const SHEET: float = 0.5  # main and jib sheets at mid; auto-sail trims from there


## Where an Under sail game starts in region r: { "pos": Vector2, "heading_deg": float }.
static func spot(r: RegionData) -> Dictionary:
	if r.sea_start_position != Vector2.ZERO:
		return {"pos": r.sea_start_position, "heading_deg": r.sea_start_heading_deg}
	return {"pos": r.start_position, "heading_deg": r.start_heading_deg}


## Puts the boat at the sea start of region r (null: leaves it where it is), sailing.
static func apply(boat: PlayerBoat, r: RegionData) -> void:
	var p: BoatPhysics = boat.physics
	if r != null:
		var s: Dictionary = spot(r)
		p.pos = s["pos"]
		p.heading = wrapf(deg_to_rad(float(s["heading_deg"])), 0.0, TAU)
	p.u = START_KN * KN
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	p.rudder = 0.0
	p.rudder_target = 0.0
	(
		boat
		. controls
		. from_dict(
			{
				"main_state": BoatControls.MainState.UP,
				"reef": 0,
				"main_hoist": 1.0,
				"main_sheet": SHEET,
				"jib_sheet": SHEET,
				"jib_furl": 1.0,
				"furl_target": 1.0,
			}
		)
	)
	boat.motor.from_dict({"state": Motor.State.OFF, "step_index": 0, "throttle": 0.0})
	boat.snap_visual()
