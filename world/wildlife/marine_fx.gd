class_name MarineFx
extends Node3D
## Splashes and whale blows (#61). A splash when a leaping animal falls back in: 20–60
## soft droplets in the bow spray's look (boat/fx/spray.gd's lit soft material), thrown up and
## falling back. A blow (#27: shaped per species, BLOW_SHAPES): a dense bright core
## column and slower, larger mist that hangs and drifts downwind (humpback: a bushy column 3-5 m
## high widening at the top; orca: a small short puff). White, never blue: the blow material
## glows a little (BLOW_EMISSION) so its shaded side stays grey, not sky-blue, and a share of
## the puffs is a darker grey for form. Small pools of one-shot GPUParticles3D (a core and a
## mist emitter per blow), top level in world space; each plays its sound cue.

const SPLASH_POOL: int = 8  # a bait ball (#17) keeps several going
const BLOW_POOL: int = 3
const SPLASH_MAX: int = 60
const SPLASH_MIN: int = 20
const SPLASH_LIFE_S: float = 1.2
const SPLASH_SPEED_MPS := Vector2(2.0, 5.0)
const SPLASH_SIZE_M := Vector2(0.15, 0.45)
const SPLASH_RADIUS_M: float = 0.8
const SPLASH_COLOR := Color(0.9, 0.95, 1.0, 0.85)
const BLOW_COLOR := Color(1.0, 1.0, 1.0, 0.95)
const BLOW_SHADE: float = 0.78  # the darkest puffs' grey (the column's shaded side)
const BLOW_EMISSION: float = 0.5  # self-lit share: white against water, grey against the sky
const BLOW_WIND_CARRY: float = 0.6  # the plume drifts at this share of the wind
const BLOW_MAX: int = 150  # particles per blow, core and mist
const BLOW_GROW_MAX: float = 4.0
const BLOW_CORE_EXPLOSIVENESS: float = 0.75
## Blow shapes per species: core and mist particle counts, speeds (m/s), damping (m/s^2), sizes
## (m), growth over the life, lives (s), spread (deg); base_m moves the emitter from the given
## blowhole point (m, up). A spread of speeds fills the column from the base: each particle
## stops at speed^2 / (2 damping), the core's fastest at about
## speed^2 / (2 damping) (blow_rise_m); the mist's light damping lets the wind carry it off as it
## hangs. The core is let out over a quarter of its life (BLOW_CORE_EXPLOSIVENESS).
const BLOW_SHAPES: Dictionary = {
	&"humpback":
	{
		"base_m": -0.5,
		"core": 80,
		"core_speed": Vector2(3.0, 9.4),
		"core_damping": 9.0,
		"core_size": Vector2(0.3, 0.6),
		"core_grow": 2.2,
		"core_life": 2.2,
		"core_spread": 6.0,
		"mist": 60,
		"mist_speed": Vector2(1.5, 3.2),
		"mist_damping": 1.2,
		"mist_size": Vector2(0.6, 1.1),
		"mist_grow": 2.6,
		"mist_life": 5.0,
		"mist_spread": 12.0,
	},
	&"orca":
	{
		"base_m": -0.6,
		"core": 45,
		"core_speed": Vector2(1.5, 5.2),
		"core_damping": 7.0,
		"core_size": Vector2(0.16, 0.34),
		"core_grow": 1.8,
		"core_life": 1.6,
		"core_spread": 7.0,
		"mist": 14,
		"mist_speed": Vector2(1.2, 2.0),
		"mist_damping": 1.2,
		"mist_size": Vector2(0.35, 0.7),
		"mist_grow": 2.0,
		"mist_life": 2.5,
		"mist_spread": 25.0,
	},
}
const SPLASH_CUE: StringName = &"marine_splash"
const BLOW_CUE: StringName = &"whale_blow"

var splash_count: int = 0
var blow_count: int = 0
var sounds: bool = true

var _splashes: Array[GPUParticles3D] = []
var _blows: Array[GPUParticles3D] = []  # the cores
var _mists: Array[GPUParticles3D] = []
var _next_splash: int = 0
var _next_blow: int = 0


func _ready() -> void:
	top_level = true
	for i: int in SPLASH_POOL:
		_splashes.append(_make(SPLASH_MAX, SPLASH_LIFE_S, _splash_material(), SPLASH_SIZE_M.y))
	var hb: Dictionary = BLOW_SHAPES[&"humpback"]
	for i: int in BLOW_POOL:
		_blows.append(_make(hb["core"], hb["core_life"], _blow_material(), 1.0, true))
		_mists.append(_make(hb["mist"], hb["mist_life"], _blow_material(), 1.0, true))


func _process(_delta: float) -> void:
	# A paused game holds the particles still (the quality loop's z-fighting check compares
	# two frames).
	var s: float = 0.0 if Clock.paused else 1.0
	for e: GPUParticles3D in _splashes + _blows + _mists:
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


## A whale's blow at p (the blowhole, just above the surface), drifting with `wind` (m/s, x z),
## shaped for the species (BLOW_SHAPES; others blow as a humpback).
func blow(p: Vector3, wind: Vector2, species: StringName = &"humpback") -> void:
	blow_count += 1
	if sounds:
		Cues.play(BLOW_CUE, p)
	if _blows.is_empty():
		return
	var sh: Dictionary = shape(species)
	var drift := Vector3(wind.x, 0.0, wind.y) * BLOW_WIND_CARRY
	for part: String in ["core", "mist"]:
		var e: GPUParticles3D = (_blows if part == "core" else _mists)[_next_blow]
		e.global_position = p + Vector3.UP * float(sh["base_m"])
		e.lifetime = sh[part + "_life"]
		e.explosiveness = BLOW_CORE_EXPLOSIVENESS if part == "core" else 0.9
		e.amount_ratio = float(sh[part]) / float(e.amount)
		var pm := e.process_material as ParticleProcessMaterial
		var speed: Vector2 = sh[part + "_speed"]
		pm.initial_velocity_min = speed.x
		pm.initial_velocity_max = speed.y
		pm.damping_min = sh[part + "_damping"]
		pm.damping_max = sh[part + "_damping"]
		pm.spread = sh[part + "_spread"]
		var size: Vector2 = sh[part + "_size"]
		pm.scale_min = size.x
		pm.scale_max = size.y
		(pm.scale_curve as CurveTexture).curve.set_point_value(1, sh[part + "_grow"])
		pm.gravity = drift
		_tint(e)
		e.restart()
	_next_blow = (_next_blow + 1) % _blows.size()


## The blow shape of a species (the humpback's for any without one).
static func shape(species: StringName) -> Dictionary:
	return BLOW_SHAPES.get(species, BLOW_SHAPES[&"humpback"])


## Particles one blow of the species uses (core and mist).
static func blow_particles(species: StringName) -> int:
	var sh: Dictionary = shape(species)
	return int(sh["core"]) + int(sh["mist"])


## Height (m) the species' blow core rises to (its fastest particles, against the damping).
static func blow_rise_m(species: StringName) -> float:
	var sh: Dictionary = shape(species)
	var v: float = (sh["core_speed"] as Vector2).y
	return v * v / (2.0 * float(sh["core_damping"]))


## White by day, a faint grey at night (as the bow spray, #98; the blows' glow too).
func _tint(e: GPUParticles3D) -> void:
	var t: float = WakeTrail.night_tint()
	var mat := (e.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	mat.albedo_color = Color(t, t, t)
	if mat.emission_enabled:
		mat.emission = Color(t, t, t) * BLOW_EMISSION


func _make(
	amount: int, life: float, pm: ParticleProcessMaterial, size: float, glow: bool = false
) -> GPUParticles3D:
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
	if glow:
		mat.emission_enabled = true
		mat.emission = Color(1.0, 1.0, 1.0) * BLOW_EMISSION
	quad.material = mat
	e.draw_pass_1 = quad
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-15.0, -5.0, -15.0), Vector3(30.0, 20.0, 30.0))
	if glow:  # the blows' mist drifts far
		e.visibility_aabb = AABB(Vector3(-40.0, -5.0, -40.0), Vector3(80.0, 20.0, 80.0))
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


## A blow emitter's material: sizes in metres on a 1 m quad (blow() sets the shape), white with
## a share of darker grey puffs.
func _blow_material() -> ParticleProcessMaterial:
	var hb: Dictionary = BLOW_SHAPES[&"humpback"]
	var size: Vector2 = hb["core_size"]
	var pm := _base(Vector2(size.x, 1.0), hb["core_grow"], BLOW_COLOR)
	pm.scale_min = size.x
	pm.scale_max = size.y
	pm.direction = Vector3.UP
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.3
	var shades := Gradient.new()
	shades.set_color(0, Color(BLOW_SHADE, BLOW_SHADE, BLOW_SHADE))
	shades.set_color(1, Color(1.0, 1.0, 1.0))
	var shades_tex := GradientTexture1D.new()
	shades_tex.gradient = shades
	pm.color_initial_ramp = shades_tex
	(pm.scale_curve as CurveTexture).curve.max_value = BLOW_GROW_MAX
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
