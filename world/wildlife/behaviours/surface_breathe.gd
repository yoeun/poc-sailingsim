class_name SurfaceBreathe
extends AnimalBehaviour
## Sea turtles (#61): swim slowly around where they were found, surface to breathe every
## 40–90 s (head out for 4 s), dive when the boat comes within 15 m, and after a few minutes swim
## off along the bottom and are gone. #74 gives the harbour seals this behaviour; #27
## gives them their own breathing pose (visual only): the head and neck held up out of the water,
## "bottling" (pitch nose-up and the body drawn lower, Animal.bob). Turtles keep theirs.

enum State { CRUISE, ASCEND, BREATHE, DIVE, LEAVE }

const WANDER_M: float = 40.0
const WANDER_EVERY_S := Vector2(12.0, 25.0)
const CRUISE_DEPTH_M := Vector2(1.5, 3.0)
const BREATHE_EVERY_S := Vector2(40.0, 90.0)
const FIRST_BREATH_S := Vector2(5.0, 25.0)
const BREATHE_S: float = 4.0
const BREATHE_Y_M: float = -0.1  # shell just awash, the head out (nose-up pitch)
const BREATHE_PITCH: float = 0.3
const SEAL: StringName = &"harbor_seal"
const SEAL_PITCH: float = 0.55  # rad: the body slanting up, head and neck out
const SEAL_BOB_M: float = -0.2  # the body drawn lower: the head about 30 cm out
const SEAL_POSE_RATE: float = 2.0  # 1/s
const ASCEND_MPS: float = 0.5
const BOAT_DIVE_M: float = 15.0
const DIVE_S: float = 10.0
const DIVE_SPEED: float = 2.0  # x swim speed while fleeing
const LIFE_S := Vector2(300.0, 480.0)
const LEAVE_S: float = 25.0

var _target := Vector3.ZERO
var _next_wander: float = 0.0
var _breathe_at: float = 0.0
var _depth: float = 2.0
var _life_end: float = 0.0
var _away := Vector2.ZERO


func state_name() -> String:
	return State.keys()[state]


func start(a: Animal, ml: MarineLife) -> void:
	a.beat_hz = 0.35
	_depth = a.rng.randf_range(CRUISE_DEPTH_M.x, CRUISE_DEPTH_M.y)
	_breathe_at = ml.time + a.rng.randf_range(FIRST_BREATH_S.x, FIRST_BREATH_S.y)
	_life_end = ml.time + a.rng.randf_range(LIFE_S.x, LIFE_S.y)
	_new_target(a, ml)


func step(a: Animal, ml: MarineLife, dt: float) -> void:
	state_t += dt
	var speed: float = a.species.swim_speed_mps
	if state != State.LEAVE and state != State.DIVE:
		if ml.hull_distance(a.xz()) < BOAT_DIVE_M:
			_go(State.DIVE)
			_away = ml.away_from_boat(a.xz())
			if a.species.id != SEAL:
				a.pitch_bias = 0.0
		elif ml.time >= _life_end and state == State.CRUISE:
			_go(State.LEAVE)
			_away = ml.away_from_boat(a.xz())
	match state:
		State.CRUISE:
			if ml.time >= _next_wander or a.xz().distance_to(Vector2(_target.x, _target.z)) < 2.0:
				_new_target(a, ml)
			_target.y = a.swim_y(_depth)
			a.move(a.toward(_target, speed), dt, 0.8)
			if ml.time >= _breathe_at:
				_go(State.ASCEND)
		State.ASCEND:
			var up := Vector3(0.0, a.surface() + BREATHE_Y_M - a.pos.y, 0.0)
			var fwd: Vector2 = a.heading_dir() * speed * 0.5
			a.move(Vector3(fwd.x, clampf(up.y, -ASCEND_MPS, ASCEND_MPS), fwd.y), dt, 1.5)
			a.pitch_bias = lerpf(a.pitch_bias, _breathe_pitch(a), 1.0 - exp(-dt))
			if absf(up.y) < 0.08 or state_t > 12.0:
				_go(State.BREATHE)
		State.BREATHE:
			var hold := Vector3(0.0, (a.surface() + BREATHE_Y_M - a.pos.y) * 2.0, 0.0)
			a.move(hold, dt, 3.0)
			a.amp = 0.3
			if state_t >= BREATHE_S:
				_breathe_at = ml.time + a.rng.randf_range(BREATHE_EVERY_S.x, BREATHE_EVERY_S.y)
				if a.species.id != SEAL:
					a.pitch_bias = 0.0
				a.amp = 1.0
				_go(State.CRUISE)
		State.DIVE:
			var want := Vector3(_away.x, 0.0, _away.y) * speed * DIVE_SPEED
			want.y = (a.swim_y(8.0) - a.pos.y) * 0.8
			a.move(want, dt, 2.0)
			if state_t >= DIVE_S:
				_breathe_at = maxf(_breathe_at, ml.time + FIRST_BREATH_S.y)
				_go(State.CRUISE)
		_:
			var want := Vector3(_away.x, 0.0, _away.y) * speed * 1.5
			want.y = (a.swim_y(8.0) - a.pos.y) * 0.5
			a.move(want, dt, 1.0)
			if state_t >= LEAVE_S:
				a.done = true
	_seal_pose(a, dt)


func _new_target(a: Animal, ml: MarineLife) -> void:
	var home: Vector2 = a.group.home
	for k: int in 6:
		var p: Vector2 = home + Vector2.from_angle(a.rng.randf() * TAU) * a.rng.randf() * WANDER_M
		if Seabed.depth(p) >= a.species.depth_range_m.x:
			_target = Vector3(p.x, -_depth, p.y)
			break
	_next_wander = ml.time + a.rng.randf_range(WANDER_EVERY_S.x, WANDER_EVERY_S.y)


static func _breathe_pitch(a: Animal) -> float:
	return SEAL_PITCH if a.species.id == SEAL else BREATHE_PITCH


## A seal's pose (visual only): bottling while it comes up and breathes, eased back after.
func _seal_pose(a: Animal, dt: float) -> void:
	if a.species.id != SEAL:
		return
	var up: bool = state == State.ASCEND or state == State.BREATHE
	var k: float = 1.0 - exp(-dt * SEAL_POSE_RATE)
	a.bob = lerpf(a.bob, SEAL_BOB_M if up else 0.0, k)
	if not up:
		a.pitch_bias = lerpf(a.pitch_bias, 0.0, k)
