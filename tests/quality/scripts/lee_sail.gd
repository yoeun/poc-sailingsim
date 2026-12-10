extends QualityScript
## lee_sail (ticket 22): the Calder Islands region, 15 kn from 075 deg. Auto-sail takes the boat from
## 900 m east-north-east of Mount Ashby's shore south on a reach (ticket 100: kept north of Palm
## Cay and its lee, now that the islands are closer) (the open-water leg, OPEN_START_S until
## the first waypoint), west around the island's south side, through its lee (300 m off the
## shore at bearings 235-275 deg from the centre), to 600 m off its west shore and on to 2 km west of
## the island. The lee leg is the stretch within LEE_OFF_M of the shore on the lee side (bearing
## from the centre within LEE_HALF_DEG of 255 deg), also a reach, so the two legs' boat speeds
## compare like with like.
## At the end the full chart opens over the island with its wind lines for the still.
## Markers: open_in, open_out, lee_in, lee_out, chart_lee.

const ISLAND: StringName = &"mount_ashby"
const LEE_BEARING_DEG: float = 255.0
const LEE_HALF_DEG: float = 40.0
const LEE_OFF_M: float = 600.0
const OPEN_START_S: float = 60.0
const START_OFF_M: float = 900.0
const START_BEARING_DEG: float = 60.0  # ticket 100: north of Palm Cay, now 1.9 km from Ashby
const START_SPEED_MPS: float = 3.0
const CHART_M_PER_PX: float = 3.0
const CHART_HOLD_S: float = 6.0
const MIN_DEPTH_M: float = 4.0
## [bearing from the island centre (deg), metres off the shore along it]; the last one is "2 km
## west of the island" (from its centre).
const ROUTE: Array = [
	[OPEN_LEG_BEARING_DEG, OPEN_LEG_OFF_M],
	[180.0, 300.0],
	[235.0, 200.0],
	[275.0, 250.0],
	[285.0, 600.0],
	[270.0, -1.0],
]
const WEST_END_M: float = 2000.0
const OPEN_LEG_BEARING_DEG: float = 120.0  # the open leg's end: east-south-east of the island
const OPEN_LEG_OFF_M: float = 700.0

var _c := Vector2.ZERO
var _shore: PackedFloat32Array = PackedFloat32Array()  # shore radius every 5 deg
var _leg: int = 0
var _next: bool = false
var _in_lee: bool = false
var _chart_t: float = -1.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	_c = Seabed.region.island(ISLAND).position
	for i: int in 72:
		_shore.append(_shore_radius(i * 5.0))
	var start: Vector2 = _at(START_BEARING_DEG, START_OFF_M)
	var a: Vector2 = start
	for i: int in ROUTE.size():
		var b: Vector2 = _waypoint(i)
		var d: float = min_depth(a, b)
		if d < MIN_DEPTH_M:
			push_warning("lee_sail: leg to %s is only %.1f m deep" % [b, d])
		a = b
	teleport(start, bearing(start, _waypoint(0)))
	boat.physics.u = START_SPEED_MPS
	boat.autopilot.toggle()
	boat.autopilot.arrived.connect(_on_arrived)
	_go()


func tick(t: float) -> void:
	if _next:
		_next = false
		_go()
	var p: Vector2 = boat.physics.pos
	var off: float = _off_shore(p)
	if t >= OPEN_START_S and _leg == 0:
		mark("open_in")
	var b: float = rad_to_deg(bearing(_c, p))
	var lee: bool = (
		off <= LEE_OFF_M
		and (
			absf(angle_difference(deg_to_rad(b), deg_to_rad(LEE_BEARING_DEG)))
			<= deg_to_rad(LEE_HALF_DEG)
		)
	)
	if lee and not _in_lee:
		mark("lee_in")
	if _in_lee and not lee:
		mark("lee_out")
	_in_lee = lee
	if _chart_t >= 0.0:
		_chart_view()
		if t - _chart_t >= CHART_HOLD_S:
			finish()


## Metres off the shore at p (along the bearing from the island centre).
func _off_shore(p: Vector2) -> float:
	var b: float = rad_to_deg(bearing(_c, p))
	var i: int = roundi(b / 5.0) % 72
	return p.distance_to(_c) - _shore[i]


func _shore_radius(bearing_deg: float) -> float:
	var b: float = deg_to_rad(bearing_deg)
	var dir := Vector2(sin(b), -cos(b))
	var r: float = 0.0
	for i: int in 400:
		if Seabed.is_land(_c + dir * (i * 5.0)):
			r = i * 5.0
	return r


func _at(bearing_deg: float, off_m: float) -> Vector2:
	var b: float = deg_to_rad(bearing_deg)
	var i: int = roundi(bearing_deg / 5.0) % 72
	return _c + Vector2(sin(b), -cos(b)) * (_shore[i] + off_m)


func _waypoint(i: int) -> Vector2:
	var w: Array = ROUTE[i]
	if float(w[1]) < 0.0:
		return _c + Vector2(-WEST_END_M, 0.0)
	return _at(float(w[0]), float(w[1]))


func _go() -> void:
	boat.autopilot.set_destination(_waypoint(_leg), &"point", &"lee_sail")


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	if _leg == 0:
		mark("open_out")
	_leg += 1
	if _leg >= ROUTE.size():
		_chart_t = Clock.sim_time
		return
	_next = true


## The full chart over the island, wind lines on.
func _chart_view() -> void:
	var fc: FullChart = world.get("full_chart") as FullChart
	if fc == null:
		finish()
		return
	fc.open()
	mark("chart_lee")
	fc.wind_lines.enabled = true
	fc.chart.m_per_px = CHART_M_PER_PX
	fc.chart.center = _c + Vector2(-700.0, 0.0)
	fc.hovered = {}
	fc.set_cursor_px(fc.chart.world_to_view(_at(LEE_BEARING_DEG, 300.0)))
