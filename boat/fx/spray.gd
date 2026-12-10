class_name Spray
extends GPUParticles3D
## Bow spray (spec section 23): a burst when the bow's vertical speed relative to the water
## surface exceeds SLAM_MPS (once per slam: it re-arms when the speed drops below), or every
## HEEL_EVERY_S while heel > HEEL_DEG in a sea with Hs > HS_M. Particles are emitted upward and
## forward and carried aft by the apparent wind (+ AW x WIND_CARRY), gravity 9.8. Particle
## count per graphics preset. Top level, world space. Child of PlayerBoat.

## Ticket 73: 1.5 (spec section 23) gave about 2 bursts in 30 s of a 20 kn beat in a 1.8 m sea
## (the bow's relative speed peaks near 1.7 m/s); 1.2 gives one every 2-3 s.
const SLAM_MPS: float = 1.2
const HEEL_DEG: float = 25.0
const HS_M: float = 1.0
const HEEL_EVERY_S: float = 1.5
const WIND_CARRY: float = 0.6
const GRAVITY: float = 9.8
const LIFE_S := Vector2(0.6, 1.2)
const EMIT_SPEED_MPS := Vector2(3.0, 6.0)
const EMIT_UP: float = 1.0  # emission direction (boat frame): up ...
const EMIT_FORWARD: float = 0.5  # ... and forward
const SPREAD_DEG: float = 25.0
const DROP_SIZE_M := Vector2(0.05, 0.2)  # soft round droplets (ticket 73: not specks)
const DROP_GROW: float = 1.8  # droplets spread into mist over their life
const COLOR := Color(0.88, 0.94, 1.0, 0.85)  # white-blue
const SHEETS: int = 10  # large, thin sheets of spray per burst (ticket 73)
const SHEET_SIZE_M := Vector2(0.6, 1.4)
const SHEET_GROW: float = 2.2
const SHEET_COLOR := Color(0.9, 0.95, 1.0, 0.4)
## Burst size by strength (ticket 73: spray scales with the sea): a slam at SLAM_MPS or a
## heel burst in an Hs of HS_M gives MIN_RATIO of the particles, a slam at FULL_SLAM_MPS or Hs
## FULL_HS_M all of them.
const MIN_RATIO: float = 0.35
const FULL_SLAM_MPS: float = 2.0
const FULL_HS_M: float = 2.5
## Particles per burst by graphics preset (ticket 52 stores "graphics/preset").
const COUNTS: Dictionary = {&"low": 40, &"medium": 80, &"high": 120, &"deck": 60}
const DEFAULT_PRESET: StringName = &"medium"

var physics: BoatPhysics
var boat: Node3D
var burst_count: int = 0

var _armed: bool = true
var _heel_timer: float = 0.0
var _last_time: float = NAN
var _proc: ParticleProcessMaterial
var _sheet: GPUParticles3D
var _sheet_proc: ParticleProcessMaterial
var _strength: float = 0.0  # 0..1, the last burst's


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	emitting = false
	one_shot = true
	explosiveness = 0.85
	local_coords = false
	lifetime = LIFE_S.y
	amount = particles_for_preset(
		StringName(str(Settings.get_value("graphics", "preset", String(DEFAULT_PRESET))))
	)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-20.0, -10.0, -20.0), Vector3(40.0, 20.0, 40.0))
	_proc = _process_material(DROP_SIZE_M, DROP_GROW, 0.4, COLOR)
	process_material = _proc
	draw_pass_1 = _soft_quad(DROP_SIZE_M.y)
	# Ticket 73: a few large, thin sheets of spray with the droplets, so a burst reads as
	# water thrown off the bow, not as specks.
	_sheet = GPUParticles3D.new()
	_sheet.name = "Sheets"
	_sheet.emitting = false
	_sheet.one_shot = true
	_sheet.explosiveness = 0.9
	_sheet.local_coords = false
	_sheet.lifetime = LIFE_S.y
	_sheet.amount = SHEETS
	_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sheet.visibility_aabb = visibility_aabb
	_sheet_proc = _process_material(SHEET_SIZE_M, SHEET_GROW, 0.6, SHEET_COLOR)
	_sheet.process_material = _sheet_proc
	_sheet.draw_pass_1 = _soft_quad(SHEET_SIZE_M.y)
	add_child(_sheet)


## Particle behaviour: sizes from size_m.x to size_m.y (random), growing x grow over the life
## (spray spreads into mist), fading out.
func _process_material(
	size_m: Vector2, grow: float, radius: float, col: Color
) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0.0, -GRAVITY, 0.0)
	pm.spread = SPREAD_DEG
	pm.lifetime_randomness = 1.0 - LIFE_S.x / LIFE_S.y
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
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = radius
	var ramp := Gradient.new()
	ramp.set_color(0, col)
	ramp.add_point(0.6, Color(col.r, col.g, col.b, col.a * 0.7))
	ramp.set_color(ramp.get_point_count() - 1, Color(col.r, col.g, col.b, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	return pm


## A billboard with a soft round dot texture, lit by the scene (sun, moon, ambient) and fogged,
## so the spray is white by day and a faint grey at night (ticket 73).
static func _soft_quad(size_m: float) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size_m, size_m)
	var mat := lit_soft_material()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	quad.material = mat
	return quad


## Soft, round, alpha-blended particle material lit by the scene and fogged (spray, prop wash,
## exhaust; ticket 73): vertex colour times a radial dot texture.
static func lit_soft_material() -> StandardMaterial3D:
	var dot := Gradient.new()
	dot.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	dot.add_point(0.45, Color(1.0, 1.0, 1.0, 0.75))
	dot.set_color(dot.get_point_count() - 1, Color(1.0, 1.0, 1.0, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = dot
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.disable_receive_shadows = true
	return mat


static func particles_for_preset(preset: StringName) -> int:
	return int(COUNTS.get(preset, COUNTS[DEFAULT_PRESET]))


## Decides whether a burst starts this frame. bow_rel_vz: bow vertical speed minus the water's
## (m/s); heel in radians; hs = significant wave height (m). Returns true on a burst.
func tick(dt: float, bow_rel_vz: float, heel: float, hs: float) -> bool:
	var slam: bool = absf(bow_rel_vz) > SLAM_MPS
	var burst: bool = false
	if slam and _armed:
		burst = true
	_armed = not slam
	if absf(heel) > deg_to_rad(HEEL_DEG) and hs > HS_M:
		_heel_timer -= dt
		if _heel_timer <= 0.0:
			burst = true
	else:
		_heel_timer = 0.0
	if burst:
		_heel_timer = HEEL_EVERY_S
		burst_count += 1
		_strength = burst_strength(bow_rel_vz, hs)
	return burst


## 0..1: how big a burst is, from the slam speed and the sea (ticket 73).
static func burst_strength(bow_rel_vz: float, hs: float) -> float:
	var by_slam: float = inverse_lerp(SLAM_MPS, FULL_SLAM_MPS, absf(bow_rel_vz))
	var by_sea: float = inverse_lerp(HS_M, FULL_HS_M, hs)
	return clampf(maxf(by_slam, by_sea), 0.0, 1.0)


## Vertical speed of the bow relative to the water surface under it, m/s.
static func bow_relative_vz(p: BoatPhysics, bow_x_m: float) -> float:
	var f := Vector2(sin(p.heading), -cos(p.heading))
	var bow: Vector2 = p.pos + f * bow_x_m
	var vz: float = p.vis_height_rate + bow_x_m * cos(p.vis_pitch) * p.vis_pitch_rate
	return vz - Waves.velocity(bow).y


func _process(_delta: float) -> void:
	if physics == null or boat == null or not physics.visuals:
		return
	var now: float = Clock.sim_time
	var dt: float = 0.0 if is_nan(_last_time) else now - _last_time
	_last_time = now
	if dt <= 0.0:
		return  # paused or restored
	var bt: BoatType = BoatTypes.of_physics(physics)  # ticket 86: the spray point per type
	var rel: float = bow_relative_vz(physics, -bt.spray_bow_z)
	if tick(dt, rel, physics.heel, Waves.significant_height()):
		_fire()


func _fire() -> void:
	var xf: Transform3D = boat.global_transform
	var bt: BoatType = BoatTypes.of_physics(physics)
	global_position = xf * Vector3(0.0, bt.spray_bow_y, bt.spray_bow_z)
	var fwd: Vector3 = -xf.basis.z.normalized()
	var emit_dir: Vector3 = (Vector3.UP * EMIT_UP + fwd * EMIT_FORWARD).normalized()
	var speed: float = (EMIT_SPEED_MPS.x + EMIT_SPEED_MPS.y) * 0.5
	var bv: Vector2 = physics.world_velocity()
	var tw: Vector2 = Wind.main.velocity_at(physics.pos) if Wind.main != null else Vector2.ZERO
	var aw: Vector2 = tw - bv  # apparent wind (velocity of the air relative to the boat)
	var vel: Vector3 = (
		emit_dir * speed + Vector3(bv.x, 0.0, bv.y) + Vector3(aw.x, 0.0, aw.y) * WIND_CARRY
	)
	var k: float = vel.length() / speed * lerpf(0.8, 1.2, _strength)
	var ratio: float = lerpf(MIN_RATIO, 1.0, _strength)
	for pm: ParticleProcessMaterial in [_proc, _sheet_proc]:
		pm.direction = vel.normalized()
		pm.initial_velocity_min = EMIT_SPEED_MPS.x * k
		pm.initial_velocity_max = EMIT_SPEED_MPS.y * k
	amount_ratio = ratio
	var t: float = WakeTrail.night_tint()
	for q: QuadMesh in [draw_pass_1, _sheet.draw_pass_1]:
		(q.material as StandardMaterial3D).albedo_color = Color(t, t, t)
	_sheet.amount_ratio = ratio
	restart()
	_sheet.restart()
