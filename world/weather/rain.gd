class_name Rain
extends GPUParticles3D
## Rain (ticket 16): a box of falling streaks 60 x 30 x 60 m following the camera's look point
## (top 25 m above the water), tilted by the apparent wind at the boat (drop velocity = (0, -9, 0)
## + apparent wind x 0.8), plus rings spreading on the water within 40 m of the boat. How much
## falls follows Weather.main.rain: the particle amount stays fixed (a change restarts a
## particle system) and amount_ratio carries rain x max_drops / amount, smoothed so drops never
## pop in or out. Drops live long enough to fall to the water and slip under the sea's surface.
## The rings are a CPU pool (a MultiMesh), because each sits at Waves.height.
## Child of World; `boat` and `look` are set by world.gd.

## Drops at rain = 1 by graphics preset (ticket 52 stores "graphics/preset"; High until then).
const DROPS: Dictionary = {&"high": 6000, &"medium": 4000, &"low": 2000, &"deck": 3000}
const DEFAULT_PRESET: StringName = &"high"
const BOX := Vector3(60.0, 30.0, 60.0)
const TOP_M: float = 25.0
const BELOW_M: float = 2.0  # drops fall this far under the sea's mean level (hidden by it)
const FALL_MPS: float = 9.0
const WIND_FACTOR: float = 0.8
const DROP_LENGTH_M: float = 0.6
const DROP_WIDTH_M: float = 0.02
const DROP_ALPHA: float = 0.35
const SPEED_SPREAD: float = 0.08  # drops fall at 1 +- this x the velocity
const FOLLOW_PER_S: float = 1.5  # rate the drop count follows rain
const RING_RATE_PER_S: float = 60.0  # at rain = 1
const RING_RADIUS_M := Vector2(0.05, 0.5)
const RING_LIFE_S: float = 0.6
const RING_AREA_M: float = 40.0
const RING_LIFT_M: float = 0.04
const RING_SLOTS: int = 48  # 60 x 0.6 = 36 alive at most, with spare
const MIN_TINT: float = 0.3

var boat: Node3D
var physics: BoatPhysics
var look: Node3D  # the camera rig's look point
var rain: float = 0.0  # smoothed rain, 0..1
var max_drops: int = 6000
var rings: MultiMeshInstance3D
var ring_count: int = 0  # rings alive now (tests)

var _proc: ParticleProcessMaterial
var _mat: ShaderMaterial
var _ring_mat: ShaderMaterial
var _mm: MultiMesh
var _ring_pos: PackedVector2Array = PackedVector2Array()
var _ring_age: PackedFloat32Array = PackedFloat32Array()
var _ring_acc: float = 0.0
var _rng := RandomNumberGenerator.new()
var _next_ring: int = 0
var _fall: Vector3 = Vector3(0.0, -FALL_MPS, 0.0)


func _ready() -> void:
	top_level = true
	_rng.seed = Game.rng_seed(Game.RNG_WEATHER) + 29
	max_drops = setting_drops()
	amount = max_drops
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)
	lifetime = (TOP_M + BELOW_M) / FALL_MPS
	local_coords = false
	amount_ratio = 0.0
	emitting = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-90.0, -35.0, -90.0), Vector3(180.0, 50.0, 180.0))
	_proc = ParticleProcessMaterial.new()
	_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_proc.emission_box_extents = Vector3(BOX.x * 0.5, 0.05, BOX.z * 0.5)
	_proc.gravity = Vector3.ZERO
	_proc.initial_velocity_min = FALL_MPS * (1.0 - SPEED_SPREAD)
	_proc.initial_velocity_max = FALL_MPS * (1.0 + SPEED_SPREAD)
	_proc.direction = Vector3.DOWN
	_proc.spread = 0.0
	process_material = _proc
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/rain_streak.gdshader")
	_mat.set_shader_parameter("length_m", DROP_LENGTH_M)
	_mat.set_shader_parameter("width_m", DROP_WIDTH_M)
	_mat.set_shader_parameter("alpha", DROP_ALPHA)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.center_offset = Vector3(0.0, 0.5, 0.0)  # UV.y runs along the drop
	quad.material = _mat
	draw_pass_1 = quad
	_build_rings()


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.disconnect(_on_settings_changed)


## Drops at rain = 1: Settings graphics/rain_drops (ticket 52), else by the stored preset name.
static func setting_drops() -> int:
	var preset := StringName(str(Settings.get_value("graphics", "preset", String(DEFAULT_PRESET))))
	return maxi(int(Settings.get_value("graphics", "rain_drops", drops_for_preset(preset))), 1)


func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if section != "graphics":
		return
	var n: int = setting_drops()
	if n != max_drops:
		max_drops = n
		amount = n


static func drops_for_preset(preset: StringName) -> int:
	return int(DROPS.get(preset, DROPS[DEFAULT_PRESET]))


## Drops falling at this rain (0..1) with `max` at rain = 1.
static func drops_for(rain_amount: float, max_count: int) -> int:
	return roundi(clampf(rain_amount, 0.0, 1.0) * float(max_count))


## The drop velocity: (0, -9, 0) + the apparent wind x 0.8 (the air's velocity relative to the
## boat, world axes: x east, z south).
static func drop_velocity(apparent_wind: Vector2) -> Vector3:
	return (
		Vector3(0.0, -FALL_MPS, 0.0) + Vector3(apparent_wind.x, 0.0, apparent_wind.y) * WIND_FACTOR
	)


## Drops in the air at full steady state: the particle amount x amount_ratio.
func drop_count() -> int:
	return roundi(float(amount) * amount_ratio)


## Sets the rain at once (tests, a new World); play follows Weather.main.rain smoothly.
func set_rain(value: float) -> void:
	rain = clampf(value, 0.0, 1.0)
	_apply_ratio(rain)


func _apply_ratio(r: float) -> void:
	amount_ratio = clampf(float(drops_for(r, max_drops)) / float(maxi(amount, 1)), 0.0, 1.0)
	var on: bool = amount_ratio > 0.0
	if on != emitting:
		emitting = on


func _process(delta: float) -> void:
	# a paused game holds the rain still (the quality loop's z-fighting check compares frames)
	var paused: bool = Clock.paused
	speed_scale = 0.0 if paused else 1.0
	if paused:
		delta = 0.0
	var target: float = Weather.main.rain if Weather.main != null else 0.0
	rain = move_toward(rain, target, FOLLOW_PER_S * delta)
	_apply_ratio(rain)
	var tint: float = _tint()
	_mat.set_shader_parameter("tint", tint)
	_ring_mat.set_shader_parameter("tint", tint)
	_place_box()
	_update_rings(delta)


func _tint() -> float:
	var wx: Weather = Weather.main
	return clampf(wx.day_ambient if wx != null else 1.0, MIN_TINT, 1.0)


## The apparent wind at the boat, world axes (x, z).
func _apparent_wind() -> Vector2:
	if physics == null or Wind.main == null:
		return Vector2.ZERO
	return Wind.main.velocity_at(physics.pos) - physics.world_velocity()


func _place_box() -> void:
	_fall = drop_velocity(_apparent_wind())
	_proc.direction = _fall.normalized()
	_proc.initial_velocity_min = _fall.length() * (1.0 - SPEED_SPREAD)
	_proc.initial_velocity_max = _fall.length() * (1.0 + SPEED_SPREAD)
	_mat.set_shader_parameter("fall_dir", _fall.normalized())
	var c := Vector3.ZERO
	if look != null:
		c = look.global_position
	elif boat != null:
		c = boat.global_position
	# the drops drift sideways while they fall: start them upwind of the look point so the
	# box of falling rain is centred on it half way down
	var drift: Vector3 = Vector3(_fall.x, 0.0, _fall.z) * (lifetime * 0.5)
	global_position = Vector3(c.x, TOP_M, c.z) - drift
	global_rotation = Vector3.ZERO


# --- rings on the water ---


func _build_rings() -> void:
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = preload("res://shaders/rain_ring.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.orientation = PlaneMesh.FACE_Y
	quad.material = _ring_mat
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = quad
	_mm.instance_count = RING_SLOTS
	rings = MultiMeshInstance3D.new()
	rings.name = "Rings"
	rings.multimesh = _mm
	rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rings.extra_cull_margin = 100.0
	add_child(rings)
	_ring_pos.resize(RING_SLOTS)
	_ring_age.resize(RING_SLOTS)
	_ring_age.fill(-1.0)
	for i in RING_SLOTS:
		_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		_mm.set_instance_custom_data(i, Color(1.0, 0.0, 0.0, 0.0))


func _update_rings(delta: float) -> void:
	rings.global_transform = Transform3D.IDENTITY  # the rings are world positions
	var origin: Vector2 = _boat_xz()
	_ring_acc += RING_RATE_PER_S * rain * delta
	var spawn: int = int(_ring_acc)
	_ring_acc -= float(spawn)
	for _i in spawn:
		_spawn_ring(origin)
	var alive: int = 0
	for i in RING_SLOTS:
		var age: float = _ring_age[i]
		if age < 0.0:
			continue
		age += delta
		if age >= RING_LIFE_S:
			_ring_age[i] = -1.0
			_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			continue
		_ring_age[i] = age
		alive += 1
		var f: float = age / RING_LIFE_S
		var diameter: float = 2.0 * lerpf(RING_RADIUS_M.x, RING_RADIUS_M.y, f)
		var p: Vector2 = _ring_pos[i]
		var xf := Transform3D(
			Basis.from_scale(Vector3(diameter, 1.0, diameter)),
			Vector3(p.x, Waves.height(p) + RING_LIFT_M, p.y)
		)
		_mm.set_instance_transform(i, xf)
		_mm.set_instance_custom_data(i, Color(f, 0.0, 0.0, 0.0))
	ring_count = alive


func _spawn_ring(origin: Vector2) -> void:
	for _k in RING_SLOTS:  # the first free slot after the last one used
		_next_ring = (_next_ring + 1) % RING_SLOTS
		if _ring_age[_next_ring] < 0.0:
			var a: float = _rng.randf() * TAU
			var r: float = RING_AREA_M * sqrt(_rng.randf())
			_ring_pos[_next_ring] = origin + Vector2(cos(a), sin(a)) * r
			_ring_age[_next_ring] = 0.0
			return


func _boat_xz() -> Vector2:
	if physics != null:
		return physics.pos
	if boat != null:
		return Vector2(boat.global_position.x, boat.global_position.z)
	return Vector2.ZERO
