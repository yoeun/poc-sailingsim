## True wind: a base direction and speed with slow shifts, small oscillations
## and gusts layered on top. Direction is where the wind blows FROM, as a
## compass bearing in degrees (0 = north = -Z, 90 = east = +X).
extends Node

var base_from_deg := 60.0
var base_speed := 6.5  # m/s, about 12.6 kn

var from_deg := 60.0
var speed := 6.5
var gust := 0.0

var _t := 0.0
var _n_shift := FastNoiseLite.new()
var _n_osc := FastNoiseLite.new()
var _n_speed := FastNoiseLite.new()
var _n_gust := FastNoiseLite.new()


func _ready() -> void:
	var s := randi()
	var noises: Array[FastNoiseLite] = [_n_shift, _n_osc, _n_speed, _n_gust]
	var freqs: Array[float] = [0.004, 0.05, 0.006, 0.07]
	for i in noises.size():
		noises[i].noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noises[i].seed = s + i * 101
		noises[i].frequency = freqs[i]
	_update()


func _physics_process(delta: float) -> void:
	_t += delta
	_update()


func _update() -> void:
	var shift := _n_shift.get_noise_1d(_t) * 40.0  # slow shifts, about +-20 deg
	var osc := _n_osc.get_noise_1d(_t) * 8.0  # quick oscillation, about +-4 deg
	from_deg = wrapf(base_from_deg + shift + osc, 0.0, 360.0)
	var slow := _n_speed.get_noise_1d(_t) * 0.35
	gust = maxf(0.0, _n_gust.get_noise_1d(_t) * 2.0 - 0.2) * 0.35 * base_speed
	speed = maxf(0.3, base_speed * (1.0 + slow) + gust)


## Air velocity in world space (the direction the air moves), m/s.
func velocity() -> Vector3:
	var r := deg_to_rad(from_deg)
	return -Vector3(sin(r), 0.0, -cos(r)) * speed


func velocity_2d() -> Vector2:
	var v := velocity()
	return Vector2(v.x, v.z)
