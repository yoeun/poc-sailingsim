class_name BowRide
extends AnimalBehaviour
## Dolphins (ticket 29): the pod approaches the bow, rides the bow wave 30–90 s (2 m ahead of
## the stem and 1 m down, each in its own slot, weaving and rolling a little, porpoising out to
## breathe every few seconds: an arc that shows the head, then the back and fin, then the
## flukes), leaps 1–3 times between them, then peels off, dives and is gone.

enum State { APPROACH, RIDE, LEAVE }

const RIDE_S := Vector2(30.0, 90.0)
const LEAPS := Vector2i(1, 3)
const AHEAD_M: float = 2.0  # ride slot ahead of the bow
const DEPTH_M: float = 1.0
const SLOT_SIDE_M: float = 1.3
const SLOT_BACK_M: float = 1.2  # each further pair rides this much further aft
const ARRIVE_M: float = 6.0
const LEAD_MAX_S: float = 15.0
const GIVE_UP_S: float = 120.0  # never reached the bow: leave
const BREATHE_EVERY_S := Vector2(2.5, 5.0)
const BREATHE_S: float = 1.6
const BREATHE_RISE_M: float = 0.25  # top of the arc: the body centre this far above the surface
const RIDE_GAIN: float = 1.5  # 1/s, back to the slot
const DEPTH_GAIN: float = 3.0  # 1/s, onto the breathing arc
const WEAVE_M: float = 1.0  # riders weave side to side about their slots
const WEAVE_PERIOD_S := Vector2(4.0, 7.0)
const WEAVE_ROLL: float = 0.35  # rad, rolling a little to look up at the boat
const LEAP_UP_MPS: float = 5.5
const LEAP_FORWARD_MPS: float = 1.5
const LEAVE_S: float = 20.0
const LEAVE_ANGLE: float = 0.9  # rad off the boat's heading
const LEAVE_DEPTH_M: float = 7.0
const SPLASH: int = 30

var _slot := Vector2.ZERO  # (side m, back m) from the ride point
var _breathe_at: float = 0.0
var _breathe_t0: float = -INF
var _leave_dir := Vector2.ZERO
var _weave_w: float = 1.0
var _weave_ph: float = 0.0


func state_name() -> String:
	return State.keys()[state]


func start(a: Animal, ml: MarineLife) -> void:
	var g: MarineGroup = a.group
	if not g.shared.has("ride_s"):
		g.shared["ride_s"] = ml.rng.randf_range(RIDE_S.x, RIDE_S.y)
		g.shared["leaps"] = ml.rng.randi_range(LEAPS.x, LEAPS.y)
		g.shared["ride_end"] = INF
		g.shared["leap_at"] = PackedFloat32Array()
	var i: int = a.index
	var side: float = 0.0 if i == 0 else (1.0 if i % 2 == 1 else -1.0)
	_slot = Vector2(
		side * SLOT_SIDE_M * (1.0 + 0.3 * float((i - 1) / 2)), float((i + 1) / 2) * SLOT_BACK_M
	)
	_breathe_at = ml.time + a.rng.randf_range(BREATHE_EVERY_S.x, BREATHE_EVERY_S.y)
	a.beat_hz = 1.2
	_weave_w = TAU / a.rng.randf_range(WEAVE_PERIOD_S.x, WEAVE_PERIOD_S.y)
	_weave_ph = a.rng.randf() * TAU


func step(a: Animal, ml: MarineLife, dt: float) -> void:
	state_t += dt
	if a.airborne:
		if a.fall(dt):
			ml.splash(a.pos, SPLASH)
		return
	match state:
		State.APPROACH:
			_approach(a, ml, dt)
		State.RIDE:
			_ride(a, ml, dt)
		_:
			_leave(a, ml, dt)


func _ride_point(ml: MarineLife) -> Vector3:
	var fwd: Vector2 = ml.boat_fwd()
	var side := Vector2(-fwd.y, fwd.x)
	var p: Vector2 = ml.bow() + fwd * (AHEAD_M - _slot.y) + side * _slot.x
	return Vector3(p.x, -DEPTH_M, p.y)


func _approach(a: Animal, ml: MarineLife, dt: float) -> void:
	var g: MarineGroup = a.group
	var target: Vector3 = _ride_point(ml)
	var d: float = Vector2(target.x - a.pos.x, target.z - a.pos.z).length()
	var bv: Vector2 = ml.boat_vel()
	var lead: float = clampf(d / maxf(a.species.swim_speed_mps, 0.1), 0.0, LEAD_MAX_S)
	var aim: Vector3 = target + Vector3(bv.x, 0.0, bv.y) * lead
	aim.y = a.swim_y(2.0)
	a.move(a.toward(aim, a.species.swim_speed_mps, 1.0), dt, 2.0)
	if d < ARRIVE_M:
		_go(State.RIDE)
		if g.shared["ride_end"] == INF:
			_start_ride(g, ml)
	elif ml.time - g.t0 > GIVE_UP_S or float(g.shared["ride_end"]) < ml.time:
		_start_leave(a, ml)


## The first dolphin at the bow starts the pod's ride clock and spreads its leaps over it.
func _start_ride(g: MarineGroup, ml: MarineLife) -> void:
	var ride: float = g.shared["ride_s"]
	g.shared["ride_end"] = ml.time + ride
	var n: int = g.shared["leaps"]
	var at := PackedFloat32Array()
	for k: int in n:
		at.append(ml.time + ride * (float(k) + 0.5 + ml.rng.randf_range(-0.25, 0.25)) / float(n))
	g.shared["leap_at"] = at


func _ride(a: Animal, ml: MarineLife, dt: float) -> void:
	var g: MarineGroup = a.group
	if ml.time >= float(g.shared["ride_end"]):
		_start_leave(a, ml)
		return
	var target: Vector3 = _ride_point(ml)
	var fwd: Vector2 = ml.boat_fwd()
	var weave: float = sin(ml.time * _weave_w + _weave_ph)
	target += Vector3(-fwd.y, 0.0, fwd.x) * weave * WEAVE_M
	a.roll = lerpf(a.roll, weave * WEAVE_ROLL, 1.0 - exp(-dt * 2.0))
	var surf: float = a.surface()
	if ml.time >= _breathe_at:
		_breathe_t0 = ml.time
		_breathe_at = ml.time + BREATHE_S + a.rng.randf_range(BREATHE_EVERY_S.x, BREATHE_EVERY_S.y)
	# Depth: 1 m down, or on the breathing arc (its vertical speed set directly, so the pitch
	# from the velocity shows the arc: nose up, level, nose down).
	var u: float = (ml.time - _breathe_t0) / BREATHE_S
	var rise: float = DEPTH_M + BREATHE_RISE_M
	var vy: float = 0.0
	target.y = surf - DEPTH_M
	if u >= 0.0 and u < 1.0:
		target.y += rise * sin(PI * u)
		vy = rise * PI / BREATHE_S * cos(PI * u)
	vy += (target.y - a.pos.y) * DEPTH_GAIN
	var bv: Vector2 = ml.boat_vel()
	var want := Vector3(bv.x, 0.0, bv.y) + (target - a.pos) * RIDE_GAIN
	a.vel = a.vel.lerp(Vector3(want.x, a.vel.y, want.z), 1.0 - exp(-dt * 4.0))
	a.vel.y = vy
	a.pos += a.vel * dt
	# The next scheduled leap goes to the dolphin whose turn it is (any rider 2 s late).
	var at: PackedFloat32Array = g.shared["leap_at"]
	if not at.is_empty() and ml.time >= at[0]:
		var turn: int = int(g.shared["leaps"]) - at.size()
		if turn % g.animals.size() == a.index or ml.time >= at[0] + 2.0:
			at.remove_at(0)
			g.shared["leap_at"] = at
			var h := Vector3(bv.x, 0.0, bv.y) + Vector3(fwd.x, 0.0, fwd.y) * LEAP_FORWARD_MPS
			a.pos.y = maxf(a.pos.y, surf - 0.3)
			a.launch(LEAP_UP_MPS, h)


func _start_leave(a: Animal, ml: MarineLife) -> void:
	_go(State.LEAVE)
	a.roll = 0.0
	var fwd: Vector2 = ml.boat_fwd()
	var s: float = signf(_slot.x) if _slot.x != 0.0 else (1.0 if a.rng.randf() < 0.5 else -1.0)
	_leave_dir = fwd.rotated(s * LEAVE_ANGLE)


func _leave(a: Animal, _ml: MarineLife, dt: float) -> void:
	var want := Vector3(_leave_dir.x, 0.0, _leave_dir.y) * a.species.swim_speed_mps
	want.y = (a.swim_y(LEAVE_DEPTH_M) - a.pos.y) * 0.5
	a.move(want, dt, 1.5)
	if state_t >= LEAVE_S:
		a.done = true
