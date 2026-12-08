class_name ReplayView
extends Node3D
## The failed lesson's replay (ticket 57): the last 10 s of the ReplayBuffer seen from straight
## above (a camera 70 m up, north up, 38 m west of the boat's position at the moment of failure so the
## boat shows right of the centred card), the real
## boat model moved kinematically through the recorded poses and a marker for every other object
## the buffer holds (dummy, AI boats, marks). Plays at 1x and loops with a 1 s hold on the last
## frame. The World stays paused; only these visuals move. Freed with the runner.

const HEIGHT_M: float = 70.0
## The camera sits this far west of the boat, so the boat plays right of the centred results
## card (screen right is east in the north-up view).
const SIDE_M: float = 38.0
const HOLD_S: float = 1.0
const MARKER_R: float = 1.2
const MARKER_COLOR := Color("#ff9f43")

var buffer: ReplayBuffer
var world: Node
var camera: Camera3D
var t: float = 0.0

var _markers: Array[MeshInstance3D] = []
var _prev_camera: Camera3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	camera = Camera3D.new()
	camera.name = "ReplayCamera"
	camera.fov = 60.0
	camera.far = 2000.0
	add_child(camera)
	var last: Dictionary = buffer.frames[-1] if not buffer.is_empty() else {}
	var at: Vector2 = last.get("pos", Vector2.ZERO)
	var cx: float = at.x - SIDE_M
	camera.global_transform = Transform3D(Basis.IDENTITY, Vector3(cx, HEIGHT_M, at.y))
	camera.look_at(Vector3(cx, 0.0, at.y), Vector3(0.0, 0.0, -1.0))
	_prev_camera = get_viewport().get_camera_3d() if is_inside_tree() else null
	camera.make_current()
	_show(0.0)


func _exit_tree() -> void:
	if _prev_camera != null and is_instance_valid(_prev_camera):
		_prev_camera.make_current()


## 0..1 through the replay (the results card's bar).
func progress() -> float:
	var span: float = buffer.span() if buffer != null else 0.0
	return clampf(t / span, 0.0, 1.0) if span > 0.0 else 1.0


func _process(delta: float) -> void:
	if buffer == null or buffer.is_empty():
		return
	t += delta
	var span: float = buffer.span()
	if t > span + HOLD_S:
		t = 0.0
	_show(minf(t, span))


func _show(s: float) -> void:
	var f: Dictionary = buffer.sample(s)
	if f.is_empty():
		return
	var b := world.call(&"boat") as PlayerBoat if world != null else null
	if b != null:
		b.show_pose(f["pos"], f["heading"], f["heel"], f["boom"], f["jib"])
	var others: Array = f.get("others", [])
	while _markers.size() < others.size():
		_markers.append(_make_marker())
	for i: int in _markers.size():
		var m: MeshInstance3D = _markers[i]
		m.visible = i < others.size()
		if m.visible:
			var o: Dictionary = others[i]
			var p: Vector2 = o["pos"]
			m.position = Vector3(p.x, 0.5, p.y)
			m.rotation.y = -float(o.get("heading", 0.0))


func _make_marker() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = MARKER_R
	mesh.bottom_radius = MARKER_R
	mesh.height = 1.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = MARKER_COLOR
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	m.mesh = mesh
	add_child(m)
	return m
