class_name WaveBackend
extends RefCounted
## One way of making the sea (#5). Waves (sim/waves.gd) delegates every query to the
## active backend. Points are world (x, z); t is the wave clock in seconds (Waves.time).
## Sea state (Waves.sea_scale, Waves.sea_dir, Waves.shelter_fn) stays on Waves, shared by all
## backends, so switching backends keeps the sea state.

const NORMAL_EPS := 0.5


## Water surface height (m) above world point p.
func height(_p: Vector2, _t: float) -> float:
	return 0.0


## (height, dh/dx, dh/dz) above world point p (central differences of height() unless a backend
## knows better; #117).
func height_slope(p: Vector2, t: float) -> Vector3:
	var e: float = NORMAL_EPS
	var hx: float = height(p + Vector2(e, 0.0), t) - height(p - Vector2(e, 0.0), t)
	var hz: float = height(p + Vector2(0.0, e), t) - height(p - Vector2(0.0, e), t)
	return Vector3(height(p, t), hx / (2.0 * e), hz / (2.0 * e))


## Orbital velocity (m/s) of the surface particle with rest point p.
func velocity(_p: Vector2, _t: float) -> Vector3:
	return Vector3.ZERO


## Surface normal at p (central differences of height() unless a backend knows better).
func normal(p: Vector2, t: float) -> Vector3:
	var e: float = NORMAL_EPS
	var hx: float = height(p + Vector2(e, 0.0), t) - height(p - Vector2(e, 0.0), t)
	var hz: float = height(p + Vector2(0.0, e), t) - height(p - Vector2(0.0, e), t)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


## Moves Waves.sea_scale and Waves.sea_dir toward the state the wind asks for (shared by all
## backends); a backend overrides this to also follow the sea state, and calls super().
func update_sea_state(dt: float, wind_mps: float, wind_from: float) -> void:
	var c: WaterConfig = Waves.cfg()
	var target: float = clampf(
		pow(maxf(wind_mps, 0.0) / c.ref_wind_mps, c.wind_exponent), c.sea_scale_min, c.sea_scale_max
	)
	Waves.sea_scale += (target - Waves.sea_scale) * (1.0 - exp(-dt / c.sea_scale_tau_s))
	var a: float = wind_from + PI
	var want := Vector2(sin(a), -cos(a))
	var diff: float = Waves.sea_dir.angle_to(want)
	var max_turn: float = c.sea_dir_turn_rate * dt
	Waves.sea_dir = Waves.sea_dir.rotated(clampf(diff, -max_turn, max_turn)).normalized()


## A new node that draws this sea (the World's Ocean node adds it as its child).
func render_node() -> Node3D:
	return Node3D.new()


## Displacement (m) of the rest point p: x and z horizontal, y height.
func displacement(_p: Vector2, _t: float) -> Vector3:
	return Vector3.ZERO


## The rest point whose displaced position lies above p.
func rest_point(p: Vector2, _t: float) -> Vector2:
	return p


## The wave components the physics uses: dir.x, dir.y, amplitude (m), wavelength (m).
func components() -> Array[Vector4]:
	return []


## Each component's amplitude at rest point p, shelter and depth included.
func local_amps(_p: Vector2) -> PackedFloat64Array:
	return PackedFloat64Array()


## The long waves' height alone above p (#118), one fixed-point step; a backend without them: 0.
func swell_height(_p: Vector2, _t: float) -> float:
	return 0.0


## Significant wave height (m) of the sea this backend draws, before shelter and depth.
func significant_height() -> float:
	return 0.0
