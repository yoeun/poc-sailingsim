class_name MarinaBot
extends LessonBot
## Tests only (ticket 64): shared manoeuvres of the Port Calder lessons (K8, C1, C2, C3, C14):
## engine start in neutral, casting off, backing out of a slip, motoring along waypoints, the
## marina entrance and a slow approach to a berth. All through routed commands and the stick.

const ENTRANCE_GAP := Vector2(-427.0, 151.0)  # between the breakwater lights
const ENTRANCE_POINT := Vector2(-483.27, 171.37)  # DockData.entrance_point, 60 m outside
const OUT_GATE := Vector2(-567.8, 202.2)  # between Port Calder's green can 1 and red nun 2
const SAFE_WATER := Vector2(-802.76, 287.66)
const FAIRWAY := Vector2(-300.0, 162.0)  # clear water south of the visitor slips

var _wp: int = 0


## The berth marker (world x, z) of "<dock>#<n>".
func berth_pos(id: String) -> Vector2:
	var b: Transform3D = berth_xf(id)
	return Vector2(b.origin.x, b.origin.z)


func berth_heading(id: String) -> float:
	return DockPath.berth_heading(berth_xf(id))


func berth_xf(id: String) -> Transform3D:
	var md: ManualDocking = world.get(&"manual_docking") as ManualDocking
	var dock := StringName(id.get_slice("#", 0))
	for d: DockData in md.docks:
		if d.id == dock:
			return d.berths[id.get_slice("#", 1).to_int()]
	return Transform3D()


func docking() -> ManualDocking:
	return world.get(&"manual_docking") as ManualDocking


## Presses the engine button once while the engine is off (lever wherever it is now).
func press_start() -> void:
	if motor.state == Motor.State.OFF and queue_empty() and not mem.has("start_pressed"):
		mem["start_pressed"] = true
		cmd("engine_toggle")


## Lever to neutral, then start; true once running.
func start_engine() -> bool:
	if motor.state == Motor.State.RUNNING:
		return true
	if motor.step_index != 2:
		throttle_to(2)
		return false
	press_start()
	return false


## Hold A once: lines off (or the mooring dropped).
func cast_off() -> void:
	if docking().state != ManualDocking.State.FREE and queue_empty() and not mem.has("cast"):
		mem["cast"] = true
		cmd("secure")


## Steer for a heading while going astern (the rudder works the other way round).
func helm_astern(heading_of_stern: float) -> void:
	# heading_of_stern: the direction the stern should travel. Keep the bow on its opposite.
	var want_bow: float = wrapf(heading_of_stern + PI, 0.0, TAU)
	var err: float = angle_difference(want_bow, p.heading)
	var lim: float = deg_to_rad(p.cfg.rudder_max_deg)
	var rud: float = clampf(1.2 * err + 1.0 * p.yaw_rate, -lim, lim)
	out["steer"] = rud / lim


## Follow points (world x, z) ahead under power at lever step `step`; true when the last one is
## within `last_r` m. Points are passed when within `r` m.
func follow(points: Array, step: int, r: float = 12.0, last_r: float = 8.0) -> bool:
	while _wp < points.size() - 1 and dist(points[_wp]) < r:
		_wp += 1
	var tgt: Vector2 = points[_wp]
	helm_to(tgt)
	throttle_to(step)
	return _wp == points.size() - 1 and dist(tgt) < last_r


func reset_route() -> void:
	_wp = 0


## Brings the boat into a slip from the fairway in front of it: along the fairway (side
## `from_side` = -1 coming from the left of the slip as seen entering it) at fair_m off the
## marker, a turn into the slip, then a creep along its centreline, stopping with the CoG on the
## marker; true once stopped there. touch_mps > 0: no braking at the end, so the bow meets the
## walkway at about that speed.
func dock_in(
	berth: String, fair_m: float = 13.0, from_side: float = -1.0, touch_mps: float = 0.0
) -> bool:
	var m: Vector2 = berth_pos(berth)
	var h: float = berth_heading(berth)
	var d := Vector2(sin(h), -cos(h))
	var w := Vector2(-d.y, d.x) * from_side  # along the fairway, the way the boat comes
	var rel: Vector2 = p.pos - m
	var s: float = rel.dot(d)  # < 0 before the marker
	var lat: float = rel.dot(w)  # < 0 before the slip's centreline (coming along the fairway)
	var stage: int = int(mem.get("dock_stage", 0))
	var u: float = p.u
	if stage == 0:  # to the fairway, well before the slip
		var a: Vector2 = m - d * fair_m - w * 22.0
		helm_to(a)
		if dist(a) < 70.0:
			_speed(0.9, u)
		else:
			throttle_to(3)
		if dist(a) < 6.0:
			mem["dock_stage"] = 1
		return false
	if stage == 1:  # along the fairway, slowing
		var b: Vector2 = m - d * fair_m + w * 10.0
		helm_to(b)
		_speed(0.45, u)
		if lat > -float(mem.get("turn_lead", 14.0)):
			mem["dock_stage"] = 2
		return false
	if stage == 2:  # the turn into the slip
		rudder(1.0 if angle_difference(p.heading, h) > 0.0 else -1.0)
		throttle_to(3 if u < 0.55 else 2)
		if absf(rad_to_deg(angle_difference(p.heading, h))) < 30.0:
			mem["dock_stage"] = 3
		return false
	var lat_err: float = rel.dot(Vector2(-d.y, d.x))
	var look: float = clampf(-s * 0.5, 2.5, 5.0)
	var aim: Vector2 = m + d * minf(s + look, 3.0)
	if s > -2.0:
		helm(h)
	else:
		helm_to(aim, 1.5)
	mem["s"] = s
	mem["lat"] = lat_err
	var v_want: float = clampf(0.12 + 0.04 * (-s), 0.12, 0.45)
	if s > -0.5:
		v_want = 0.0
	if touch_mps > 0.0:
		v_want = touch_mps
	if absf(lat_err) > 0.8 and s < -4.0 and u < 0.6 and touch_mps <= 0.0:
		throttle_to(3)  # off the centreline: a burst ahead for prop wash over the rudder
	else:
		_speed(v_want, u)
	return absf(s) < 1.5 and absf(u) < 0.08


func _speed(v_want: float, u: float) -> void:
	if u < v_want - 0.12:
		throttle_to(3)
	elif u > v_want + 0.05:
		throttle_to(1 if u > v_want + 0.15 else 2)
	else:
		throttle_to(2)


## Lowers the main the way the controls do: two reefs in, then the halyard (a press per state).
func drop_main() -> void:
	if not queue_empty() or controls.main_state != BoatControls.MainState.UP:
		return
	if controls.reef < 2:
		cmd("reef_in")
	else:
		cmd("main_hoist_drop")
