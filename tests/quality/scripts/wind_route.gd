extends QualityScript
## wind_route (#120): a Cruise leg in the varied wind. Partly cloudy, the main wind from 075 deg;
## auto-sail beats from open water south of Mount Ashby to a point GOAL_M upwind of it (east-north-
## east), through the pattern's bends and past the islands' flow. The run ends ARRIVED_HOLD_S after
## arrival or at duration_s (30 minutes). result(): route_arrived (1 or 0) and arrive_s; the runner
## counts groundings. Markers: arrived.

const START := Vector2(-2000.0, 2300.0)  # the wind route probe's upwind start
const BEARING_DEG: float = 60.0  # 15 deg off the main wind's eye: a beat on both tacks
const GOAL_M: float = 2500.0
const ARRIVED_HOLD_S: float = 5.0
const MIN_DEPTH_M: float = 4.0

var _arrived_t: float = -1.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	var goal: Vector2 = START + PlotLayer.dir_true(BEARING_DEG) * GOAL_M
	if min_depth(START, goal) < MIN_DEPTH_M:
		push_warning("wind_route: the line is only %.1f m deep" % min_depth(START, goal))
	teleport(START, deg_to_rad(sc.wind_from_deg + 45.0))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.autopilot.toggle()
	boat.autopilot.set_destination(goal, &"point", &"wind_route")
	boat.autopilot.arrived.connect(_on_arrived)


func tick(t: float) -> void:
	if _arrived_t >= 0.0 and t - _arrived_t >= ARRIVED_HOLD_S:
		finish()


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	if _arrived_t < 0.0:
		_arrived_t = Clock.sim_time
		mark("arrived")


func result() -> Dictionary:
	return {"route_arrived": 1 if _arrived_t >= 0.0 else 0, "arrive_s": _arrived_t}
