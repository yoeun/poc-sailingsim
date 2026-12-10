class_name MooringPennant
extends Node3D
## The pick-up float and pennant of a mooring ball in Learn (ticket 58): an 8 m white line from
## the ball to a small white float that drifts downwind of the ball on the surface (ball + 8 m
## along the surface current plus 3% of the wind, eased over about 5 s; it bobs on the waves).
## While a boat is moored to it (attach) the line runs from the ball to the bow cleat and the
## float hangs at the bow; drop lets the float drift back. ManualDocking ticks it.

const LENGTH_M: float = 8.0
const LINE_W: float = 0.05  # as the dock lines (BoatProps.LINE_W): 0.02 m did not show from the helm
const FLOAT_D: float = 0.25
const WIND_FACTOR: float = 0.03
const EASE_S: float = 5.0  # the float settles to 95% of a new spot in this time
const BALL_Y: float = 0.2  # the line leaves the ball this far above the water
const WHITE := Color(0.95, 0.95, 0.93)

var mark: MarkData
var float_pos: Vector2 = Vector2.ZERO  # world x, z
var attached: bool = false

var _dir: Vector2 = Vector2.ZERO  # last drift direction (unit)
var _line: MeshInstance3D
var _float: MeshInstance3D
var _bow_world: Vector3 = Vector3.ZERO


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = WHITE
	mat.roughness = 0.8
	_line = MeshInstance3D.new()
	_line.name = "Line"
	var box := BoxMesh.new()
	box.size = Vector3(LINE_W, LINE_W, 1.0)
	box.material = mat
	_line.mesh = box
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line)
	_float = MeshInstance3D.new()
	_float.name = "Float"
	var sph := SphereMesh.new()
	sph.radius = FLOAT_D * 0.5
	sph.height = FLOAT_D
	sph.radial_segments = 8
	sph.rings = 4
	sph.material = mat
	_float.mesh = sph
	_float.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_float)
	_dir = _drift_dir()
	float_pos = mark.position + _dir * LENGTH_M
	_place()


## The float's resting spot now: LENGTH_M from the ball along the drift.
func target() -> Vector2:
	return mark.position + _dir * LENGTH_M


func attach() -> void:
	attached = true


func drop() -> void:
	attached = false


func tick(dt: float, boat: PlayerBoat) -> void:
	var d: Vector2 = _drift_dir()
	if d != Vector2.ZERO:
		_dir = d
	if attached and boat != null:
		var p: BoatPhysics = boat.physics
		float_pos = p.pos + p.forward() * BoatTypes.of_physics(p).bow_point_x
		_bow_world = (
			boat.props.to_global(boat.props.bow_cleat())
			if boat.is_inside_tree()
			else (Vector3(float_pos.x, 1.0, float_pos.y))
		)
	else:
		float_pos = float_pos.lerp(target(), 1.0 - exp(-dt * 3.0 / EASE_S))
	_place()


## Unit vector of the surface current plus WIND_FACTOR of the wind (ZERO in a dead calm).
func _drift_dir() -> Vector2:
	var p: Vector2 = mark.position
	var v: Vector2 = Waves.current(p)
	if Wind.main != null:
		var sf: Vector2 = Wind.main.speed_from_at(p)
		v += DockPath.heading_vec(sf.y + PI) * sf.x * WIND_FACTOR
	return (
		v.normalized() if v.length() > 1e-4 else (_dir if _dir != Vector2.ZERO else Vector2.RIGHT)
	)


func _place() -> void:
	if _line == null:
		return
	var a := Vector3(mark.position.x, Waves.height(mark.position) + BALL_Y, mark.position.y)
	var b := Vector3(float_pos.x, Waves.height(float_pos), float_pos.y)
	if attached:
		b = _bow_world
		_float.position = b + Vector3.DOWN * 0.4
	else:
		_float.position = b
	var d: Vector3 = b - a
	var length: float = maxf(d.length(), 0.05)
	var up: Vector3 = Vector3.UP if absf(d.normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	_line.transform = Transform3D(
		Basis.looking_at(d, up).scaled_local(Vector3(1.0, 1.0, length)), (a + b) * 0.5
	)
