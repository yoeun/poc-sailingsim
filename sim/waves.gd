class_name Waves
extends RefCounted
## The one place the game asks about the water. Every query goes to the active wave backend
## (water/backends/, #5): Gerstner (#34) or the FFT ocean. The backend is picked by
## WaterConfig.backend; the SAILSIM_WAVES env var overrides it (test runs with each backend).

const G := 9.81
const CONFIG_PATH := "res://data/water_config.tres"
const NORMAL_EPS := 0.5
const HEIGHT_STEPS := 5
const BACKEND_ENV := "SAILSIM_WAVES"

static var config: WaterConfig  # loaded lazily from res://data/water_config.tres
static var time: float = 0.0  # wave clock in seconds; World.sim_step sets it to Clock.sim_time
static var sea_dir: Vector2 = Vector2(0, 1)  # unit vector, direction the waves TRAVEL (x, z)
static var sea_scale: float = 1.0
static var shelter_fn: Callable = Callable()  # func(p: Vector2) -> float in 0..1; empty = 1.0
## Issue #69: the tide (m above mean sea level) that lifts the whole sea; World.sim_step sets it
## from Seabed.tide_m(). height() includes it; displacement() is the waves alone.
static var tide_m: float = 0.0
## Issue #69: func(p: Vector2) -> Vector2, the tidal current (m/s, x, z); empty = none.
static var current_fn: Callable = Callable()
## Per-component phase offsets (rad, Gerstner). A component's phase is k (d . p) - omega t +
## wave_phase[i]; when update_sea_state changes the wavelengths or the direction, the offsets
## are rebased so the phase stays continuous at phase_anchor (the boat, set by World.sim_step).
## Without them omega t jumps when omega changes late in a run (#45: a weather change at
## t = 40 min sent the waves racing and the measured period off by a second). Empty = zeros.
static var wave_phase: PackedFloat64Array = PackedFloat64Array()
static var phase_anchor: Vector2 = Vector2.ZERO
static var _backend: WaveBackend
static var _backend_name: StringName = &""


static func cfg() -> WaterConfig:
	if config == null:
		config = load(CONFIG_PATH) as WaterConfig
		if config == null:
			config = WaterConfig.new()
	return config


## The active backend, made on first use from the env override or WaterConfig.backend.
static func backend() -> WaveBackend:
	if _backend == null:
		var name: String = OS.get_environment(BACKEND_ENV)
		set_backend(StringName(name) if name != "" else cfg().backend)
	return _backend


## &"gerstner" or &"fft"; anything else falls back to Gerstner. Existing render nodes keep
## drawing the old backend until the Ocean is rebuilt.
static func set_backend(name: StringName) -> void:
	if name == &"fft":
		_backend = FftBackend.new()
		_backend_name = &"fft"
	else:
		_backend = GerstnerBackend.new()
		_backend_name = &"gerstner"


## Drops the active backend; the next query picks it again from the env var or the config.
static func reset_backend() -> void:
	_backend = null
	_backend_name = &""


static func backend_name() -> StringName:
	backend()
	return _backend_name


## A new node that draws the active backend's sea.
static func render_node() -> Node3D:
	return backend().render_node()


## Per wave: dir.x, dir.y, amplitude (m), wavelength (m), after sea_scale and the knobs.
## Shelter and shallow-water factors are per point and not included. Read only (cached).
static func components_now() -> Array[Vector4]:
	return backend().components()


## Amplitude factor at p from the lagoon shelter mask (the depth factor is per wave).
static func shelter_at(p: Vector2) -> float:
	if shelter_fn.is_valid():
		return clampf(float(shelter_fn.call(p)), 0.0, 1.0)
	return 1.0


## Displacement of the rest point p (x, z horizontal, y height).
static func displacement(p: Vector2) -> Vector3:
	return backend().displacement(p, time)


## The rest point whose displaced position lies above p.
static func rest_point(p: Vector2) -> Vector2:
	return backend().rest_point(p, time)


## Water surface height (m) above world point p = (x, z): the waves on top of the tide.
static func height(p: Vector2) -> float:
	return backend().height(p, time) + tide_m


## (height, dh/dx, dh/dz) of the surface above world point p: height() and its slope in one query,
## for the price of about one height() on the Gerstner sea (#117).
static func height_slope(p: Vector2) -> Vector3:
	return backend().height_slope(p, time) + Vector3(tide_m, 0.0, 0.0)


## Orbital velocity of the surface particle with rest point p, m/s.
static func velocity(p: Vector2) -> Vector3:
	return backend().velocity(p, time)


## Surface normal at p.
static func normal(p: Vector2) -> Vector3:
	return backend().normal(p, time)


## Tidal current, m/s (x, z): the region's CurrentField at the game time now (#69).
static func current(p: Vector2) -> Vector2:
	if current_fn.is_valid():
		return current_fn.call(p)
	return Vector2.ZERO


## Move sea_scale and sea_dir toward the state the wind asks for (and keep the phases
## continuous at phase_anchor).
static func update_sea_state(dt: float, tws_mps: float, wind_from: float) -> void:
	var gerstner: bool = backend_name() == &"gerstner"
	var before: Array[Vector4] = components_now().duplicate() if gerstner else []
	backend().update_sea_state(dt, tws_mps, wind_from)
	if gerstner:
		_rebase_phase(before, components_now())


## Phase offset of component i (0 when none).
static func phase(i: int) -> float:
	return wave_phase[i] if i < wave_phase.size() else 0.0


## A new sea (World start, tests): no phase offsets.
static func reset_phase() -> void:
	wave_phase = PackedFloat64Array()


static func _rebase_phase(old: Array[Vector4], now: Array[Vector4]) -> void:
	if old.size() != now.size():
		return
	if wave_phase.size() != now.size():
		wave_phase.resize(now.size())
	var p: Vector2 = phase_anchor
	for i in now.size():
		var a: Vector4 = old[i]
		var b: Vector4 = now[i]
		if a == b:
			continue
		var ka: float = TAU / a.w
		var kb: float = TAU / b.w
		var fa: float = ka * (a.x * p.x + a.y * p.y) - sqrt(G * ka) * time
		var fb: float = kb * (b.x * p.x + b.y * p.y) - sqrt(G * kb) * time
		wave_phase[i] = fposmod(wave_phase[i] + fa - fb, TAU)


## Amplitude factor for a wave of the given length in water of the given depth.
static func shallow_factor(depth_m: float, wavelength_m: float) -> float:
	if depth_m >= wavelength_m * 0.5:
		return 1.0
	return tanh(TAU / wavelength_m * maxf(depth_m, 0.0))


## Significant wave height (m) of the open sea now (no shelter or depth).
static func significant_height() -> float:
	return backend().significant_height()
