class_name Waves
extends RefCounted
## The one place the game asks about the water. Gerstner waves; the ocean shader
## (shaders/ocean.gdshader) uses the same formula, so what you see is what the hull floats on.

const G := 9.81
const CONFIG_PATH := "res://data/water_config.tres"
const NORMAL_EPS := 0.5
const HEIGHT_STEPS := 5

static var config: WaterConfig  # loaded lazily from res://data/water_config.tres
static var time: float = 0.0  # wave clock in seconds; World.sim_step sets it to Clock.sim_time
static var sea_dir: Vector2 = Vector2(0, 1)  # unit vector, direction the waves TRAVEL (x, z)
static var sea_scale: float = 1.0
static var shelter_fn: Callable = Callable()  # func(p: Vector2) -> float in 0..1; empty = 1.0
# per-component cache (_ensure_cache)
static var _ck_cfg: WaterConfig
static var _ck_scale: float = NAN
static var _ck_dir: Vector2 = Vector2.ZERO
static var _ck_amp: float = NAN
static var _ck_len: float = NAN
static var _ck_steep: float = NAN
static var _ck_comps: Array[Vector3] = []
static var _comps: Array[Vector4] = []
static var _dx: PackedFloat64Array = PackedFloat64Array()
static var _dy: PackedFloat64Array = PackedFloat64Array()
static var _amp: PackedFloat64Array = PackedFloat64Array()
static var _wl: PackedFloat64Array = PackedFloat64Array()
static var _k: PackedFloat64Array = PackedFloat64Array()
static var _omega: PackedFloat64Array = PackedFloat64Array()
static var _hcap: PackedFloat64Array = PackedFloat64Array()


static func cfg() -> WaterConfig:
	if config == null:
		config = load(CONFIG_PATH) as WaterConfig
		if config == null:
			config = WaterConfig.new()
	return config


## Per wave: dir.x, dir.y, amplitude (m), wavelength (m), after sea_scale and the knobs.
## Shelter and shallow-water factors are per point and not included. Read only (cached).
static func components_now() -> Array[Vector4]:
	_ensure_cache()
	return _comps


## Rebuilds the per-component cache when the sea state or the config changed (once a tick at
## most in play, instead of on every height or velocity query).
static func _ensure_cache() -> void:
	var c: WaterConfig = cfg()
	if (
		c == _ck_cfg
		and sea_scale == _ck_scale
		and sea_dir == _ck_dir
		and c.amp_scale == _ck_amp
		and c.wavelength_scale == _ck_len
		and c.steepness == _ck_steep
		and c.components == _ck_comps
	):
		return
	_ck_cfg = c
	_ck_scale = sea_scale
	_ck_dir = sea_dir
	_ck_amp = c.amp_scale
	_ck_len = c.wavelength_scale
	_ck_steep = c.steepness
	_ck_comps = c.components.duplicate()
	_comps = []
	_dx.clear()
	_dy.clear()
	_amp.clear()
	_wl.clear()
	_k.clear()
	_omega.clear()
	_hcap.clear()
	var len_mul: float = sqrt(sea_scale) * c.wavelength_scale
	var amp_mul: float = sea_scale * c.amp_scale
	for comp: Vector3 in c.components:
		var d: Vector2 = sea_dir.rotated(comp.x).normalized()
		var w := Vector4(d.x, d.y, comp.y * amp_mul, comp.z * len_mul)
		_comps.append(w)
		var k: float = TAU / w.w
		_dx.append(w.x)
		_dy.append(w.y)
		_amp.append(w.z)
		_wl.append(w.w)
		_k.append(k)
		_omega.append(sqrt(G * k))
		_hcap.append(c.steepness / (4.0 * k))


## Amplitude factor at p from the lagoon shelter mask (the depth factor is per wave).
static func _shelter(p: Vector2) -> float:
	if shelter_fn.is_valid():
		return clampf(float(shelter_fn.call(p)), 0.0, 1.0)
	return 1.0


## Gerstner displacement of the rest point p.
static func displacement(p: Vector2) -> Vector3:
	_ensure_cache()
	return _disp(p)


## displacement() without the cache check (callers check once).
static func _disp(p: Vector2) -> Vector3:
	var shelter: float = _shelter(p)
	var depth: float = Seabed.depth(p)
	var ox: float = 0.0
	var oy: float = 0.0
	var oz: float = 0.0
	for i in _comps.size():
		var wl: float = _wl[i]
		var a: float = _amp[i] * shelter
		if depth < wl * 0.5:
			a *= tanh(TAU / wl * maxf(depth, 0.0))
		if a <= 0.0:
			continue
		var dx: float = _dx[i]
		var dy: float = _dy[i]
		var f: float = _k[i] * (dx * p.x + dy * p.y) - _omega[i] * time
		var hc: float = minf(_hcap[i], a) * cos(f)
		ox += dx * hc
		oy += a * sin(f)
		oz += dy * hc
	return Vector3(ox, oy, oz)


## The rest point whose displaced position lies above p (fixed-point steps).
static func rest_point(p: Vector2) -> Vector2:
	_ensure_cache()
	return _rest(p)


static func _rest(p: Vector2) -> Vector2:
	var q: Vector2 = p
	for i in HEIGHT_STEPS:
		var dsp: Vector3 = _disp(q)
		q = Vector2(p.x - dsp.x, p.y - dsp.z)
	return q


## Water surface height (m) above world point p = (x, z).
static func height(p: Vector2) -> float:
	_ensure_cache()
	return _disp(_rest(p)).y


## Orbital velocity of the surface particle with rest point p, m/s.
static func velocity(p: Vector2) -> Vector3:
	_ensure_cache()
	var shelter: float = _shelter(p)
	var depth: float = Seabed.depth(p)
	var out := Vector3.ZERO
	for i in _comps.size():
		var a: float = _amp[i] * shelter * shallow_factor(depth, _wl[i])
		if a <= 0.0:
			continue
		var om: float = _omega[i]
		var f: float = _k[i] * (_dx[i] * p.x + _dy[i] * p.y) - om * time
		var hs: float = minf(_hcap[i], a) * om * sin(f)
		out += Vector3(_dx[i] * hs, -a * om * cos(f), _dy[i] * hs)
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
