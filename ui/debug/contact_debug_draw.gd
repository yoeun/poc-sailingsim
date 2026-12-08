class_name ContactDebugDraw
extends MeshInstance3D
## F3 (ticket 65): the hull contact shapes near the boat and the boat's contact outline, drawn
## as yellow lines just above the water. Debug builds only (DebugRoot creates it).

const COLOR := Color(1.0, 0.9, 0.1)
const RANGE_M: float = 150.0  # shapes within this of the boat are drawn
const LIFT_M: float = 0.15  # above the still water, so the lines clear the wave surface
const CIRCLE_SEGS: int = 12

var hull: HullContact
var physics: BoatPhysics

var _im := ImmediateMesh.new()


func _ready() -> void:
	mesh = _im
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = COLOR
	mat.no_depth_test = true
	material_override = mat
	visible = false


func _process(_delta: float) -> void:
	_im.clear_surfaces()
	if not visible or physics == null:
		return
	var y: float = Waves.tide_m + LIFT_M
	var r := Vector2(RANGE_M, RANGE_M)
	var shapes: Array[ContactShape] = ContactWorld.query(Rect2(physics.pos - r, r * 2.0))
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	for sh: ContactShape in shapes:
		if sh.kind == ContactShape.Kind.CIRCLE:
			var ring := PackedVector2Array()
			for i: int in CIRCLE_SEGS:
				var a: float = TAU * float(i) / float(CIRCLE_SEGS)
				ring.append(sh.center + Vector2(cos(a), sin(a)) * sh.radius)
			_loop(ring, y)
		else:
			_loop(sh.corners(), y)
	if hull != null:
		_loop(hull.world_outline(), y)
	_im.surface_add_vertex(Vector3.ZERO)  # an empty line list is not a valid surface
	_im.surface_add_vertex(Vector3.ZERO)
	_im.surface_end()


func _loop(pts: PackedVector2Array, y: float) -> void:
	for i: int in pts.size():
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		_im.surface_add_vertex(Vector3(a.x, y, a.y))
		_im.surface_add_vertex(Vector3(b.x, y, b.y))
