class_name MotorFx
extends Node3D
## Engine effects: an exhaust puff at the transom every 0.6 s while running, and prop wash
## foam spreading 8 m behind the stern while |throttle| > 0.3. Child of PlayerBoat, so its
## local space is the boat's: starboard +X, up +Y, forward -Z.

const PUFF_EVERY_S: float = 0.6
const PUFF_SIZE_M: float = 0.3
const PUFF_RISE_M: float = 0.5
const PUFF_LIFE_S: float = 1.5
const EXHAUST_X: float = -4.8  # boat frame, + forward
const EXHAUST_Y: float = 0.4
const EXHAUST_PORT_M: float = 0.6
const FOAM_THROTTLE: float = 0.3
const FOAM_LENGTH_M: float = 8.0
const FOAM_LIFE_S: float = 2.5
const FOAM_X: float = -4.2
const FOAM_AMOUNT: int = 60
const FOAM_SIZE_M: float = 0.9
const PUFF_COLOR := Color(0.45, 0.45, 0.47, 0.6)
const FOAM_COLOR := Color(0.96, 0.97, 0.98, 0.85)

var motor: Motor

var _exhaust: CPUParticles3D
var _foam: CPUParticles3D


func _ready() -> void:
	_exhaust = _make_exhaust()
	add_child(_exhaust)
	_foam = _make_foam()
	add_child(_foam)


func _process(_delta: float) -> void:
	var running: bool = motor != null and motor.state == Motor.State.RUNNING
	_exhaust.emitting = running
	_foam.emitting = running and absf(motor.throttle) > FOAM_THROTTLE
	if _foam.emitting:
		update_tint()


## Prop wash brightness for the light now (WakeTrail.night_tint).
func update_tint() -> void:
	var t: float = WakeTrail.night_tint()
	((_foam.mesh as QuadMesh).material as StandardMaterial3D).albedo_color = Color(t, t, t)


func _make_exhaust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Exhaust"
	p.position = Vector3(-EXHAUST_PORT_M, EXHAUST_Y, -EXHAUST_X)
	p.emitting = false
	p.lifetime = PUFF_LIFE_S
	p.amount = ceili(PUFF_LIFE_S / PUFF_EVERY_S)  # one new puff every PUFF_EVERY_S
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 0.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = PUFF_RISE_M / PUFF_LIFE_S
	p.initial_velocity_max = PUFF_RISE_M / PUFF_LIFE_S
	var mesh := SphereMesh.new()  # low poly
	mesh.radius = PUFF_SIZE_M * 0.5
	mesh.height = PUFF_SIZE_M
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.material = _material()
	p.mesh = mesh
	p.color_ramp = _fade(PUFF_COLOR)
	return p


func _make_foam() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "PropWash"
	p.position = Vector3(0.0, 0.05, -FOAM_X)
	p.emitting = false
	p.lifetime = FOAM_LIFE_S
	p.amount = FOAM_AMOUNT
	p.local_coords = true
	p.direction = Vector3(0.0, 0.0, 1.0)  # aft
	p.spread = 12.0
	p.flatness = 1.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = FOAM_LENGTH_M / FOAM_LIFE_S * 0.8
	p.initial_velocity_max = FOAM_LENGTH_M / FOAM_LIFE_S
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.angle_min = -180.0
	p.angle_max = 180.0
	var mesh := QuadMesh.new()
	mesh.size = Vector2(FOAM_SIZE_M, FOAM_SIZE_M)
	mesh.orientation = PlaneMesh.FACE_Y
	mesh.material = Spray.lit_soft_material()  # ticket 73: soft round foam, lit by the scene
	p.mesh = mesh
	p.color_ramp = _fade(FOAM_COLOR)
	return p


func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 1.0  # lit by the scene, so it dims at night (ticket 73)
	return m


func _fade(c: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, c)
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	return g
