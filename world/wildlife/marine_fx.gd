class_name MarineFx
extends Node3D
## Splashes and whale blows (ticket 29). A splash when a leaping animal falls back in: 20–60
## soft droplets in the bow spray's look (boat/fx/spray.gd's lit soft material), thrown up and
## falling back. A blow: a white plume rising about 4 m and drifting downwind over 3 s. Small
## pools of one-shot GPUParticles3D, top level in world space; each plays its sound cue.

const SPLASH_POOL: int = 4
const BLOW_POOL: int = 3
const SPLASH_MAX: int = 60
const SPLASH_MIN: int = 20
const SPLASH_LIFE_S: float = 1.2
const SPLASH_SPEED_MPS := Vector2(2.0, 5.0)
const SPLASH_SIZE_M := Vector2(0.15, 0.45)
const SPLASH_RADIUS_M: float = 0.8
const SPLASH_COLOR := Color(0.9, 0.95, 1.0, 0.85)
const BLOW_COUNT: int = 100
const BLOW_LIFE_S: float = 3.0
const BLOW_SPEED_MPS := Vector2(5.0, 7.0)
const BLOW_DAMPING: float = 4.5  # the plume tops out near 4 m
const BLOW_SIZE_M := Vector2(0.9, 1.8)
const BLOW_GROW: float = 3.0
const BLOW_COLOR := Color(0.97, 0.98, 1.0, 0.9)
const BLOW_WIND_CARRY: float = 0.6  # the plume drifts at this share of the wind
const SPLASH_CUE: StringName = &"marine_splash"
const BLOW_CUE: StringName = &"whale_blow"

var splash_count: int = 0
var blow_count: int = 0
var sounds: bool = true

var _splashes: Array[GPUParticles3D] = []
var _blows: Array[GPUParticles3D] = []
var _next_splash: int = 0
var _next_blow: int = 0


func _ready() -> void:
	top_level = true
	for i: int in SPLASH_POOL:
		_splashes.append(_make(SPLASH_MAX, SPLASH_LIFE_S, _splash_material(), SPLASH_SIZE_M.y))
	for i: int in BLOW_POOL:
		_blows.append(_make(BLOW_COUNT, BLOW_LIFE_S, _blow_material(), BLOW_SIZE_M.y))


func _process(_delta: float) -> void:
	# A paused game holds the particles still (the quality loop's z-fighting check compares
	# two frames).
	var s: float = 0.0 if Clock.paused else 1.0
	for e: GPUParticles3D in _splashes + _blows:
		e.speed_scale = s


## A splash of `count` droplets (20–60) at p.
func splash(p: Vector3, count: int) -> void:
	splash_count += 1
	if sounds:
		Cues.play(SPLASH_CUE, p, linear_to_db(clampf(float(count) / SPLASH_MAX, 0.3, 1.0)))
	if _splashes.is_empty():
		return
	var e: GPUParticles3D = _splashes[_next_splash]
	_next_splash = (_next_splash + 1) % _splashes.size()
	e.global_position = p
	_tint(e)
	e.amount_ratio = clampf(float(count), SPLASH_MIN, SPLASH_MAX) / SPLASH_MAX
	e.restart()


## A whale's blow at p (the blowhole, just above the surface), drifting with `wind` (m/s, x z).
func blow(p: Vector3, wind: Vector2) -> void:
	blow_count += 1
	if sounds:
		Cues.play(BLOW_CUE, p)
	if _blows.is_empty():
		return
	var e: GPUParticles3D = _blows[_next_blow]
	_next_blow = (_next_blow + 1) % _blows.size()
	e.global_position = p
	var pm := e.process_material as ParticleProcessMaterial
	pm.gravity = Vector3(wind.x, 0.0, wind.y) * BLOW_WIND_CARRY
	_tint(e)
	e.restart()


## White by day, a faint grey at night (as the bow spray, ticket 73).
func _tint(e: GPUParticles3D) -> void:
	var t: float = WakeTrail.night_tint()
	((e.draw_pass_1 as QuadMesh).material as StandardMaterial3D).albedo_color = Color(t, t, t)


func _make(amount: int, life: float, pm: ParticleProcessMaterial, size: float) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.one_shot = true
	e.emitting = false
	e.explosiveness = 0.9
	e.local_coords = false
	e.amount = amount
	e.lifetime = life
	e.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := Spray.lit_soft_material()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	quad.material = mat
	e.draw_pass_1 = quad
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-15.0, -5.0, -15.0), Vector3(30.0, 20.0, 30.0))
	add_child(e)
	return e


func _splash_material() -> ParticleProcessMaterial:
	var pm := _base(SPLASH_SIZE_M, 1.6, SPLASH_COLOR)
	pm.direction = Vector3.UP
	pm.spread = 35.0
	pm.gravity = Vector3(0.0, -Animal.GRAVITY, 0.0)
	pm.initial_velocity_min = SPLASH_SPEED_MPS.x
	pm.initial_velocity_max = SPLASH_SPEED_MPS.y
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = SPLASH_RADIUS_M
	return pm


func _blow_material() -> ParticleProcessMaterial:
	var pm := _base(BLOW_SIZE_M, BLOW_GROW, BLOW_COLOR)
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = BLOW_SPEED_MPS.x
	pm.initial_velocity_max = BLOW_SPEED_MPS.y
	pm.damping_min = BLOW_DAMPING
	pm.damping_max = BLOW_DAMPING
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.3
	return pm


## Sizes from size_m.x to size_m.y, growing `grow` x over the life, fading out (as Spray).
func _base(size_m: Vector2, grow: float, col: Color) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.scale_min = size_m.x / size_m.y
	pm.scale_max = 1.0
	var curve := Curve.new()
	curve.max_value = grow
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, grow))
	var curve_tex := CurveTexture.new()
	curve_tex.curve = curve
	pm.scale_curve = curve_tex
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.lifetime_randomness = 0.4
	var ramp := Gradient.new()
	ramp.set_color(0, col)
	ramp.add_point(0.6, Color(col.r, col.g, col.b, col.a * 0.7))
	ramp.set_color(ramp.get_point_count() - 1, Color(col.r, col.g, col.b, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	return pm
