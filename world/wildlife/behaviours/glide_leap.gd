class_name GlideLeap
extends AnimalBehaviour
## Manta rays (ticket 29): glide in wide loops 0.5–1.5 m under the surface over the sand
## (feeding; the ticket's 1–3 m hid them from the chase camera), slow wing beats between glides,
## a 10% chance per minute of a leap (a ballistic arc and a splash), then after a few minutes
## they swim off along the bottom.

enum State { GLIDE, LEAVE }

const LOOP_M := Vector2(15.0, 30.0)
const HOME_JITTER_M: float = 12.0
const LOOK_AHEAD: float = 0.35  # rad along the loop the manta steers for
const DEPTH_M := Vector2(0.5, 1.5)
const LEAP_PER_MIN: float = 0.1
const LEAP_UP_MPS: float = 5.0
const LEAP_FORWARD_MPS: float = 3.0
const LEAP_ROLL: float = 0.35
const GLIDE_CYCLE_S := Vector2(6.0, 10.0)
const LIFE_S := Vector2(300.0, 480.0)
const LEAVE_S: float = 30.0
const SPLASH: int = 45

## Scenarios and debug: leap at the next step (in water over 2 m deep).
var leap_requested: bool = false

var _centre := Vector2.ZERO
var _radius: float = 20.0
var _dir: float = 1.0
var _ang: float = 0.0
var _depth: float = 2.0
var _life_end: float = 0.0
var _away := Vector2.ZERO
var _cycle: float = 8.0


func state_name() -> String:
	return State.keys()[state]


func start(a: Animal, ml: MarineLife) -> void:
	a.beat_hz = 0.3
	_centre = a.group.home + Vector2.from_angle(a.rng.randf() * TAU) * a.rng.randf() * HOME_JITTER_M
	_radius = a.rng.randf_range(LOOP_M.x, LOOP_M.y)
	_dir = 1.0 if a.rng.randf() < 0.5 else -1.0
	_depth = a.rng.randf_range(DEPTH_M.x, DEPTH_M.y)
	_life_end = ml.time + a.rng.randf_range(LIFE_S.x, LIFE_S.y)
	_cycle = a.rng.randf_range(GLIDE_CYCLE_S.x, GLIDE_CYCLE_S.y)
	var rel: Vector2 = a.xz() - _centre
	_ang = atan2(rel.y, rel.x)


func step(a: Animal, ml: MarineLife, dt: float) -> void:
	state_t += dt
	if a.airborne:
		a.roll = lerpf(a.roll, LEAP_ROLL * _dir, 1.0 - exp(-dt * 2.0))
		if a.fall(dt):
			ml.splash(a.pos, SPLASH)
		return
	a.roll = lerpf(a.roll, 0.0, 1.0 - exp(-dt * 1.5))
	var speed: float = a.species.swim_speed_mps
	# Slow beats, then a glide, in a cycle.
	var c: float = fmod(ml.time + float(a.index) * 2.3, _cycle) / _cycle
	a.amp = lerpf(a.amp, 1.0 if c < 0.55 else 0.15, 1.0 - exp(-dt * 1.5))
	if state == State.LEAVE:
		var want := Vector3(_away.x, 0.0, _away.y) * speed * 1.4
		want.y = (a.swim_y(10.0) - a.pos.y) * 0.4
		a.move(want, dt, 1.0)
		if state_t >= LEAVE_S:
			a.done = true
		return
	if ml.time >= _life_end:
		_go(State.LEAVE)
		_away = ml.away_from_boat(a.xz())
		return
	# Keep the loop clear of the boat.
	var clear: float = _radius + a.species.min_boat_distance_m + 5.0
	if ml.hull_distance(_centre) < clear:
		_centre += ml.away_from_boat(_centre) * speed * dt
	_ang += _dir * speed / _radius * dt
	var p: Vector2 = _centre + Vector2.from_angle(_ang + _dir * LOOK_AHEAD) * _radius
	var target := Vector3(p.x, 0.0, p.y)
	target.y = a.swim_y(_depth)
	a.move(a.toward(target, speed, 0.5), dt, 1.2)
	a.roll = lerpf(a.roll, -0.25 * _dir, 1.0 - exp(-dt))
	var p_leap: float = 1.0 - pow(1.0 - LEAP_PER_MIN, dt / 60.0)
	if (leap_requested or a.rng.randf() < p_leap) and a.water_depth() > 2.0:
		leap_requested = false
		var h: Vector2 = a.heading_dir() * LEAP_FORWARD_MPS
		a.pos.y = maxf(a.pos.y, a.surface() - 0.4)
		a.launch(LEAP_UP_MPS, Vector3(h.x, 0.0, h.y))
