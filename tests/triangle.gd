class_name TriangleCourse
extends Node
## The triangle course (#44). With `-- --ci`: runs all four conditions headless, prints a
## summary line each and exits with 0 (all passed) or 1; `-- --ci --condition=NN` runs only that
## condition (#105, one process per condition in tools/check.sh), with no save/load replay
## (#130). Without: the 12 kn condition (or `-- --condition=18`) at normal speed with the HUD and
## camera, marks drawn as yellow buoys and a dotted course line; auto-sail is on, P / L3 takes the
## boat by hand.

const CONDITIONS: Array[String] = ["06", "12", "18", "23"]
const SCENARIO_PATH: String = "res://tests/quality/scenarios/triangle_%s.tres"
const BUOY_H_M: float = 1.2
const BUOY_R_M: float = 0.35
const BUOY_CONE_M: float = 0.4
const DOT_STEP_M: float = 25.0
const DOT_SIZE_M: float = 0.5
const BUOY_COLOR := Color(1.0, 0.85, 0.1)

## Set by the F2 debug menu (#92) before changing to this scene; kept for Reload world.
## A --condition= argument wins over it.
static var next_condition: String = ""

var _buoys: Array[Node3D] = []


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var condition: String = next_condition if next_condition != "" else "12"
	var condition_arg: String = ""
	for a: String in args:
		if a.begins_with("--condition="):
			condition_arg = a.get_slice("=", 1).pad_zeros(2)
			condition = condition_arg
	if args.has("--ci"):
		var conditions: Array[String] = CONDITIONS
		if condition_arg != "":
			conditions = [condition_arg]
		_run_ci.call_deferred(conditions)
	else:
		_run_windowed(condition)


func _run_ci(conditions: Array[String]) -> void:
	var ok: bool = true
	for c: String in conditions:
		var sc := load(SCENARIO_PATH % c) as Scenario
		if sc == null:
			print("  FAIL triangle_%s: no scenario file" % c)
			ok = false
			continue
		var run := TriangleRun.new(sc)
		# #130: no save/load replay in the check; test_snapshot and test_save_game cover it.
		run.save_load = false
		var passed: bool = run.run(self)
		print(run.summary_line())
		for reason: String in run.failures:
			print("  FAIL %s: %s" % [sc.id, reason])
		if not passed and sc.known_issue != "":
			print("  KNOWN ISSUE %s (not gating): %s" % [sc.id, sc.known_issue])
			continue
		if passed and sc.known_issue != "":
			print("  NOTE %s passes now: clear its known_issue" % sc.id)
		ok = ok and passed
	print("TRIANGLE PASSED" if ok else "TRIANGLE FAILED")
	get_tree().quit(0 if ok else 1)


func _run_windowed(condition: String) -> void:
	var sc := load(SCENARIO_PATH % condition) as Scenario
	if sc == null:
		push_error("No scenario for condition %s" % condition)
		sc = load(SCENARIO_PATH % "12") as Scenario
	var run := TriangleRun.new(sc)
	var marks: Array[Vector2] = run.marks()
	TriangleRun.setup_world(self, sc, marks)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = BUOY_COLOR
	for m: Vector2 in marks:
		var b: Node3D = _buoy(mat)
		b.position = Vector3(m.x, 0.0, m.y)
		_buoys.append(b)
	_add_course_line(marks, mat)


func _process(_delta: float) -> void:
	for b: Node3D in _buoys:
		b.position.y = Waves.height(Vector2(b.position.x, b.position.z))


func _exit_tree() -> void:
	Seabed.depth_override = Callable()


## Low-poly yellow buoy: a cylinder with a cone on top, 1.2 m tall above the water.
func _buoy(mat: Material) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var body_h: float = BUOY_H_M - BUOY_CONE_M
	var cyl := CylinderMesh.new()
	cyl.top_radius = BUOY_R_M
	cyl.bottom_radius = BUOY_R_M
	cyl.height = body_h + 0.4
	cyl.radial_segments = 8
	cyl.rings = 1
	var body := MeshInstance3D.new()
	body.mesh = cyl
	body.material_override = mat
	body.position.y = (body_h - 0.4) * 0.5
	root.add_child(body)
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.0
	cone_mesh.bottom_radius = BUOY_R_M
	cone_mesh.height = BUOY_CONE_M
	cone_mesh.radial_segments = 8
	cone_mesh.rings = 1
	var cone := MeshInstance3D.new()
	cone.mesh = cone_mesh
	cone.material_override = mat
	cone.position.y = body_h + BUOY_CONE_M * 0.5
	root.add_child(cone)
	return root


## Dotted line M1 -> M2 -> M3 -> M1 just above mean sea level.
func _add_course_line(marks: Array[Vector2], mat: Material) -> void:
	var dot := BoxMesh.new()
	dot.size = Vector3(DOT_SIZE_M, 0.1, DOT_SIZE_M)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = dot
	var points: Array[Vector2] = []
	for i in marks.size():
		var a: Vector2 = marks[i]
		var b: Vector2 = marks[(i + 1) % marks.size()]
		var n: int = floori(a.distance_to(b) / DOT_STEP_M)
		for k in range(1, n):
			points.append(a.lerp(b, float(k) / float(n)))
	mm.instance_count = points.size()
	for i in points.size():
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(points[i].x, 0.3, points[i].y)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)
