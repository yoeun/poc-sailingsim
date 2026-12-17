class_name Wind
extends RefCounted
## The wind model. Every reader gets the wind through velocity_at(); later layers
## (squalls, island shadows) hook in through extra_fields. Stepped by its owner.

const CONFIG_PATH := "res://data/wind_config.tres"

static var main: Wind  # the wind of the running World; set by world.gd

var config: WindConfig
var t: float = 0.0  # model time, real seconds (advanced by step)
var base_from: float  # radians, compass, where the wind blows FROM
var base_speed: float  # m/s at 10 m
var gustiness: float = 0.6
## Speed (m/s) before any layer, from the velocity_at() call in progress: a layer may compare with it.
var main_speed: float = 0.0
## Later layers: func(p: Vector2, t: float, v: Vector2) -> Vector2, applied in order.
var extra_fields: Array[Callable] = []
## Wind varying across the map (#120), or null for today's wind. Attached by attach_pattern().
var pattern: WindPattern = null

var _noise: Array[FastNoiseLite] = []
var _start_from: float = 0.0
var _start_speed: float = 0.0
var _start_gust: float = 0.0
var _target_from: float = 0.0
var _target_speed: float = 0.0
var _target_gust: float = 0.0
var _ramp: float = 1.0  # 0..1 progress; 1 = not ramping


func _init(seed_value: int, from_rad: float, speed_mps: float, new_gustiness: float = 0.6) -> void:
	config = load(CONFIG_PATH) as WindConfig
	if config == null:
		config = WindConfig.new()
	for i in 4:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 1.0
		n.seed = seed_value + i
		_noise.append(n)
	set_now(from_rad, speed_mps, new_gustiness)


## Move the base wind to a new state linearly over config.ramp_time_s.
func set_target(from_rad: float, speed_mps: float, new_gustiness: float) -> void:
	_start_from = base_from
	_start_speed = base_speed
	_start_gust = gustiness
	_target_from = from_rad
	_target_speed = speed_mps
	_target_gust = new_gustiness
	_ramp = 0.0


## Set the base wind at once, no ramp.
func set_now(from_rad: float, speed_mps: float, new_gustiness: float) -> void:
	base_from = wrapf(from_rad, 0.0, TAU)
	base_speed = speed_mps
	gustiness = new_gustiness
	_start_from = base_from
	_start_speed = base_speed
	_start_gust = gustiness
	_target_from = base_from
	_target_speed = base_speed
	_target_gust = gustiness
	_ramp = 1.0
	_sync_pattern()


## Skip time (#46): the ramp in progress ends at its target at once, and so does a pattern fade.
func finish_ramp() -> void:
	set_now(_target_from, _target_speed, _target_gust)
	if pattern != null:
		pattern.finish_fade()


## Puts p first among the layers (#120): the main wind, the pattern, then the layers added later.
func attach_pattern(p: WindPattern) -> void:
	pattern = p
	extra_fields.insert(0, p.field)
	_sync_pattern()


func step(dt: float) -> void:
	t += dt
	if _ramp < 1.0:
		_ramp = minf(1.0, _ramp + dt / maxf(config.ramp_time_s, 0.001))
		_apply_ramp()
	if pattern != null:
		pattern.step(dt, base_from, base_speed)


## Air velocity at 10 m at point p (x, z), the direction the air GOES, m/s.
func velocity_at(p: Vector2) -> Vector2:
	var from: float = _wobbled_from()
	var tl: float = t - _travel_time(p)
	var s1: float = config.swell_amp * gustiness * _noise[2].get_noise_1d(tl * config.swell_freq_hz)
	var speed: float = base_speed * (1.0 + s1 + gust_at(p))
	main_speed = speed
	var a: float = from + PI
	var v: Vector2 = speed * Vector2(sin(a), -cos(a))
	for f in extra_fields:
		v = f.call(p, t, v)
	return v


## The direction the main wind blows from now, radians 0..TAU: base_from and the time wobble, no
## layer (#120).
func main_from() -> float:
	return wrapf(_wobbled_from(), 0.0, TAU)


## The seed this wind was made with.
func seed_value() -> int:
	return _noise[0].seed


## (speed m/s, from radians 0..TAU) at 10 m.
func speed_from_at(p: Vector2) -> Vector2:
	var v: Vector2 = velocity_at(p)
	return Vector2(v.length(), wrapf(atan2(-v.x, v.y), 0.0, TAU))


## The gust layer s2 (fraction of base speed) at p now.
func gust_at(p: Vector2) -> float:
	var tl: float = t - _travel_time(p)
	return config.gust_amp * gustiness * maxf(0.0, _noise[3].get_noise_1d(tl * config.gust_freq_hz))


## Wind at height h from the 10 m wind (1/7 power law).
static func at_height(v10: Vector2, h: float) -> Vector2:
	return v10 * pow(maxf(h, 0.0) / 10.0, 1.0 / 7.0)


func to_dict() -> Dictionary:
	var d := {
		"t": t,
		"base_from": base_from,
		"base_speed": base_speed,
		"gustiness": gustiness,
		"start_from": _start_from,
		"start_speed": _start_speed,
		"start_gust": _start_gust,
		"target_from": _target_from,
		"target_speed": _target_speed,
		"target_gust": _target_gust,
		"ramp": _ramp,
	}
	if pattern != null:
		d["pattern"] = pattern.to_dict()
	return d


func from_dict(d: Dictionary) -> void:
	t = float(d.get("t", 0.0))
	base_from = float(d.get("base_from", base_from))
	base_speed = float(d.get("base_speed", base_speed))
	gustiness = float(d.get("gustiness", gustiness))
	_start_from = float(d.get("start_from", base_from))
	_start_speed = float(d.get("start_speed", base_speed))
	_start_gust = float(d.get("start_gust", gustiness))
	_target_from = float(d.get("target_from", base_from))
	_target_speed = float(d.get("target_speed", base_speed))
	_target_gust = float(d.get("target_gust", gustiness))
	_ramp = float(d.get("ramp", 1.0))
	var pd: Variant = d.get("pattern")
	if pattern != null and pd is Dictionary:
		pattern.from_dict(pd)
	_sync_pattern()


func _apply_ramp() -> void:
	var diff: float = angle_difference(_start_from, _target_from)
	base_from = wrapf(_start_from + diff * _ramp, 0.0, TAU)
	base_speed = lerpf(_start_speed, _target_speed, _ramp)
	gustiness = lerpf(_start_gust, _target_gust, _ramp)


## Tells the pattern the wind's direction and speed now, without moving it, so that velocity_at is
## right before the next step.
func _sync_pattern() -> void:
	if pattern != null:
		pattern.step(0.0, base_from, base_speed)


func _wobbled_from() -> float:
	var g: float = gustiness
	return (
		base_from
		+ deg_to_rad(config.shift_amp_deg) * g * _noise[0].get_noise_1d(t * config.shift_freq_hz)
		+ deg_to_rad(config.osc_amp_deg) * g * _noise[1].get_noise_1d(t * config.osc_freq_hz)
	)


## Seconds the air takes to reach p from the origin along the wind.
func _travel_time(p: Vector2) -> float:
	var a: float = base_from + PI
	return p.dot(Vector2(sin(a), -cos(a))) / maxf(base_speed, 1.0)
