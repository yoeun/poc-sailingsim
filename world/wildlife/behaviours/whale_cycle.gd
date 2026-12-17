class_name WhaleCycle
extends AnimalBehaviour
## Humpback whales (#61), in open water at a respectful distance: a surfacing (3–5 blows
## 20 s apart, the back rolling at the surface), a shallow swim, then a fluke-dive (the tail
## lifts clear) and 3–6 minutes gone deep; 20% of surfacings end in a breach instead. Two cycles,
## then the whale stays down and is gone. Swims away from a boat closing in within 250 m, or
## any boat within 150 m;
## MarineLife keeps it 100 m off whatever the boat does, and shows "Whale ahead: keep clear" once
## when the boat is within 300 m.
## Issue #74: orcas use it too. #27 (visual only, Animal.pitch_bias and Animal.bob; the
## positions, states and blows are unchanged): at the surface a whale rolls through an arc for
## each blow, the head rising to blow, the back and fin following over the top nose-down, then
## the tail stock arching under. A humpback's fluke-dive lifts the flukes; an orca's arches the
## tail stock. Orcas keep the breach (skipping it would change the behaviour).

enum State { SURFACE, SHALLOW, FLUKE, DEEP, BREACH_RISE, BREACH }

const BLOWS := Vector2i(3, 5)
const BLOW_EVERY_S: float = 20.0
const FIRST_BLOW_S := Vector2(2.0, 4.0)
const AFTER_BLOWS_S: float = 8.0
const SURFACE_Y_M: float = -0.3  # body centre: the back about 1 m out
const SHALLOW_S: float = 25.0
const SHALLOW_DEPTH_M: float = 4.0
const FLUKE_S: float = 8.0
const FLUKE_PITCH: float = -0.95  # rad: nose down, the flukes up
const FLUKE_SINK_MPS: float = 1.0
const DEEP_S := Vector2(180.0, 360.0)
const DEEP_DEPTH_M: float = 30.0
const BREACH_CHANCE: float = 0.2
const BREACH_DEPTH_M: float = 8.0
const BREACH_UP_MPS: float = 9.0
const BREACH_START_M: float = 2.0  # body centre below the surface at take-off
const MAX_VZ_MPS: float = 1.5
const BREACH_ROLL: float = 1.4
const CYCLES: int = 2
const AVOID_M: float = 250.0
const AVOID_NEAR_M: float = 150.0
const CLOSING_MPS: float = 0.3  # the boat's speed toward the whale that counts as closing in
const FLEE_EXTRA_MPS: float = 1.0
const TURN: float = 0.25  # agility while swimming
const SPLASH: int = 60
## The surfacing arc per species (#27): rise_s before a blow, roll_s and under_s after it,
## the head-up and nose-down pitch (rad), the head-up and under bob (m).
const ARC: Dictionary = {
	&"humpback":
	{
		"rise_s": 2.0,
		"roll_s": 2.5,
		"under_s": 5.5,
		"up": 0.15,
		"down": -0.3,
		"lift": -0.05,
		"under": -2.2
	},
	&"orca":
	{
		"rise_s": 1.2,
		"roll_s": 1.6,
		"under_s": 3.4,
		"up": 0.18,
		"down": -0.35,
		"lift": 0.2,
		"under": -0.15
	},
}
const ARC_RATE: float = 4.0  # 1/s: the pose eases toward the arc's
## The fluke-dive per species: the pitch (rad) and the peak bob (m) lifting the tail.
const FLUKE_POSE: Dictionary = {
	&"humpback": {"pitch": FLUKE_PITCH, "lift": 3.2},
	&"orca": {"pitch": -0.5, "lift": 3.2},
}

var _blows_left: int = 0
var _next_blow: float = 0.0
var _deep_s: float = 240.0
var _cycles: int = 0
var _course := Vector2.ZERO
var _last_blow: float = -INF  # visual only: the surfacing arc


func state_name() -> String:
	return State.keys()[state]


func start(a: Animal, ml: MarineLife) -> void:
	a.beat_hz = 0.22
	_course = a.heading_dir()
	a.pos.y = a.surface() + SURFACE_Y_M  # found at the surface
	_surface(a, ml)


func step(a: Animal, ml: MarineLife, dt: float) -> void:
	state_t += dt
	if ml.hull_distance(a.xz()) < MarineLife.WHALE_WARN_M:
		ml.warn_whale(a)
	if a.airborne:
		a.roll = lerpf(a.roll, BREACH_ROLL, 1.0 - exp(-dt * 1.5))
		if a.fall(dt):
			ml.splash(a.pos, SPLASH)
			a.roll = 0.0
			_go(State.SHALLOW)
		return
	var speed: float = a.species.swim_speed_mps
	# Course: keep heading on, turn away from a boat inside AVOID_M (faster than the boat).
	var bd: float = ml.hull_distance(a.xz())
	var away: Vector2 = ml.away_from_boat(a.xz())
	var closing: bool = ml.boat_vel().dot(away) > CLOSING_MPS
	if bd < AVOID_NEAR_M or (bd < AVOID_M and closing):
		_course = _course.lerp(away, 1.0 - exp(-dt * 0.5)).normalized()
		speed = maxf(speed, ml.boat_vel().length() + FLEE_EXTRA_MPS)
	var h: Vector2 = _course * speed
	match state:
		State.SURFACE:
			var y: float = a.surface() + SURFACE_Y_M
			a.move(Vector3(h.x, _vz(y - a.pos.y, 0.8), h.y), dt, TURN)
			var up: bool = a.pos.y > a.surface() + SURFACE_Y_M - 0.5
			if _blows_left > 0 and ml.time >= _next_blow and up:
				_blows_left -= 1
				_next_blow = ml.time + BLOW_EVERY_S
				var drawn: float = a.species.length_m * a.species.display_scale * a.size
				var head: Vector3 = a.pos + Vector3(_course.x, 0.0, _course.y) * drawn * 0.3
				ml.blow(Vector3(head.x, a.surface() + 0.8, head.z), a.species.id)
				_last_blow = ml.time
			elif _blows_left == 0 and ml.time >= _next_blow - BLOW_EVERY_S + AFTER_BLOWS_S:
				_go(State.SHALLOW)
		State.SHALLOW:
			a.move(Vector3(h.x, _vz(a.swim_y(SHALLOW_DEPTH_M) - a.pos.y, 0.5), h.y), dt, TURN)
			if state_t >= SHALLOW_S:
				if a.rng.randf() < BREACH_CHANCE and a.leaps == 0:
					_go(State.BREACH_RISE)
				else:
					_go(State.FLUKE)
		State.FLUKE:
			a.pitch_bias = lerpf(a.pitch_bias, _fluke(a)["pitch"], 1.0 - exp(-dt * 0.8))
			a.move(Vector3(h.x, -FLUKE_SINK_MPS, h.y), dt, TURN)
			if state_t >= FLUKE_S:
				_deep_s = a.rng.randf_range(DEEP_S.x, DEEP_S.y)
				_go(State.DEEP)
		State.DEEP:
			a.pitch_bias = lerpf(a.pitch_bias, 0.0, 1.0 - exp(-dt * 0.5))
			a.move(Vector3(h.x, _vz(a.swim_y(DEEP_DEPTH_M) - a.pos.y, 0.3), h.y), dt, TURN)
			if state_t >= _deep_s:
				_cycles += 1
				if _cycles >= CYCLES:
					a.done = true
				else:
					_surface(a, ml)
		State.BREACH_RISE:
			a.move(Vector3(h.x, _vz(a.swim_y(BREACH_DEPTH_M) - a.pos.y, 0.8), h.y), dt, TURN)
			if state_t >= 6.0:
				a.pos.y = maxf(a.pos.y, a.surface() - BREACH_START_M)
				a.launch(BREACH_UP_MPS, Vector3(h.x, 0.0, h.y))
				_go(State.BREACH)
		_:
			_go(State.SHALLOW)
	_pose(a, ml, dt)


func _surface(a: Animal, ml: MarineLife) -> void:
	_go(State.SURFACE)
	a.pitch_bias = 0.0
	_blows_left = a.rng.randi_range(BLOWS.x, BLOWS.y)
	_next_blow = ml.time + a.rng.randf_range(FIRST_BLOW_S.x, FIRST_BLOW_S.y)


## Vertical speed toward a height error, limited to MAX_VZ_MPS.
static func _vz(err: float, gain: float) -> float:
	return clampf(err * gain, -MAX_VZ_MPS, MAX_VZ_MPS)


static func _fluke(a: Animal) -> Dictionary:
	return FLUKE_POSE.get(a.species.id, FLUKE_POSE[&"humpback"])


## The visual pose (#27): the surfacing arc at the surface, the tail lifted in the
## fluke-dive, and otherwise the drawn body easing back onto pos no faster than the body sinks.
func _pose(a: Animal, ml: MarineLife, dt: float) -> void:
	if a.airborne:
		a.bob = 0.0
		return
	var k: float = 1.0 - exp(-dt * ARC_RATE)
	match state:
		State.SURFACE:
			var arc: Dictionary = ARC.get(a.species.id, ARC[&"humpback"])
			var since: float = ml.time - _last_blow
			var to_next: float = _next_blow - ml.time if _blows_left > 0 else INF
			var pitch: float = 0.0
			var bob: float = arc["under"]
			if to_next <= arc["rise_s"]:
				var f: float = smoothstep(arc["rise_s"], 0.0, to_next)
				pitch = arc["up"] * f
				bob = lerpf(arc["under"], arc["lift"], f)
			elif since < arc["roll_s"]:
				var g: float = since / arc["roll_s"]
				pitch = lerpf(arc["up"], arc["down"], g)
				bob = lerpf(arc["lift"], 0.0, g)
			elif since < arc["under_s"]:
				var h: float = smoothstep(arc["roll_s"], arc["under_s"], since)
				pitch = lerpf(arc["down"], 0.0, h)
				bob = lerpf(0.0, arc["under"], h)
			a.pitch_bias = lerpf(a.pitch_bias, pitch, k)
			a.bob = lerpf(a.bob, bob, k)
		State.FLUKE:
			var lift: float = _fluke(a)["lift"]
			var env: float = (
				smoothstep(0.0, 1.5, state_t) * (1.0 - smoothstep(2.5, FLUKE_S, state_t))
			)
			a.bob = lerpf(a.bob, lift * env, k)
		_:
			a.bob = minf(0.0, a.bob + maxf(0.3, -a.vel.y) * dt) if a.bob < 0.0 else a.bob
			if a.bob > 0.0:
				a.bob = maxf(0.0, a.bob - dt)
