class_name AiBoat
extends Node3D
## One AI boat (#66, spec section 26 and M11): a cheap kinematic model, not the player's
## physics. Sloops sail at the polar speed for their wind angle, beat and run in tacks and
## jibes, and motor in harbours and calms; motorboats and the freighter run at their speed
## toward the route's waypoints, slowing in marinas. The boat follows its route out to a stop
## (off a dock or at an anchorage), waits, and comes home the same way; between trips it lies
## in its home berth. Traffic decides its actions under the rules of the road (avoid_*), moves
## it on rails during passages, and keeps its timetable. It is a moving boat for the hull
## contact layer (ContactWorld.moving: pos, heading, vel, yaw_rate, outline, mass,
## add_contact_force) and bobs on Waves.height (visual only).

## FERRY and FISHING (#11): the Northern Sound's car ferry and fishing boats. State FISHING: a
## fishing boat working its ground (a vessel engaged in fishing under the rules).
enum Type { SLOOP, MOTORBOAT, FREIGHTER, FERRY, FISHING }
enum State { DOCKED, LEAVING, UNDERWAY, STOPPED, FISHING }

const KN: float = 0.514444
const SHIP_MAST_TOP_M: float = 15.4
const SLOOP_MESH_M: float = 9.75  # BoatMeshes.sloop_mesh length
const MOTOR_MESH_M: float = 10.0
const SHIP_MESH_M: float = 34.0
const ARRIVE_M: float = 1.5  # snaps into the berth or onto the stop this close
const HARBOUR_REACH_M: float = 4.0  # waypoints in a harbour are reached this close
const ROUTE_TAIL_M: float = 25.0  # speed ramps down over the last metres to a stop
const PROBE_EVERY_S: float = 0.5
const TACK_COOLDOWN_S: float = 15.0
const BEAR_AWAY_MAX_DEG: float = 165.0
## avoid_heading ON_ROUTE: the action only slows the boat down (a harbour stop, a slow-down instead
## of a turn); it keeps steering along its route (#11).
const ON_ROUTE: float = -1.0
const FISH_REACH_M: float = 15.0  # a work point counts as reached inside this radius
const HORN_Y_M: float = 3.0
const HORN_CUE: StringName = &"ship_horn_prolonged"
## Saved by name (#57 style).
const SAVE_KEYS: Array[String] = [
	"heading",
	"speed",
	"route_index",
	"wp",
	"outbound",
	"next_depart",
	"stop_until",
	"hold_t",
	"sailing",
	"side",
	"leg_t",
	"leg_len",
	"avoiding",
	"avoid_heading",
	"avoid_t",
	"avoid_speed",
	"avoid_rule17",
	"trips",
	"work_i",
	"ice_t",
	"ice_slow",
]

var data: AiBoatData
var cfg: TrafficConfig
var id: StringName
var type: Type = Type.SLOOP
## Issue #66's interface (world x, z; compass rad; m/s along the heading, negative astern).
var pos: Vector2 = Vector2.ZERO
var heading: float = 0.0
var speed: float = 0.0
var on_rails: bool = false
var state: State = State.DOCKED
## ContactWorld.moving fields.
var vel: Vector2 = Vector2.ZERO
var yaw_rate: float = 0.0
var outline: PackedVector2Array
var mass: float = 0.0  # 0 = immovable
## The trip: route_index into data.routes, wp the next waypoint index along `route`
## (outbound: 0 -> end; home: end -> 0).
var route: PackedVector2Array = PackedVector2Array()
var route_index: int = -1
var wp: int = 0
var outbound: bool = true
var next_depart: float = 0.0  # game time of the next departure (DOCKED)
var stop_until: float = 0.0  # game time the stop ends (STOPPED)
var trips: int = 0
var work_i: int = 0  # FISHING: the next point of data.work_route
## Timetable record (#11): the game time the last trip left, and how late it was after its slot.
var departed_at: float = -1.0
var late_s: float = 0.0
var hold_t: float = 0.0  # seconds left of the hold after a contact
## Sailing (sloops): side +1 wind from starboard; the leg timer and its length.
var sailing: bool = false
var side: int = 1
var leg_t: float = 0.0
var leg_len: float = 180.0
var twa: float = 0.0  # signed true wind angle now (+ from starboard)
var tws: float = 0.0  # m/s
var wind_from: float = 0.0
## Rules of the road (Traffic sets them): a locked heading and a speed factor until clear.
var avoiding: bool = false
var avoid_heading: float = 0.0
var avoid_t: float = 0.0  # seconds into the current action
var avoid_speed: float = 1.0
var avoid_rule17: bool = false
var avoid_other: StringName = &""
var yielded_to: StringName = &""  # a harbour stand-off this boat won: not avoided again
## Learn encounters: a straight run, always a ship in a channel (the freighter case).
var encounter: bool = false
var force_channel: bool = false
var in_channel: bool = false
var in_harbour: bool = false
var contacts: int = 0  # contact episodes with this boat (tests)
var speed_cap: float = INF  # m/s; #87: Traffic.speed_cap_mps (safe speed in fog)
var boost: float = 1.0  # #135: ground covered per unit of speed (Traffic sets it); vel includes it
var ice_t: float = 1.0  # #18: s since it looked at the ice (starts due: its first step looks)
var ice_slow: bool = false  # #18: it was in or just before the zone when it last looked
var harbour_hold: bool = false  # #11: waiting outside the harbour for a boat leaving (Traffic)

var _hull_r: float = -1.0  # hull_radius(), made on first use
var _far_y: float = NAN  # #118: the long waves' height under a far boat
var _ride_turn: int = randi() % 3
var _push: Vector2 = Vector2.ZERO  # contact push velocity (decays)
var _probe_t: float = 0.0
var _shoal: bool = false
var _glide_v: Vector2 = Vector2.ZERO  # velocity while gliding into the berth
var _tack_cool: float = 0.0
var _rng := RandomNumberGenerator.new()
var _substep_h: float = 1.0 / 120.0
var _visual: Node3D
var _sails: MeshInstance3D
var _lights: AiLights
var _day_shape: MeshInstance3D


## Sets the boat up from its data at its home berth (no visual when headless_only).
func setup(d: AiBoatData, c: TrafficConfig, seed_value: int) -> void:
	data = d
	cfg = c
	id = d.id
	name = "AiBoat_%s" % d.id
	type = d.type as Type
	mass = d.mass_kg
	_rng.seed = seed_value
	var hull: PackedVector2Array = BoatTypes.default_type().outline  # the design sloop's shape
	outline = HullOutline.scaled(hull, d.length_m)
	if type == Type.FREIGHTER or type == Type.FERRY:  # a box-like ship: widen to its beam
		var w: PackedVector2Array = PackedVector2Array()
		var k: float = d.beam_m / (2.0 * 1.78 * d.length_m / 9.74)
		for p: Vector2 in outline:
			w.append(Vector2(p.x, p.y * k))
		outline = w
	var bc: BoatConfig = load("res://data/boats/sloop32_physics.tres") as BoatConfig
	if bc != null:
		_substep_h = 1.0 / maxf(bc.substep_hz, 1.0)
	pos = d.home_pos
	heading = deg_to_rad(d.home_heading_deg)
	_build_visual()
	_update_visual()


## Issue #66's vessel dict for Colregs.
func vessel() -> Dictionary:
	var kind: Colregs.Kind = Colregs.Kind.POWER
	if type == Type.SLOOP and sailing:
		kind = Colregs.Kind.SAIL
	elif type == Type.FREIGHTER:
		kind = Colregs.Kind.SHIP_IN_CHANNEL
	elif state == State.FISHING:
		kind = Colregs.Kind.FISHING
	return {
		"pos": pos,
		"vel": vel,
		"heading": heading,
		"kind": kind,
		"tack": (1 if twa >= 0.0 else -1) if kind == Colregs.Kind.SAIL else 0,
		"in_channel": in_channel or force_channel,
		"length": data.length_m,
		"wind_from": wind_from,
		"id": id,
		"name": TranslationServer.translate(data.name_key) if data.name_key != "" else "",
		"moving": is_moving(),
	}


## The radius of a circle round the hull (its outline's farthest point), metres.
func hull_radius() -> float:
	if _hull_r < 0.0:
		_hull_r = HullOutline.radius(outline)
	return _hull_r


## Underway (not lying in its berth or at its stop).
func is_moving() -> bool:
	return state == State.LEAVING or state == State.UNDERWAY or state == State.FISHING


## Stop and wait (#66: after any contact).
func hold_after_contact() -> void:
	hold_t = cfg.hold_s
	speed = 0.0


## Hull contact (#90): the reaction force of one player sub-step (world, N).
func add_contact_force(force: Vector2, _at: Vector2) -> void:
	if hold_t <= 0.0:
		contacts += 1
	hold_after_contact()
	if mass > 0.0:
		_push += force * _substep_h / mass


## Leaves for route i (a trip out).
func depart(i: int) -> void:
	if data.routes.is_empty():
		return
	route_index = clampi(i, 0, data.routes.size() - 1)
	route = data.routes[route_index]
	outbound = true
	trips += 1
	departed_at = Clock.game_time
	if data.reverse_out and route.size() > 1:
		state = State.LEAVING
		wp = 1
	else:
		state = State.UNDERWAY
		wp = mini(1, route.size() - 1)
	speed = 0.0


## Midday start (#11): the boat is already on its ground, working until `until` (game time).
func place_working(i: int, until: float) -> void:
	route_index = clampi(i, 0, data.routes.size() - 1)
	route = data.routes[route_index]
	outbound = true
	trips += 1
	wp = route.size() - 1
	pos = route[wp]
	heading = _bearing(route[maxi(wp - 1, 0)], pos)
	stop_until = until
	_begin_working()
	_update_visual()


func _begin_working() -> void:
	state = State.FISHING
	work_i = 1 % data.work_route.size()
	sailing = false
	avoiding = false


## Starts the way home from the stop.
func go_home() -> void:
	if route.size() < 2:
		state = State.DOCKED
		return
	outbound = false
	state = State.UNDERWAY
	wp = route.size() - 2


## Learn encounters: a straight run from p along h at kn knots for `length_m`.
func start_run(p: Vector2, h: float, kn: float, length_m: float) -> void:
	encounter = true
	pos = p
	heading = h
	var dir := Vector2(sin(h), -cos(h))
	route = PackedVector2Array([p, p + dir * length_m * 0.5, p + dir * length_m])
	data.speed_kn = kn
	outbound = true
	state = State.UNDERWAY
	wp = 1
	speed = kn * KN
	vel = dir * speed
	_update_visual()


## One simulation step. `harbours` are marina centres (the slow zone around them).
func step(dt: float, harbours: PackedVector2Array) -> void:
	_read_wind()
	in_harbour = false
	for h: Vector2 in harbours:
		if pos.distance_to(h) < cfg.harbour_m:
			in_harbour = true
	if hold_t > 0.0:
		hold_t -= dt
		speed = move_toward(speed, 0.0, _accel() * 4.0 * dt)
	match state:
		State.DOCKED, State.STOPPED:
			speed = 0.0
			sailing = false
		State.LEAVING:
			_step_leaving(dt)
		State.UNDERWAY:
			_step_underway(dt)
		State.FISHING:
			_step_fishing(dt)
	_integrate(dt)
	_update_visual()


## Rails (passage mode, spec I5): along the route at the nominal speed, no rules, no contact.
func step_rails(dt: float) -> void:
	if not is_moving():
		return
	if state == State.FISHING:  # #11: a boat working its ground keeps its place
		speed = 0.0
		vel = Vector2.ZERO
		_update_visual()
		return
	state = State.UNDERWAY
	var left: float = maxf(_nominal_mps(), 1.0) * dt * boost
	while left > 0.0 and state == State.UNDERWAY:
		var tgt: Vector2 = route[wp]
		var d: float = pos.distance_to(tgt)
		if d > left:
			heading = _bearing(pos, tgt)
			pos += (tgt - pos) / d * left
			left = 0.0
		else:
			pos = tgt
			left -= d
			_reached()
	speed = _nominal_mps() if is_moving() else 0.0
	vel = Vector2(sin(heading), -cos(heading)) * speed * boost
	_update_visual()


func _step_leaving(dt: float) -> void:
	var tgt: Vector2 = route[wp]
	var back := Vector2(-sin(heading), cos(heading))
	var d: float = (tgt - pos).dot(back)
	var v: float = -minf(cfg.berth_kn * KN, sqrt(maxf(d, 0.0) * _accel()) + 0.1)
	speed = move_toward(speed, v if hold_t <= 0.0 else 0.0, _accel() * dt)
	if d <= 0.3:
		speed = 0.0
		state = State.UNDERWAY
		wp = mini(wp + 1, route.size() - 1)


func _step_underway(dt: float) -> void:
	var tgt: Vector2 = route[wp]
	var last: bool = (outbound and wp == route.size() - 1) or (not outbound and wp == 0)
	var d: float = pos.distance_to(tgt)
	if last and not outbound and not encounter:
		_glide_home(dt, d)
		return
	var reach: float = HARBOUR_REACH_M if (in_harbour or last) else cfg.reach_m
	if sailing and not last:
		reach = cfg.sail_reach_m
	if last:
		reach = ARRIVE_M
	# Never closer than 1.5 turning radii: a waypoint inside the turning circle is never hit.
	var r_turn: float = absf(speed) / deg_to_rad(_turn_deg_s())
	reach = maxf(reach, 1.5 * minf(r_turn, cfg.corner_r_m))
	if d <= reach or (not last and _passed(tgt)):
		_reached()
		return
	var want_sail: bool = (
		type == Type.SLOOP
		and not in_harbour
		and tws >= cfg.sail_min_kn * KN
		and d > cfg.sail_reach_m
	)
	if want_sail != sailing:
		sailing = want_sail
		side = 1 if twa >= 0.0 else -1
		leg_t = 0.0
	var v: float = _nominal_mps()
	# Pure pursuit: aim at the point lookahead metres along the route (cuts corners gently, never
	# circles a waypoint).
	var look: float = maxf(cfg.lookahead_min_m, absf(speed) * cfg.lookahead_s)
	var course: float = _bearing(pos, _pursuit_point(look))
	var target_h: float = _sail_heading(dt, _bearing(pos, tgt)) if sailing else course
	if not sailing:
		v = minf(v, _corner_speed())
	if avoiding:
		avoid_t += dt
		if _shallow_ahead(dt):  # the give-way turn runs into shallows: back on the route, slow
			avoid_heading = ON_ROUTE
			avoid_speed = minf(avoid_speed, cfg.slow_factor)
		target_h = course if (data.keep_route or avoid_heading < 0.0) else avoid_heading
		v *= avoid_speed
	elif not sailing and _shallow_ahead(dt):
		v = minf(v, cfg.harbour_kn * KN)  # off the route over shallows: slow, back onto it
		target_h = _bearing(pos, _pursuit_point(cfg.lookahead_min_m))
	if in_harbour:
		v = minf(v, cfg.harbour_kn * KN)
	if last or (not encounter and _left_on_route() < ROUTE_TAIL_M * 4.0):
		v = minf(v, sqrt(2.0 * _accel() * _left_on_route()) + 0.25)
	if not sailing and absf(angle_difference(heading, target_h)) > deg_to_rad(cfg.big_turn_deg):
		v = minf(v, cfg.big_turn_kn * KN)  # a big turn (leaving a stop, a sharp bend): slowly
	if hold_t > 0.0:
		v = 0.0
	_turn_toward(target_h, dt)
	speed = move_toward(speed, v, _accel() * dt)


## FISHING (#11): along the ground's work route at work_kn, slowly turning at its ends. A boat
## engaged in fishing stands on; it still turns for the Rule 17 last-moment action and stops for
## shallow water or a contact.
func _step_fishing(dt: float) -> void:
	var pts: PackedVector2Array = data.work_route
	var tgt: Vector2 = pts[work_i]
	if pos.distance_to(tgt) <= FISH_REACH_M:
		work_i = (work_i + 1) % pts.size()
		tgt = pts[work_i]
	var target_h: float = _bearing(pos, tgt)
	var v: float = minf(data.work_kn * KN, speed_cap)
	if avoiding:
		avoid_t += dt
		if avoid_heading >= 0.0:
			target_h = avoid_heading
		v *= avoid_speed
	elif _shallow_ahead(dt):
		v = 0.0
	if absf(angle_difference(heading, target_h)) > deg_to_rad(cfg.big_turn_deg):
		v = minf(v, cfg.big_turn_kn * KN)
	if hold_t > 0.0 or harbour_hold:
		v = 0.0
	_turn_toward(target_h, dt)
	speed = move_toward(speed, v, _accel() * dt)


## The last metres into the home berth: straight at the berth at berth speed, the bow swinging
## to the berth's heading (a ship as if by its tugs), then lie there.
func _glide_home(dt: float, d: float) -> void:
	var v: float = minf(cfg.berth_kn * KN, sqrt(2.0 * cfg.small_accel_mps2 * d) + 0.1)
	if hold_t > 0.0 or (avoiding and avoid_speed <= 0.0):
		v = 0.0
	speed = move_toward(speed, v, _accel() * 2.0 * dt)
	var home_h: float = deg_to_rad(data.home_heading_deg)
	var rate: float = deg_to_rad(maxf(_turn_deg_s(), cfg.berth_turn_deg_s)) * dt
	var dh: float = angle_difference(heading, home_h)
	heading = wrapf(heading + clampf(dh, -rate, rate), 0.0, TAU)
	yaw_rate = clampf(dh, -rate, rate) / maxf(dt, 1e-6)
	var step: float = minf(speed * dt, d)
	if d > 1e-4:
		pos += (route[0] - pos) / d * step
	_glide_v = (route[0] - pos).normalized() * speed if d > 1e-3 else Vector2.ZERO
	if d - step <= ARRIVE_M * 0.2 and absf(dh) < deg_to_rad(5.0):
		_reached()


## The point `ahead` metres along the route from pos's projection on the current leg.
func _pursuit_point(ahead: float) -> Vector2:
	var a: Vector2 = route[_prev_wp()]
	var b: Vector2 = route[wp]
	var leg: Vector2 = b - a
	var t: float = 0.0
	if leg.length_squared() > 1e-6:
		t = clampf((pos - a).dot(leg) / leg.length_squared(), 0.0, 1.0)
	var p: Vector2 = a + leg * t
	var left: float = ahead
	var off := Vector2.ZERO  # keep to the starboard side of the route (both ways pass port to port)
	var end_i: int = route.size() - 1
	var berth_side: bool = mini(wp, _prev_wp()) < (2 if data.reverse_out else 1)
	if not berth_side and maxi(wp, _prev_wp()) < end_i and leg.length_squared() > 1e-6:
		var dir: Vector2 = leg.normalized()
		off = Vector2(-dir.y, dir.x) * cfg.keep_right_m
	var i: int = wp
	var step_i: int = 1 if outbound else -1
	var end: int = route.size() - 1 if outbound else 0
	while true:
		var seg: float = p.distance_to(route[i])
		if seg >= left or i == end:
			var q: Vector2 = (
				p + (route[i] - p).normalized() * minf(left, seg) if seg > 1e-6 else route[i]
			)
			return q + off
		left -= seg
		p = route[i]
		i += step_i
	return route[i] + off


## Speed for the turn at the next waypoint: tight turns at most turn rate x corner_r_m.
func _corner_speed() -> float:
	var end: int = route.size() - 1 if outbound else 0
	if wp == end:
		return INF
	var nxt: Vector2 = route[wp + (1 if outbound else -1)]
	var a: Vector2 = route[wp] - route[_prev_wp()]
	var b: Vector2 = nxt - route[wp]
	if a.length_squared() < 1e-6 or b.length_squared() < 1e-6:
		return INF
	var turn: float = absf(a.angle_to(b))
	if turn < deg_to_rad(cfg.corner_min_deg):
		return INF
	var dist: float = pos.distance_to(route[wp])
	var v_turn: float = deg_to_rad(_turn_deg_s()) * cfg.corner_r_m
	# Braking in time: the speed from which the boat can still slow to v_turn by the corner.
	return sqrt(v_turn * v_turn + 2.0 * _accel() * maxf(0.0, dist - cfg.corner_r_m * 1.5))


## Shallow water (under draft + probe_clear_m) a few seconds ahead (checked every 0.5 s).
func _shallow_ahead(dt: float) -> bool:
	_probe_t -= dt
	if _probe_t > 0.0:
		return _shoal
	_probe_t = PROBE_EVERY_S
	var dist: float = maxf(cfg.lookahead_min_m, absf(speed) * cfg.lookahead_s * 2.0)
	var ahead: Vector2 = pos + Vector2(sin(heading), -cos(heading)) * dist
	_shoal = Seabed.depth_below_lat(ahead) < data.draft_m + cfg.probe_clear_m
	return _shoal


## Heading for a sloop under sail toward `course` (spec M11): beat at the polar's best TWA,
## run at jibe_twa_deg, tack or jibe on the leg timer, at the layline, at the corridor edge or
## before shallow water.
func _sail_heading(dt: float, course: float) -> float:
	var tws_kn: float = tws / KN
	var beat: float = deg_to_rad(Polars.best_upwind_twa(tws_kn))
	var run: float = deg_to_rad(cfg.jibe_twa_deg)
	var off: float = angle_difference(wind_from, course)  # course - wind direction
	var aoff: float = absf(off)
	_tack_cool -= dt
	if aoff >= beat and aoff <= run:
		side = 1 if off < 0.0 else -1
		leg_t = 0.0
		return course
	leg_t += dt
	var upwind: bool = aoff < beat
	var lay: float = beat if upwind else PI - run
	var rel: float = off if upwind else angle_difference(wind_from + PI, course)
	var sgn: int = 1 if upwind else -1
	if -side * rel * sgn >= lay:  # laid: straight at it
		return course
	var flip: bool = leg_t >= leg_len or side * rel * sgn >= lay + 0.05
	if _cross_track() > cfg.corridor_m and _cross_track_growing():
		flip = true
	_probe_t -= dt
	if _probe_t <= 0.0:
		_probe_t = PROBE_EVERY_S
		var ahead: Vector2 = pos + Vector2(sin(heading), -cos(heading)) * cfg.probe_m
		if Seabed.depth_below_lat(ahead) < data.draft_m + cfg.probe_clear_m:
			flip = true
	if flip and _tack_cool <= 0.0:
		side = -side
		leg_t = 0.0
		leg_len = _rng.randf_range(cfg.tack_min_s, cfg.tack_max_s)
		_tack_cool = TACK_COOLDOWN_S
	if upwind:
		return wind_from - side * beat
	return wind_from - side * run


## Past the waypoint along its leg and near it (a boat that cannot turn tight enough to hit it
## within the reach radius goes on to the next one instead of circling it).
func _passed(tgt: Vector2) -> bool:
	var a: Vector2 = route[_prev_wp()]
	var leg: Vector2 = tgt - a
	if leg.length_squared() < 1e-6 or pos.distance_to(tgt) > cfg.lookahead_min_m * 3.0:
		return false
	return (pos - tgt).dot(leg) > 0.0


## Compass bearing of the current leg (previous waypoint to the next).
func leg_bearing() -> float:
	if state == State.FISHING or route.is_empty():
		return heading
	return _bearing(route[_prev_wp()], route[wp])


## How far the boat is off its route (the current leg's line).
func off_route() -> float:
	if state == State.FISHING or not is_moving() or route.is_empty():
		return 0.0
	return _cross_track()


## Distance of pos from the current leg's line (previous waypoint to the next).
func _cross_track() -> float:
	var a: Vector2 = route[_prev_wp()]
	var b: Vector2 = route[wp]
	var ab: Vector2 = b - a
	if ab.length_squared() < 1e-6:
		return 0.0
	return absf(ab.normalized().cross(pos - a))


func _cross_track_growing() -> bool:
	var a: Vector2 = route[_prev_wp()]
	var b: Vector2 = route[wp]
	var n: Vector2 = (b - a).normalized()
	var s: float = signf(n.cross(pos - a))
	return signf(n.cross(vel)) == s


func _prev_wp() -> int:
	return clampi(wp - 1 if outbound else wp + 1, 0, route.size() - 1)


## Metres along the route to its end (this leg's remaining distance plus the legs after it).
func _left_on_route() -> float:
	var total: float = pos.distance_to(route[wp])
	var i: int = wp
	var step_i: int = 1 if outbound else -1
	var end: int = route.size() - 1 if outbound else 0
	while i != end:
		total += route[i].distance_to(route[i + step_i])
		i += step_i
	return total


func _reached() -> void:
	var end: int = route.size() - 1 if outbound else 0
	if wp != end:
		wp += 1 if outbound else -1
		return
	speed = 0.0
	sailing = false
	avoiding = false
	if encounter:
		state = State.STOPPED
		return
	if outbound:
		stop_until = AiSchedule.stop_end(data, Clock.game_time, _rng)
		if data.work_route.size() > 1:
			_begin_working()
		else:
			state = State.STOPPED
	else:
		state = State.DOCKED
		pos = data.home_pos
		heading = deg_to_rad(data.home_heading_deg)
		if data.daily:
			next_depart = AiSchedule.next_departure(data, Clock.game_time, _rng)
		elif data.round_h <= 0.0:
			var w: float = _rng.randf_range(data.wait_h_min, data.wait_h_max)
			next_depart = Clock.game_time + w * 3600.0


func _turn_toward(h: float, dt: float) -> void:
	var rate: float = deg_to_rad(_turn_deg_s())
	var d: float = angle_difference(heading, h)
	var turn: float = clampf(d, -rate * dt, rate * dt)
	heading = wrapf(heading + turn, 0.0, TAU)
	yaw_rate = turn / maxf(dt, 1e-6)


func _integrate(dt: float) -> void:
	var fwd := Vector2(sin(heading), -cos(heading))
	if state == State.DOCKED or state == State.STOPPED:
		yaw_rate = 0.0
	_push *= exp(-dt / maxf(cfg.push_decay_s, 0.01))
	if _gliding():
		vel = _glide_v + _push  # _glide_home moved the boat already
		pos += _push * dt
	else:
		vel = fwd * speed * boost + _push
		if data.feels_current and is_moving() and Seabed.has_region():
			vel += Waves.current(pos) * boost  # #11: the tide carries the boat (steering corrects)
		pos += vel * dt
	twa = angle_difference(heading, wind_from)


func _read_wind() -> void:
	if Wind.main == null:
		tws = 0.0
		return
	var sf: Vector2 = Wind.main.speed_from_at(pos)
	tws = sf.x
	wind_from = sf.y
	twa = angle_difference(heading, wind_from)


## Speed through the water it aims for now (before harbour and stop limits).
func _nominal_mps() -> float:
	var v: float = data.speed_kn * KN
	if type == Type.SLOOP:
		v = cfg.sloop_motor_kn * KN
		if sailing:
			v = Polars.speed_kn(tws / KN, absf(rad_to_deg(twa))) * KN
	return minf(v, speed_cap)


func _accel() -> float:
	if type == Type.FERRY:
		return cfg.ferry_accel_mps2
	return cfg.ship_accel_mps2 if type == Type.FREIGHTER else cfg.small_accel_mps2


func _turn_deg_s() -> float:
	if state == State.FISHING:
		return cfg.work_turn_deg_s
	match type:
		Type.FREIGHTER:
			return cfg.ship_turn_deg_s
		Type.FERRY:
			return cfg.ferry_turn_deg_s
		Type.MOTORBOAT, Type.FISHING:
			return cfg.motor_turn_deg_s
	return cfg.sloop_turn_deg_s


func _gliding() -> bool:
	return state == State.UNDERWAY and not outbound and wp == 0 and not encounter


## The lights mode for this boat now.
func light_mode() -> NavLights.Mode:
	if state == State.DOCKED or not AiLights.lights_time():
		return NavLights.Mode.OFF
	if state == State.FISHING:
		return NavLights.Mode.FISHING
	if state == State.STOPPED and data.anchor_at_stop:
		return NavLights.Mode.ANCHORED
	if type == Type.SLOOP and sailing:
		return NavLights.Mode.SAILING
	return NavLights.Mode.MOTORING


static func _bearing(a: Vector2, b: Vector2) -> float:
	var d: Vector2 = b - a
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


# --- visual ---


func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var mi := MeshInstance3D.new()
	mi.name = "Hull"
	var k: float = 1.0
	match type:
		Type.SLOOP:
			mi.mesh = BoatMeshes.sloop_mesh(data.hull_color, data.trim_color)
			k = data.length_m / SLOOP_MESH_M
		Type.MOTORBOAT:
			mi.mesh = BoatMeshes.motorboat_mesh(data.hull_color, data.trim_color)
			k = data.length_m / MOTOR_MESH_M
		Type.FREIGHTER:
			mi.mesh = AiBoatMeshes.ship_mesh(data.hull_color)
			k = data.length_m / SHIP_MESH_M
		Type.FERRY:
			mi.mesh = AiBoatMeshes.ferry_mesh(data.hull_color, data.trim_color)
			k = data.length_m / AiBoatMeshes.FERRY_MESH_M
		Type.FISHING:
			mi.mesh = AiBoatMeshes.fishing_mesh(data.hull_color, data.trim_color, data.trawl)
			k = data.length_m / AiBoatMeshes.FISH_MESH_M
	mi.material_override = BoatMeshes.material()
	mi.scale = Vector3.ONE * k
	mi.visibility_range_end = Island.LOD_IMPOSTOR_M
	_visual.add_child(mi)
	if type == Type.SLOOP:
		_sails = MeshInstance3D.new()
		_sails.name = "Sails"
		_sails.mesh = AiBoatMeshes.sails_mesh()
		_sails.material_override = LowPoly.material(true, 0.8)
		_sails.scale = Vector3.ONE * k
		_sails.visibility_range_end = Island.LOD_IMPOSTOR_M
		_sails.visible = false
		_visual.add_child(_sails)
	elif type == Type.FREIGHTER:
		var mast := MeshInstance3D.new()
		mast.name = "Mast"
		mast.mesh = AiBoatMeshes.ship_mast_mesh(SHIP_MAST_TOP_M)
		mast.material_override = BoatMeshes.material()
		mast.visibility_range_end = Island.LOD_IMPOSTOR_M
		_visual.add_child(mast)
	if type == Type.FISHING:
		_day_shape = MeshInstance3D.new()
		_day_shape.name = "DayShape"
		_day_shape.mesh = AiBoatMeshes.fishing_day_shape()
		_day_shape.material_override = LowPoly.material(true, 0.9)
		_day_shape.scale = Vector3.ONE * k
		_day_shape.visibility_range_end = Island.LOD_IMPOSTOR_M
		_day_shape.visible = false
		_visual.add_child(_day_shape)
	_lights = AiLights.new()
	_lights.name = "Lights"
	_visual.add_child(_lights)
	_lights.build(type, data.length_m, data.trawl)


## The water under the boat. Issue #118: with big seas on, a boat far from the camera rides the long
## waves alone, worked out every few steps and in turns.
func _water_y() -> float:
	if Waves.is_far(pos):
		_ride_turn += 1
		if is_nan(_far_y) or _ride_turn % Swell.cfg().ride_every == 0:
			_far_y = Waves.swell_height(pos)
		return _far_y
	_far_y = NAN
	return Waves.tide_m if on_rails else Waves.height(pos)


func _update_visual() -> void:
	if _visual == null:
		return
	position = Vector3(pos.x, _water_y(), pos.y)
	var heel: float = 0.0
	if sailing and _sails != null:
		var f: float = minf(1.0, (tws / KN) / maxf(cfg.heel_full_kn, 0.1))
		heel = deg_to_rad(cfg.heel_max_deg) * f * (1.0 if twa >= 0.0 else -1.0)
	# Compass heading h: the bow (-Z) points to (sin h, -cos h): a rotation of -h about +Y.
	# Heel: wind from starboard (twa > 0) leans the mast to port (a roll about -Z).
	basis = Basis(Vector3.UP, -heading) * Basis(Vector3.FORWARD, -heel)
	if _sails != null:
		_sails.visible = sailing
		if sailing:
			_sails.scale.x = absf(_sails.scale.x) * (-1.0 if twa >= 0.0 else 1.0)
	if _day_shape != null:
		_day_shape.visible = state == State.FISHING
	_lights.show_mode(light_mode())


func lights() -> AiLights:
	return _lights


# --- save ---


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for k: String in SAVE_KEYS:
		d[k] = get(k)
	d["state"] = State.keys()[state]
	d["pos"] = [pos.x, pos.y]
	d["push"] = [_push.x, _push.y]
	d["rng"] = str(_rng.state)
	d["avoid_other"] = String(avoid_other)
	d["yielded_to"] = String(yielded_to)
	d["probe_t"] = _probe_t
	d["shoal"] = _shoal
	d["tack_cool"] = _tack_cool
	return d


func from_dict(d: Dictionary) -> void:
	for k: String in SAVE_KEYS:
		if not d.has(k):
			continue
		match typeof(get(k)):
			TYPE_BOOL:
				set(k, bool(d[k]))
			TYPE_INT:
				set(k, int(d[k]))
			_:
				set(k, float(d[k]))
	state = maxi(0, State.keys().find(str(d.get("state", "DOCKED")))) as State
	var p: Array = d.get("pos", [pos.x, pos.y])
	pos = Vector2(float(p[0]), float(p[1]))
	var q: Array = d.get("push", [0.0, 0.0])
	_push = Vector2(float(q[0]), float(q[1]))
	if d.has("rng"):
		_rng.state = int(str(d["rng"]))
	avoid_other = StringName(str(d.get("avoid_other", "")))
	yielded_to = StringName(str(d.get("yielded_to", "")))
	_probe_t = float(d.get("probe_t", 0.0))
	_shoal = bool(d.get("shoal", false))
	_tack_cool = float(d.get("tack_cool", 0.0))
	route = PackedVector2Array()
	if route_index >= 0 and route_index < data.routes.size():
		route = data.routes[route_index]
	if route.is_empty() and state != State.DOCKED:
		state = State.DOCKED
		pos = data.home_pos
	vel = Vector2(sin(heading), -cos(heading)) * speed + _push
	_update_visual()
