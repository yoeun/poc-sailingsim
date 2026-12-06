extends QualityScript
## squall_pass (tickets 17, 68): Rain, 18 kn from the north, 10:00, open water. Auto-sail
## sails the boat close-hauled on the starboard tack towards a point far to the north-east; the
## script keeps the boat at the origin (a treadmill: it still sails, heels and trims, so the
## wind, the sea and the stills are those of a sailing boat). At SPAWN_AT_S a squall forms
## UPWIND_M upwind with a fixed size, boost and veer (the cell's own random rolls are replaced,
## so the metric has one answer) and rolls down on the boat. Markers: spawn, front (the first
## speed jump reaches the boat), inside (the jump is complete). The telemetry JSON carries the
## boost for tools/quality/metrics.py's squall_front.

const SPAWN_AT_S: float = 50.0
const UPWIND_M: float = 2000.0
const RADIUS_M: float = 500.0
const BOOST: float = 0.6
const VEER_DEG: float = 25.0
const COURSE_DEG: float = 50.0
const GUSTINESS: float = 0.5  # gentler than Rain's 0.8-1.1, so the 8 s means in the metric are steady
const GOAL_M: float = 20000.0
const END_AFTER_FRONT_S: float = 110.0

var squalls: Squalls
var cell: SquallCell
var _front_t: float = -1.0


func setup(parent: Node) -> void:
	open_water(parent, COURSE_DEG)
	set_wind(sc.wind_kn, sc.wind_from_deg, GUSTINESS)
	squalls = world.get("squalls") as Squalls
	var a: float = deg_to_rad(COURSE_DEG)
	boat.autopilot.toggle()
	boat.autopilot.set_destination(Vector2(sin(a), -cos(a)) * GOAL_M, &"point", &"squall_pass")


func tick(t: float) -> void:
	boat.physics.pos = Vector2.ZERO  # the treadmill: the squall meets the boat at the origin
	if cell == null and t >= SPAWN_AT_S:
		cell = squalls.spawn_now(UPWIND_M)
		cell.radius = RADIUS_M
		cell.boost = BOOST
		cell.veer = deg_to_rad(VEER_DEG)
		mark("spawn")
	if cell == null:
		return
	var f: Vector2 = cell.factor_at(Vector2.ZERO)
	if not has_mark("front") and f.x > 1.0005:
		_front_t = t
		mark("front")
	if not has_mark("inside") and f.x >= 1.0 + BOOST * 0.999:
		mark("inside")
	if _front_t >= 0.0 and t >= _front_t + END_AFTER_FRONT_S:
		finish()


func result() -> Dictionary:
	return {
		"boost": BOOST,
		"veer_deg": VEER_DEG,
		"radius_m": RADIUS_M,
		"upwind_m": UPWIND_M,
		"front_t": _front_t,
		"reef1_kn": 16.0,
		"reef2_kn": 21.0,
	}
