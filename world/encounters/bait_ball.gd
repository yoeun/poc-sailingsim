class_name BaitBall
extends Node3D
## Issue #17, the highlight of a leg: a "bait ball". A ball of small fish (FishSchools.add_ball,
## 6 m across, just under the surface) drifts slowly away from the boat; the surface over it
## boils (MarineFx splashes every 0.3-1.0 s within its radius); a feeding flock circles over it
## and plunges often (Birds.add_flock, mode feed); hunters (dolphins, in the north harbour seals)
## circle it 10-20 m out and break the surface (MarineLife.spawn_planned with circle_patrol
## round centre()). After its life the fish sink away, the birds leave and the hunters swim off;
## everything is gone within EncounterConfig.bait_end_s. Stepped by the LegPlanner (real
## seconds). Visual only.

const SINK_MPS: float = 0.5
const FISH_GONE_S: float = 6.0
const HUNTER_OFF_M: float = 15.0
const FLOCK_ALT_M := Vector2(7.0, 15.0)
const FLOCK_CIRCLE_M := Vector2(6.0, 15.0)
const DRIFT_TURN: float = 1.0  # rad either side of straight away from the boat

var cfg: EncounterConfig
var marine: MarineLife
var birds: Birds
var centre := Vector2.ZERO
var life_s: float = 120.0
var t: float = 0.0
var ended: bool = false
var done: bool = false
var hunter: StringName = &""
var hunters: Array[Animal] = []
var flock: int = -1
var splashes: int = 0

var _rng := RandomNumberGenerator.new()
var _drift := Vector2.ZERO
var _school: FishSchools.School
var _fish_y: float = -1.0
var _splash_at: float = 0.0


## Starts the ball at `at` (x, z). bird_kind: BirdMesh.Kind; hunter: a species id or &"".
func start(at: Vector2, hunter_id: StringName, bird_kind: int, seed_value: int) -> void:
	name = "BaitBall"
	_rng.seed = seed_value
	centre = at
	hunter = hunter_id
	life_s = _rng.randf_range(cfg.bait_ball_life_s.x, cfg.bait_ball_life_s.y)
	var away: Vector2 = Vector2.RIGHT
	if marine != null and marine.boat != null:
		away = (at - marine.boat_pos()).normalized()
	_drift = away.rotated(_rng.randf_range(-DRIFT_TURN, DRIFT_TURN)) * cfg.bait_drift_mps
	_fish_y = -_rng.randf_range(cfg.bait_fish_depth_m.x, cfg.bait_fish_depth_m.y)
	if marine != null:
		var n: int = _rng.randi_range(cfg.bait_fish.x, cfg.bait_fish.y)
		_school = marine.fish.add_ball(
			Vector3(at.x, _fish_y, at.y), n, cfg.bait_ball_radius_m, seed_value
		)
	if birds != null:
		var count: int = _rng.randi_range(cfg.bait_ball_birds.x, cfg.bait_ball_birds.y)
		var flock_cfg: Dictionary = {
			"plunge_every_s": cfg.bait_plunge_every_s,
			"alt_m": FLOCK_ALT_M,
			"circle_m": FLOCK_CIRCLE_M,
		}
		flock = birds.add_flock(at, bird_kind, count, &"feed", life_s + 5.0, flock_cfg)
	if marine != null and hunter != &"":
		var near: Vector2 = at + Vector2.from_angle(_rng.randf() * TAU) * HUNTER_OFF_M
		hunters = marine.spawn_planned(hunter, near, &"leg", -1, &"circle_patrol", centre_now)
	_splash_at = _rng.randf_range(cfg.bait_splash_every_s.x, cfg.bait_splash_every_s.y)


## The ball's centre now (the hunters circle it).
func centre_now() -> Vector2:
	return centre


func step(dt: float) -> void:
	if done:
		return
	t += dt
	if not ended:
		_drift_on(dt)
		_boil(dt)
		if t >= life_s:
			_end()
	else:
		_fish_y -= SINK_MPS * dt
		if _school != null:
			marine.fish.move_ball(_school, Vector3(centre.x, _fish_y, centre.y))
			if t >= life_s + FISH_GONE_S:
				marine.fish.remove_ball(_school)
				_school = null
		if t >= life_s + cfg.bait_end_s or _all_gone():
			_finish()


## Everything is gone (fish, birds, hunters).
func all_gone() -> bool:
	return _school == null and _all_gone()


func fish_count() -> int:
	return _school.count if _school != null else 0


func _drift_on(dt: float) -> void:
	var v: Vector2 = _drift
	if marine != null and marine.boat != null:
		var to_boat: Vector2 = (marine.boat_pos() - centre).normalized()
		var toward: float = v.dot(to_boat)
		if toward > 0.0:
			v -= to_boat * toward  # never toward the boat
	centre += v * dt
	if _school != null:
		marine.fish.move_ball(_school, Vector3(centre.x, _fish_y, centre.y))
	if birds != null and flock >= 0:
		birds.move_flock(flock, centre)


func _boil(dt: float) -> void:
	_splash_at -= dt
	if _splash_at > 0.0 or marine == null:
		return
	_splash_at = _rng.randf_range(cfg.bait_splash_every_s.x, cfg.bait_splash_every_s.y)
	var p: Vector2 = (
		centre
		+ Vector2.from_angle(_rng.randf() * TAU) * (_rng.randf() * cfg.bait_ball_radius_m * 1.3)
	)
	var n: int = _rng.randi_range(cfg.bait_splash_count.x, cfg.bait_splash_count.y)
	marine.splash(Vector3(p.x, 0.0, p.y), n)
	splashes += 1


func _end() -> void:
	ended = true
	if birds != null and flock >= 0:
		birds.end_flock(flock)
	for a: Animal in hunters:
		if is_instance_valid(a) and not a.done and a.behaviour is CirclePatrol:
			(a.behaviour as CirclePatrol).finish(a, marine)


func _all_gone() -> bool:
	if birds != null and flock >= 0 and birds.flock_alive(flock):
		return false
	for a: Animal in hunters:
		if is_instance_valid(a) and not a.done:
			return false
	return true


func _finish() -> void:
	if _school != null:
		marine.fish.remove_ball(_school)
		_school = null
	if birds != null and flock >= 0:
		birds.end_flock(flock)
	for a: Animal in hunters:
		if is_instance_valid(a) and not a.done:
			a.done = true
			a.visible = false
	done = true
