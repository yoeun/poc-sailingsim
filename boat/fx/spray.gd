class_name Spray
extends GPUParticles3D
## Bow spray (spec section 23): a burst when the bow's vertical speed relative to the water
## surface exceeds SLAM_MPS (once per slam: it re-arms when the speed drops below), or every
## HEEL_EVERY_S while heel > HEEL_DEG in a sea with Hs > HS_M. Particles are emitted upward and
## forward and carried aft by the apparent wind (+ AW x WIND_CARRY), gravity 9.8. Particle
## count per graphics preset. Top level, world space. Child of PlayerBoat.

const SLAM_MPS: float = 1.5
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
const BOW_Z: float = -4.4  # boat local; Waves sampled here
const BOW_Y: float = 0.9
const DROP_SIZE_M := Vector2(0.06, 0.16)
const COLOR := Color(0.88, 0.94, 1.0, 0.85)  # white-blue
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
	_proc = ParticleProcessMaterial.new()
	_proc.gravity = Vector3(0.0, -GRAVITY, 0.0)
	_proc.spread = SPREAD_DEG
	_proc.lifetime_randomness = 1.0 - LIFE_S.x / LIFE_S.y
	_proc.scale_min = DROP_SIZE_M.x / DROP_SIZE_M.y
	_proc.scale_max = 1.0
	_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_proc.emission_sphere_radius = 0.4
	var ramp := Gradient.new()
	ramp.set_color(0, COLOR)
	ramp.set_color(1, Color(COLOR.r, COLOR.g, COLOR.b, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	_proc.color_ramp = ramp_tex
	process_material = _proc
	var quad := QuadMesh.new()
	quad.size = Vector2(DROP_SIZE_M.y, DROP_SIZE_M.y)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad.material = mat
	draw_pass_1 = quad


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
	return burst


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
	var rel: float = bow_relative_vz(physics, -BOW_Z)
	if tick(dt, rel, physics.heel, Waves.significant_height()):
		_fire()


func _fire() -> void:
	var xf: Transform3D = boat.global_transform
	global_position = xf * Vector3(0.0, BOW_Y, BOW_Z)
	var fwd: Vector3 = -xf.basis.z.normalized()
	var emit_dir: Vector3 = (Vector3.UP * EMIT_UP + fwd * EMIT_FORWARD).normalized()
	var speed: float = (EMIT_SPEED_MPS.x + EMIT_SPEED_MPS.y) * 0.5
	var bv: Vector2 = physics.world_velocity()
	var tw: Vector2 = Wind.main.velocity_at(physics.pos) if Wind.main != null else Vector2.ZERO
	var aw: Vector2 = tw - bv  # apparent wind (velocity of the air relative to the boat)
	var vel: Vector3 = (
		emit_dir * speed + Vector3(bv.x, 0.0, bv.y) + Vector3(aw.x, 0.0, aw.y) * WIND_CARRY
	)
	_proc.direction = vel.normalized()
	var k: float = vel.length() / speed
	_proc.initial_velocity_min = EMIT_SPEED_MPS.x * k
	_proc.initial_velocity_max = EMIT_SPEED_MPS.y * k
	restart()
