extends QualityScript
## traffic_harbor (ticket 36): the freighter out of Port Calder on its way to Isla Verde, and a
## motorboat after it. The player's boat lies stopped SIDE_M north-east of the freighter's track
## ALONG_M past the harbour's outer route point, so the "look" camera (ahead of the boat, along
## the scenario's bearing, about 222 deg) sees the ships with open sea behind them. The freighter
## leaves its berth at once (route 0, Isla Verde), motor_1 MOTOR_T later (route 2, Isla Verde).
## The player's boat is held in place (it is only the camera's stand). Markers: "abeam" when the
## freighter passes the boat.

const ALONG_M: float = 350.0
const SIDE_M: float = 130.0
const OUT_INDEX: int = 4  # the freighter route's point 60 m outside the gap
const MOTOR_T: float = 100.0
const MOTOR_ROUTE: int = 2
const MOTOR_ID: StringName = &"motor_1"
const SHIP_ID: StringName = &"freighter"

var traffic: Traffic
var track_p: Vector2
var track_dir: Vector2
var hold_p: Vector2


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	traffic = world.get("traffic") as Traffic
	traffic.spawn_fleet()
	var ship: AiBoat = traffic.boat_by_id(SHIP_ID)
	var r: PackedVector2Array = ship.data.routes[0]
	track_dir = (r[OUT_INDEX + 1] - r[OUT_INDEX]).normalized()
	track_p = r[OUT_INDEX] + track_dir * ALONG_M
	var side := Vector2(-track_dir.y, track_dir.x)
	if side.y > 0.0:
		side = -side  # the north-east side: the open sea lies behind the ships
	var p: Vector2 = track_p + side * SIDE_M
	hold_p = p
	teleport(p, bearing(p, track_p))
	boat.controls.cmd_furl_tap()
	boat.physics.main_sheet = 1.0
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	ship.depart(0)
	helm_on = true


func tick(t: float) -> void:
	var ship: AiBoat = traffic.boat_by_id(SHIP_ID)
	var motor: AiBoat = traffic.boat_by_id(MOTOR_ID)
	if t >= MOTOR_T and motor.state == AiBoat.State.DOCKED and motor.trips == 0:
		motor.depart(MOTOR_ROUTE)
	if not has_mark("abeam") and (ship.pos - track_p).dot(track_dir) > -10.0:
		mark("abeam")
	# The boat is only the camera's stand: held where it is (it would drift onto the track).
	var bp: BoatPhysics = boat.physics
	bp.pos = hold_p
	bp.u = 0.0
	bp.v = 0.0
	bp.yaw_rate = 0.0
	bp.heading = target_heading
	drive()


func result() -> Dictionary:
	return {"view_bearing_deg": snappedf(rad_to_deg(bearing(boat.physics.pos, track_p)), 1.0)}
