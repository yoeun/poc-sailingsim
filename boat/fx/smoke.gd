class_name FireSmoke
extends Node3D
## Fire smoke pouring from the companionway (ticket 61): soft grey puffs (camera-facing quads with
## a round, feathered texture) rising from the hatch and spreading, thicker and darker as
## `density` goes 0 → 1 (Emergencies: the fire's burning time over 60 s). boat/fx/smoke.tscn is
## this node; PlayerBoat's Emergencies adds it at the companionway. The puffs live in the boat's
## frame (local coordinates), so the column stays on the moving boat. A paused game holds them
## still: this node runs before its Particles child each frame and sets its speed (the quality
## loop's z-fighting check compares two frames).

const THIN := Color(0.85, 0.85, 0.85, 0.55)
const THICK := Color(0.45, 0.45, 0.47, 0.95)
const SCALE_THIN := Vector2(0.6, 1.1)  # scale_amount min, max (puff size, m)
const SCALE_THICK := Vector2(1.1, 2.2)
const SPEED_THIN := Vector2(0.5, 0.9)  # initial velocity min, max (m/s)
const SPEED_THICK := Vector2(0.9, 1.6)
const AMOUNT: int = 64
## Where it pours out (boat local: the companionway hatch at the aft end of the cabin top).
const HATCH := Vector3(0.0, 1.4, 0.95)
const RISE_MPS2: float = 0.35  # buoyancy
const DRIFT_PER_MPS: float = 0.08  # m/s² of drift per m/s of apparent wind (blown to leeward)
const DRIFT_MAX_MPS: float = 10.0
const LIFETIME_S: float = 4.5

var density: float = 0.0:
	set = set_density
var emitting: bool:
	get:
		return particles.emitting
	set(v):
		particles.emitting = v

var particles: CPUParticles3D


func _init() -> void:
	name = "FireSmoke"
	particles = CPUParticles3D.new()
	particles.name = "Particles"
	particles.local_coords = true
	particles.amount = AMOUNT
	particles.lifetime = LIFETIME_S
	particles.preprocess = 2.0
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 14.0
	particles.gravity = Vector3(0.0, RISE_MPS2, 0.0)
	particles.damping_min = 0.15
	particles.damping_max = 0.35
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	particles.emission_box_extents = Vector3(0.3, 0.05, 0.2)
	particles.angle_min = -180.0
	particles.angle_max = 180.0
	particles.angular_velocity_min = -15.0
	particles.angular_velocity_max = 15.0
	particles.mesh = _puff_mesh()
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.3))
	grow.add_point(Vector2(1.0, 1.0))
	particles.scale_amount_curve = grow
	# Over its life a puff fades in dark at the hatch, lightens as it spreads, then fades out.
	var fade := Gradient.new()
	fade.set_color(0, Color(0.45, 0.45, 0.45, 0.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.06, Color(0.5, 0.5, 0.5, 1.0))
	fade.add_point(0.55, Color(1.0, 1.0, 1.0, 0.7))
	particles.color_ramp = fade
	var tones := Gradient.new()  # each puff its own shade, so the column shows its puffs
	tones.set_color(0, Color(0.55, 0.55, 0.55, 1.0))
	tones.set_color(1, Color(1.0, 1.0, 1.0, 1.0))
	particles.color_initial_ramp = tones
	add_child(particles)
	set_density(0.0)


func _process(_delta: float) -> void:
	particles.speed_scale = 0.0 if Clock.paused else 1.0


## The apparent wind (awa signed, + from starboard; aws m/s) blows the column to leeward.
func set_wind(awa: float, aws: float) -> void:
	var blow := Vector3(-sin(awa), 0.0, cos(awa))  # boat local, toward where it blows
	var a: float = minf(aws, DRIFT_MAX_MPS) * DRIFT_PER_MPS
	particles.gravity = Vector3(0.0, RISE_MPS2, 0.0) + blow * a


func set_density(d: float) -> void:
	density = clampf(d, 0.0, 1.0)
	if particles == null:
		return
	particles.color = THIN.lerp(THICK, density)
	var s: Vector2 = SCALE_THIN.lerp(SCALE_THICK, density)
	particles.scale_amount_min = s.x
	particles.scale_amount_max = s.y
	var v: Vector2 = SPEED_THIN.lerp(SPEED_THICK, density)
	particles.initial_velocity_min = v.x
	particles.initial_velocity_max = v.y


## A 1 m camera-facing quad with a round, feathered puff (white; the particle colour tints it).
static func _puff_mesh() -> QuadMesh:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	g.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	g.add_point(0.5, Color(1.0, 1.0, 1.0, 0.85))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.material = mat
	return q
