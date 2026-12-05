class_name Waves
extends RefCounted
## The one place the game asks about the water. Gerstner waves; the ocean shader
## (shaders/ocean.gdshader) uses the same formula, so what you see is what the hull floats on.

const G := 9.81
const CONFIG_PATH := "res://data/water_config.tres"
const NORMAL_EPS := 0.5
const HEIGHT_STEPS := 5

static var config: WaterConfig  # loaded lazily from res://data/water_config.tres
static var time: float = 0.0  # wave clock in seconds; Ocean sets it to Clock.sim_time each tick
static var sea_dir: Vector2 = Vector2(0, 1)  # unit vector, direction the waves TRAVEL (x, z)
static var sea_scale: float = 1.0
static var shelter_fn: Callable = Callable()  # func(p: Vector2) -> float in 0..1; empty = 1.0


static func cfg() -> WaterConfig:
	if config == null:
		config = load(CONFIG_PATH) as WaterConfig
		if config == null:
			config = WaterConfig.new()
	return config


## Per wave: dir.x, dir.y, amplitude (m), wavelength (m), after sea_scale and the knobs.
## Shelter and shallow-water factors are per point and not included.
static func components_now() -> Array[Vector4]:
	var c: WaterConfig = cfg()
	var out: Array[Vector4] = []
	var len_mul: float = sqrt(sea_scale) * c.wavelength_scale
	var amp_mul: float = sea_scale * c.amp_scale
	for comp: Vector3 in c.components:
		var d: Vector2 = sea_dir.rotated(comp.x).normalized()
		out.append(Vector4(d.x, d.y, comp.y * amp_mul, comp.z * len_mul))
	return out


## Amplitude factor at p from the lagoon shelter mask and the water depth.
static func _local_amp(p: Vector2, wavelength: float) -> float:
	var shelter: float = 1.0
	if shelter_fn.is_valid():
		shelter = clampf(float(shelter_fn.call(p)), 0.0, 1.0)
	return shelter * shallow_factor(Seabed.depth(p), wavelength)


## Gerstner displacement of the rest point p.
static func displacement(p: Vector2) -> Vector3:
	var steep: float = cfg().steepness
	var out := Vector3.ZERO
	for w: Vector4 in components_now():
		var a: float = w.z * _local_amp(p, w.w)
		if a <= 0.0:
			continue
		var d := Vector2(w.x, w.y)
		var k: float = TAU / w.w
		var omega: float = sqrt(G * k)
		var f: float = k * d.dot(p) - omega * time
		var h: float = minf(steep / (4.0 * k), a)
		out += Vector3(d.x * h * cos(f), a * sin(f), d.y * h * cos(f))
	return out


## The rest point whose displaced position lies above p (fixed-point steps).
static func rest_point(p: Vector2) -> Vector2:
	var q: Vector2 = p
	for i in HEIGHT_STEPS:
		var dsp: Vector3 = displacement(q)
		q = p - Vector2(dsp.x, dsp.z)
	return q


## Water surface height (m) above world point p = (x, z).
static func height(p: Vector2) -> float:
	return displacement(rest_point(p)).y


## Orbital velocity of the surface particle with rest point p, m/s.
static func velocity(p: Vector2) -> Vector3:
	var steep: float = cfg().steepness
	var out := Vector3.ZERO
	for w: Vector4 in components_now():
		var a: float = w.z * _local_amp(p, w.w)
		if a <= 0.0:
			continue
		var d := Vector2(w.x, w.y)
		var k: float = TAU / w.w
		var omega: float = sqrt(G * k)
		var f: float = k * d.dot(p) - omega * time
		var h: float = minf(steep / (4.0 * k), a)
		out += Vector3(d.x * h * omega * sin(f), -a * omega * cos(f), d.y * h * omega * sin(f))
	return out


## Surface normal at p from central differences of height().
static func normal(p: Vector2) -> Vector3:
	var e: float = NORMAL_EPS
	var hx: float = height(p + Vector2(e, 0.0)) - height(p - Vector2(e, 0.0))
	var hz: float = height(p + Vector2(0.0, e)) - height(p - Vector2(0.0, e))
	return Vector3(-hx, 2.0 * e, -hz).normalized()


## Tidal current, m/s (x, z). Zero until ticket 39.
static func current(_p: Vector2) -> Vector2:
	return Vector2.ZERO


## Move sea_scale and sea_dir toward the state the wind asks for.
static func update_sea_state(dt: float, tws_mps: float, wind_from: float) -> void:
	var c: WaterConfig = cfg()
	var target: float = clampf(
		pow(maxf(tws_mps, 0.0) / c.ref_wind_mps, c.wind_exponent), c.sea_scale_min, c.sea_scale_max
	)
	sea_scale += (target - sea_scale) * (1.0 - exp(-dt / c.sea_scale_tau_s))
	var a: float = wind_from + PI
	var want := Vector2(sin(a), -cos(a))
	var diff: float = sea_dir.angle_to(want)
	var max_turn: float = c.sea_dir_turn_rate * dt
	sea_dir = sea_dir.rotated(clampf(diff, -max_turn, max_turn)).normalized()


## Amplitude factor for a wave of the given length in water of the given depth.
static func shallow_factor(depth_m: float, wavelength_m: float) -> float:
	if depth_m >= wavelength_m * 0.5:
		return 1.0
	return tanh(TAU / wavelength_m * maxf(depth_m, 0.0))


## Significant wave height, 4 * sqrt(sum(A^2 / 2)), of components_now().
static func significant_height() -> float:
	var s: float = 0.0
	for w: Vector4 in components_now():
		s += w.z * w.z * 0.5
	return 4.0 * sqrt(s)
