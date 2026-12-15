class_name CirclePatrol
extends AnimalBehaviour
## Blacktip reef sharks (#61): circle over the reef (radius 15–30 m) just under the
## surface, the dorsal fin cutting the surface now and then. Harmless: the circle moves away when
## the boat comes near so they never come within 10 m of it. After a few minutes they swim off.

enum State { PATROL, LEAVE }

const RADIUS_M := Vector2(15.0, 30.0)
const HOME_JITTER_M: float = 10.0
const LOOK_AHEAD: float = 0.3
const DEPTH_M: float = 0.9
const FIN_EVERY_S := Vector2(12.0, 25.0)
const FIN_S: float = 6.0
const FIN_Y_M: float = -0.12  # body centre: the dorsal fin tip about 0.2 m out
const CLEAR_EXTRA_M: float = 6.0
const LIFE_S := Vector2(240.0, 420.0)
const LEAVE_S: float = 30.0
## Issue #17: hunters round a bait ball (centre_fn): a tighter circle, breaking the surface often.
const HUNT_RADIUS_M := Vector2(10.0, 20.0)
const HUNT_SURFACE_EVERY_S := Vector2(2.5, 5.0)
const HUNT_SURFACE_S: float = 2.0
const HUNT_FIN_Y_M: float = 0.15  # body centre: the back and fin well out
const HUNT_SPEED_F: float = 0.6  # of the species' cruising speed
const HUNT_SPLASH: int = 30

## Issue #17: () -> Vector2, a moving centre to circle (the bait ball); invalid = the reef.
var centre_fn: Callable = Callable()

var _centre := Vector2.ZERO
var _radius: float = 20.0
var _dir: float = 1.0
var _ang: float = 0.0
var _fin_at: float = 0.0
var _fin_until: float = 0.0
var _life_end: float = 0.0
var _away := Vector2.ZERO


func state_name() -> String:
	return State.keys()[state]


func start(a: Animal, ml: MarineLife) -> void:
	a.beat_hz = 1.0
	_centre = a.group.home + Vector2.from_angle(a.rng.randf() * TAU) * a.rng.randf() * HOME_JITTER_M
	_radius = a.rng.randf_range(RADIUS_M.x, RADIUS_M.y)
	if centre_fn.is_valid():
		_centre = centre_fn.call()
		_radius = a.rng.randf_range(HUNT_RADIUS_M.x, HUNT_RADIUS_M.y)
	_dir = 1.0 if a.rng.randf() < 0.5 else -1.0
	_fin_at = ml.time + a.rng.randf_range(2.0, FIN_EVERY_S.x)
	_life_end = ml.time + a.rng.randf_range(LIFE_S.x, LIFE_S.y)
	var rel: Vector2 = a.xz() - _centre
	_ang = atan2(rel.y, rel.x)


## Issue #17: the bait ball ended: swim off now (dolphins leave and fade, seals dive).
func finish(a: Animal, ml: MarineLife) -> void:
	if state == State.LEAVE:
		return
	_go(State.LEAVE)
	_away = ml.away_from_boat(a.xz())


func step(a: Animal, ml: MarineLife, dt: float) -> void:
	state_t += dt
	var speed: float = a.species.swim_speed_mps
	if centre_fn.is_valid():
		speed *= HUNT_SPEED_F
	if state == State.LEAVE:
		var want := Vector3(_away.x, 0.0, _away.y) * speed * 1.6
		want.y = (a.swim_y(4.0) - a.pos.y) * 0.5
		a.move(want, dt, 1.0)
		if state_t >= LEAVE_S:
			a.done = true
		return
	if ml.time >= _life_end:
		_go(State.LEAVE)
		_away = ml.away_from_boat(a.xz())
		return
	var hunting: bool = centre_fn.is_valid()
	if hunting:
		_centre = centre_fn.call()
	var clear: float = _radius + a.species.min_boat_distance_m + CLEAR_EXTRA_M
	if not hunting and ml.hull_distance(_centre) < clear:
		_centre += ml.away_from_boat(_centre) * speed * 1.5 * dt
	if ml.time >= _fin_at:
		var every: Vector2 = HUNT_SURFACE_EVERY_S if hunting else FIN_EVERY_S
		_fin_until = ml.time + (HUNT_SURFACE_S if hunting else FIN_S)
		_fin_at = ml.time + a.rng.randf_range(every.x, every.y)
		if hunting:
			ml.splash(a.pos, HUNT_SPLASH)
	_ang += _dir * speed / _radius * dt
	var p: Vector2 = _centre + Vector2.from_angle(_ang + _dir * LOOK_AHEAD) * _radius
	var target := Vector3(p.x, a.swim_y(DEPTH_M), p.y)
	if ml.time < _fin_until:
		target.y = maxf(target.y, a.surface() + (HUNT_FIN_Y_M if hunting else FIN_Y_M))
	a.move(a.toward(target, speed, 0.5), dt, 1.5)
