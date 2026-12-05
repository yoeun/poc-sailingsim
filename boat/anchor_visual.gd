class_name AnchorVisual
extends Node3D
## Anchor visuals: the rode as a sagging line from the bow roller to the anchor, a small
## low-poly anchor on the bottom, an orange buoy with its trip line above it, and while SET a
## black anchor ball in the foretriangle by day and a white all-round masthead light by night.
## Child of PlayerBoat, so its local space is the boat's (starboard +X, up +Y, forward -Z);
## the rode, anchor and buoy live in a top-level child in world space.

const ROPE_POINTS: int = 20
const ROPE_COLOR := Color(0.55, 0.5, 0.4)
const TRIP_COLOR := Color(0.9, 0.9, 0.85)
const ANCHOR_COLOR := Color(0.25, 0.25, 0.27)
const BUOY_COLOR := Color(1.0, 0.45, 0.05)
const BUOY_RADIUS_M: float = 0.22
const BALL_COLOR := Color(0.03, 0.03, 0.03)
const BALL_RADIUS_M: float = 0.3
const BALL_POS := Vector3(0.0, 4.0, -3.0)  # in the foretriangle, 4 m up
const LIGHT_POS := Vector3(0.0, HullMesh.MAST_TOP_Y + 0.1, HullMesh.MAST_Z)
const LIGHT_RANGE_M: float = 25.0
const NIGHT_FROM_H: float = 18.0  # until ticket 14 provides the sun elevation
const NIGHT_TO_H: float = 6.0
const SEABED_CLEAR_M: float = 0.05

var anchor: Anchor

var _world: Node3D
var _lines: MeshInstance3D
var _imesh: ImmediateMesh
var _anchor_node: Node3D
var _buoy: MeshInstance3D
var _ball: MeshInstance3D
var _light: Node3D


func _ready() -> void:
	_world = Node3D.new()
	_world.name = "AnchorWorld"
	_world.top_level = true
	add_child(_world)
	_imesh = ImmediateMesh.new()
	_lines = MeshInstance3D.new()
	_lines.mesh = _imesh
	_lines.material_override = _material(Color.WHITE, true)
	_world.add_child(_lines)
	_anchor_node = _make_anchor()
	_world.add_child(_anchor_node)
	var buoy_mesh := SphereMesh.new()
	buoy_mesh.radius = BUOY_RADIUS_M
	buoy_mesh.height = BUOY_RADIUS_M * 2.0
	buoy_mesh.radial_segments = 8
	buoy_mesh.rings = 4
	_buoy = MeshInstance3D.new()
	_buoy.mesh = buoy_mesh
	_buoy.material_override = _material(BUOY_COLOR, false)
	_world.add_child(_buoy)
	var ball_mesh := SphereMesh.new()
	ball_mesh.radius = BALL_RADIUS_M
	ball_mesh.height = BALL_RADIUS_M * 2.0
	ball_mesh.radial_segments = 8
	ball_mesh.rings = 4
	_ball = MeshInstance3D.new()
	_ball.mesh = ball_mesh
	_ball.material_override = _material(BALL_COLOR, false)
	_ball.position = BALL_POS
	add_child(_ball)
	_light = _make_light()
	add_child(_light)
	refresh()


func _process(_delta: float) -> void:
	refresh()


func buoy_visible() -> bool:
	return _buoy != null and _buoy.visible


## Updates every part from the anchor state.
func refresh() -> void:
	if _world == null:
		return
	var down: bool = anchor != null and anchor.state != Anchor.State.UP
	_world.visible = down
	_buoy.visible = down
	var set_now: bool = down and anchor.state == Anchor.State.SET
	var night: bool = _is_night()
	_ball.visible = set_now and not night
	_light.visible = set_now and night
	_imesh.clear_surfaces()
	if not down:
		return
	var depth: float = anchor.depth_at_anchor()
	var cfg: AnchorConfig = anchor.cfg
	var bow: Vector3 = global_transform * Vector3(0.0, cfg.bow_height_m, -cfg.bow_x_m)
	var a: Vector3 = Vector3(anchor.anchor_pos.x, -depth, anchor.anchor_pos.y)
	if anchor.is_broken_out():
		# Coming up under the bow: the anchor hangs on what rode is left.
		a = bow + Vector3(0.0, -maxf(anchor.rode_out, 0.3), 0.0)
	_anchor_node.position = a
	var flat := Vector3(bow.x - a.x, 0.0, bow.z - a.z)
	if flat.length_squared() > 1e-6:
		_anchor_node.rotation = Vector3(0.0, atan2(-flat.x, -flat.z), 0.0)
	var surface: float = Waves.height(anchor.anchor_pos)
	_buoy.position = Vector3(anchor.anchor_pos.x, surface, anchor.anchor_pos.y)
	_draw_rode(bow, a, depth)
	_imesh.surface_begin(Mesh.PRIMITIVE_LINES)
	_imesh.surface_set_color(TRIP_COLOR)
	_imesh.surface_add_vertex(_buoy.position)
	_imesh.surface_set_color(TRIP_COLOR)
	_imesh.surface_add_vertex(a)
	_imesh.surface_end()


## A quadratic curve from the bow to the anchor that sags with the slack and lies on the
## bottom when there is plenty of it; straight when taut.
func _draw_rode(bow: Vector3, a: Vector3, depth: float) -> void:
	var dh: float = Vector2(bow.x - a.x, bow.z - a.z).length()
	var span: float = bow.distance_to(a)
	var slack: float = maxf(anchor.rode_out - span, 0.0)
	var k: float = clampf(slack / maxf(bow.y - a.y, 1.0), 0.0, 1.0)
	var mid: Vector3 = (bow + a) * 0.5
	var sag: Vector3 = Vector3(lerpf(bow.x, a.x, 0.25), a.y - dh * 0.25, lerpf(bow.z, a.z, 0.25))
	var ctrl: Vector3 = mid.lerp(sag, k)
	var floor_y: float = -depth + SEABED_CLEAR_M
	_imesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in ROPE_POINTS + 1:
		var t: float = float(i) / float(ROPE_POINTS)
		var p: Vector3 = bow.lerp(ctrl, t).lerp(ctrl.lerp(a, t), t)
		if not anchor.is_broken_out():
			p.y = maxf(p.y, floor_y)
		_imesh.surface_set_color(ROPE_COLOR)
		_imesh.surface_add_vertex(p)
	_imesh.surface_end()


func _is_night() -> bool:
	var h: float = Clock.time_of_day()
	return h >= NIGHT_FROM_H or h < NIGHT_TO_H


func _make_anchor() -> Node3D:
	var root := Node3D.new()
	root.name = "AnchorMesh"
	var mat: StandardMaterial3D = _material(ANCHOR_COLOR, false)
	var shank := BoxMesh.new()
	shank.size = Vector3(0.08, 0.08, 1.0)
	var s := MeshInstance3D.new()
	s.mesh = shank
	s.material_override = mat
	s.position = Vector3(0.0, 0.1, 0.0)
	root.add_child(s)
	var fluke := PrismMesh.new()
	fluke.size = Vector3(0.6, 0.35, 0.08)
	var f := MeshInstance3D.new()
	f.mesh = fluke
	f.material_override = mat
	f.position = Vector3(0.0, 0.15, 0.5)
	f.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	root.add_child(f)
	return root


func _make_light() -> Node3D:
	var root := Node3D.new()
	root.name = "AnchorLight"
	root.position = LIGHT_POS
	var bulb := SphereMesh.new()
	bulb.radius = 0.08
	bulb.height = 0.16
	bulb.radial_segments = 6
	bulb.rings = 3
	var m := MeshInstance3D.new()
	m.mesh = bulb
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.WHITE
	mat.emission_enabled = true
	mat.emission = Color.WHITE
	m.material_override = mat
	root.add_child(m)
	var lamp := OmniLight3D.new()
	lamp.omni_range = LIGHT_RANGE_M
	lamp.light_color = Color.WHITE
	root.add_child(lamp)
	return root


func _material(color: Color, vertex_color: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if vertex_color:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
	else:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	return mat
