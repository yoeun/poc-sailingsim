class_name Lightning
extends Node
## Lightning (ticket 16). Strikes come as a Poisson process at Weather.main.lightning_per_min
## (Stormy 3/min, Hurricane 6/min), each at a random point 1-6 km from the boat. A strike
## flashes an OmniLight3D (white-blue, range 4 km, energy 12) for 0.15 s with two flickers (on
## 0.04 s, off 0.03 s, on 0.08 s), sets the sky's `flash` to 1 decaying over 0.2 s, shows a
## jagged bolt ribbon for 0.2 s, and emits Events.lightning(distance) at once and
## Events.thunder(distance) after distance / 343 s of real time.
## Photosensitivity: at most two flashes per strike and at least MIN_GAP_S between strikes (so at
## most 3 flashes in any second); with Settings accessibility/reduced_flashes the light's energy
## is x 0.3 and the sky does not flash.
## The camera's far plane is 4 km: a bolt farther than BOLT_FAR_M is drawn at BOLT_FAR_M along
## the same bearing, scaled about the boat, so it looks the same size and shape.
## Ticked from World.sim_step (real seconds); created by world.gd.

const FLASH_ENERGY: float = 12.0
const LIGHT_RANGE_M: float = 4000.0
const LIGHT_HEIGHT_M: float = 300.0
const LIGHT_COLOR := Color(0.82, 0.88, 1.0)
const DIST_M := Vector2(1000.0, 6000.0)
const SOUND_MPS: float = 343.0
## The flash: on, off, on (seconds); the sky flash restarts at each "on".
const PATTERN: Array[float] = [0.04, 0.03, 0.08]
const SKY_DECAY_S: float = 0.2
const BOLT_SHOW_S: float = 0.2
const BOLT_SEGMENTS := Vector2i(6, 9)
const BOLT_WIDTH_M: float = 1.5
const BOLT_BASE_M: float = 700.0  # cloud base
const BOLT_JITTER_M: float = 45.0
const BOLT_FAR_M: float = 3500.0
const MIN_GAP_S: float = 1.5
const REDUCED_ENERGY: float = 0.3
const HISTORY_MAX: int = 256

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var boat: Node3D  # strikes are placed around it; the origin when null
var rate_override: float = -1.0  # strikes per minute; negative = Weather.main.lightning_per_min
var strike_count: int = 0
## One entry per strike, newest last: { t (seconds of ticking), distance, at (Vector2) }.
var history: Array[Dictionary] = []
var light: OmniLight3D
var bolt: MeshInstance3D

var _t: float = 0.0
var _since: float = MIN_GAP_S
var _flash_t: float = -1.0  # seconds since the flash began; -1 = none
var _reduced: bool = false
var _thunders: Array[Vector2] = []  # (seconds left, distance)
var _mat: StandardMaterial3D


func _init() -> void:
	name = "Lightning"
	rng.seed = Game.rng_seed(Game.RNG_WEATHER) + 17
	light = OmniLight3D.new()
	light.name = "Flash"
	light.light_color = LIGHT_COLOR
	light.omni_range = LIGHT_RANGE_M
	light.light_energy = 0.0
	light.shadow_enabled = false
	light.visible = false
	add_child(light)
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = Color(0.95, 0.97, 1.0)
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.disable_fog = true
	bolt = MeshInstance3D.new()
	bolt.name = "Bolt"
	bolt.material_override = _mat
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.extra_cull_margin = 4000.0
	bolt.visible = false
	add_child(bolt)


## The sky's flash level now (0..1), as sent to SkyController.flash.
func sky_flash() -> float:
	if _flash_t < 0.0 or _reduced:
		return 0.0
	var start: float = 0.0
	var at: float = 0.0
	for i in PATTERN.size():
		if i % 2 == 0 and _flash_t >= at:
			start = at
		at += PATTERN[i]
	return clampf(1.0 - (_flash_t - start) / SKY_DECAY_S, 0.0, 1.0)


## True while one of the flash's two "on" phases runs.
func light_on() -> bool:
	if _flash_t < 0.0:
		return false
	var at: float = 0.0
	for i in PATTERN.size():
		if _flash_t < at + PATTERN[i]:
			return i % 2 == 0
		at += PATTERN[i]
	return false


func tick(dt: float) -> void:
	_t += dt
	_since += dt
	_advance_thunder(dt)
	var rate: float = rate_override
	if rate < 0.0:
		rate = Weather.main.lightning_per_min if Weather.main != null else 0.0
	if rate > 0.0 and _since >= MIN_GAP_S:
		if rng.randf() < 1.0 - exp(-rate / 60.0 * dt):
			var d: float = rng.randf_range(DIST_M.x, DIST_M.y)
			var a: float = rng.randf() * TAU
			strike(_origin() + Vector2(cos(a), sin(a)) * d)
	_advance_flash(dt)


## A strike at this world point (x, z): the flash, the bolt, the events. Tests and debug.
func strike(at: Vector2) -> void:
	var origin: Vector2 = _origin()
	var distance: float = origin.distance_to(at)
	strike_count += 1
	_since = 0.0
	history.append({"t": _t, "distance": distance, "at": at})
	if history.size() > HISTORY_MAX:
		history.pop_front()
	_reduced = bool(Settings.get_value("accessibility", "reduced_flashes", false))
	_flash_t = 0.0
	var dir: Vector2 = (at - origin).normalized() if distance > 0.0 else Vector2.DOWN
	light.global_position = Vector3(at.x, LIGHT_HEIGHT_M, at.y)
	light.light_energy = FLASH_ENERGY * (REDUCED_ENERGY if _reduced else 1.0)
	_build_bolt(origin, dir, distance)
	_thunders.append(Vector2(distance / SOUND_MPS, distance))
	_apply_flash()
	Events.lightning.emit(distance)


func _advance_thunder(dt: float) -> void:
	var i: int = 0
	while i < _thunders.size():
		var th: Vector2 = _thunders[i]
		th.x -= dt
		if th.x <= 0.0:
			_thunders.remove_at(i)
			Events.thunder.emit(th.y)
		else:
			_thunders[i] = th
			i += 1


func _advance_flash(dt: float) -> void:
	if _flash_t < 0.0:
		return
	_flash_t += dt
	_apply_flash()
	if _flash_t >= BOLT_SHOW_S and _flash_t >= _pattern_total():
		_flash_t = -1.0
		_apply_flash()


func _pattern_total() -> float:
	var s: float = 0.0
	for x: float in PATTERN:
		s += x
	return s


func _apply_flash() -> void:
	var on: bool = light_on()
	light.visible = on
	bolt.visible = _flash_t >= 0.0 and _flash_t < BOLT_SHOW_S
	if SkyController.main != null:
		SkyController.main.flash = sky_flash()


func _origin() -> Vector2:
	if boat == null:
		return Vector2.ZERO
	return Vector2(boat.global_position.x, boat.global_position.z)


## A jagged ribbon from the cloud base down to the water, facing the strike's bearing, drawn at
## BOLT_FAR_M at most (scaled about the boat).
func _build_bolt(origin: Vector2, dir: Vector2, distance: float) -> void:
	var k: float = minf(1.0, BOLT_FAR_M / maxf(distance, 1.0))
	var base: Vector2 = origin + dir * distance * k
	var side := Vector3(-dir.y, 0.0, dir.x)  # across the view, in the horizontal plane
	var n: int = rng.randi_range(BOLT_SEGMENTS.x, BOLT_SEGMENTS.y)
	var verts := PackedVector3Array()
	var half: float = BOLT_WIDTH_M * 0.5 * k
	var off := Vector3.ZERO
	for i in n + 1:
		var f: float = float(i) / float(n)
		if i > 0 and i < n:
			off += side * rng.randf_range(-1.0, 1.0) * BOLT_JITTER_M * k
		elif i == n:
			off *= 0.5
		var p := Vector3(base.x, BOLT_BASE_M * k * (1.0 - f), base.y) + off
		verts.append(p - side * half)
		verts.append(p + side * half)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	bolt.mesh = mesh
