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
## Issue #118, big seas: the long waves the weather brings, on top of the wind waves; null = off.
static var swell: Swell
## func(p: Vector2, dir: int) -> float in 0..1: the shelter from long waves that come from compass
## direction dir (0 = N, 4 = E, 16 in all); empty = 1.0.
static var swell_shelter_fn: Callable = Callable()
## The centre of the near grid (GerstnerOcean; INF = not drawn): is_far() things ride swell_height().
static var view_centre: Vector2 = Vector2.INF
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


## Per wave: dir.x, dir.y, amplitude (m), wavelength (m), after sea_scale and the knobs: the four
## wind waves, then Swell's two sets of two long waves (#118; amplitude 0 when off or faded out).
## Shelter and shallow-water factors are per point and not included. Read only (cached).
static func components_now() -> Array[Vector4]:
	return backend().components()


## Amplitude factor at p from the lagoon shelter mask (the depth factor is per wave).
static func shelter_at(p: Vector2) -> float:
	if shelter_fn.is_valid():
		return clampf(float(shelter_fn.call(p)), 0.0, 1.0)
	return 1.0


## Each wave's amplitude at rest point p, shelter and depth included (as components_now()).
static func local_amps(p: Vector2) -> PackedFloat64Array:
	return backend().local_amps(p)


## Shelter from long waves from compass direction dir (0..15) at p (#118).
static func swell_shelter_at(p: Vector2, dir: int) -> float:
	if swell_shelter_fn.is_valid():
		return clampf(float(swell_shelter_fn.call(p, dir)), 0.0, 1.0)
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


## Once a frame, before a batch of surface_at queries (the wave clock now).
static func surface_prepare() -> void:
	backend().surface_prepare(time)


## Each wave's angular frequency, for a `response` of surface_at (empty: no per-wave waves).
static func surface_omegas() -> PackedFloat64Array:
	return backend().surface_omegas()


## A cheap approximate surface query for many objects a frame (needs surface_prepare()):
## Vector4(height, slope x, slope z, the water's height), heights above the tide included. It is
## Waves.height and Waves.normal with the horizontal orbit left out; for `response` see
## WaveBackend.surface_at.
static func surface_at(p: Vector2, response: PackedFloat64Array = PackedFloat64Array()) -> Vector4:
	var s: Vector4 = backend().surface_at(p, response)
	s.x += tide_m
	s.w += tide_m
	return s


## surface_at with `shelter` (shelter_at p) and `depth` (Seabed.depth p) given: for a caller that
## keeps them for a while, since they cost more than the waves themselves.
static func surface_at_in(
	p: Vector2, shelter: float, depth: float, response: PackedFloat64Array = PackedFloat64Array()
) -> Vector4:
	var s: Vector4 = backend().surface_at_in(p, shelter, depth, response)
	s.x += tide_m
	s.w += tide_m
	return s


## Issue #118: the tide and the long waves alone above p, cheaply (one fixed-point step): for things
## far from the camera, where the drawn sea has no wind waves.
static func swell_height(p: Vector2) -> float:
	return backend().swell_height(p, time) + tide_m


## Beyond the near grid (#118, big seas only): ride swell_height() there.
static func is_far(p: Vector2) -> bool:
	if swell == null or view_centre.x == INF:
		return false
	return p.distance_to(view_centre) > Swell.cfg().ride_far_m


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


## Issue #118: big seas on: the long waves of w's weather, at their full height from the first step.
## seed_value: Game.rng_seed(Game.RNG_SWELL). stop_swell() (the World's end) turns them off.
static func start_swell(w: Weather, seed_value: int) -> void:
	swell = Swell.new(w.kinds, seed_value)
	w.kind_forced.connect(swell.snap)


static func stop_swell() -> void:
	swell = null


## Issue #118: steps the long waves by dt game seconds toward the sea the weather asks for, with
## their phases continuous at phase_anchor. Nothing when big seas are off.
static func update_swell(dt: float, w: Weather) -> void:
	if swell == null or w == null:
		return
	var from: float = w.step_wind_from_deg
	if not is_finite(from):
		from = rad_to_deg(Wind.main.base_from) if Wind.main != null else 0.0
	var before: Array[Vector4] = swell.waves.duplicate()
	var v: int = swell.version
	swell.tick(dt, swell.target_height(w, Clock.game_time), from)
	if swell.version != v:
		_rebase_phase(before, swell.waves, cfg().components.size())


## Phase offset of component i (0 when none).
static func phase(i: int) -> float:
	return wave_phase[i] if i < wave_phase.size() else 0.0


## A new sea (World start, tests): no phase offsets.
static func reset_phase() -> void:
	wave_phase = PackedFloat64Array()


## first: the component index of old[0] (the long waves follow the wind waves).
static func _rebase_phase(old: Array[Vector4], now: Array[Vector4], first: int = 0) -> void:
	if old.size() != now.size():
		return
	while wave_phase.size() < first + now.size():
		wave_phase.append(0.0)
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
		wave_phase[first + i] = fposmod(wave_phase[first + i] + fa - fb, TAU)


## Amplitude factor for a wave of the given length in water of the given depth.
static func shallow_factor(depth_m: float, wavelength_m: float) -> float:
	if depth_m >= wavelength_m * 0.5:
		return 1.0
	return tanh(TAU / wavelength_m * maxf(depth_m, 0.0))


## Significant wave height (m) of the open sea now (no shelter or depth).
static func significant_height() -> float:
	return backend().significant_height()
