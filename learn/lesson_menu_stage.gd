class_name LessonMenuStage
extends Node3D
## The stage for menu-only lessons (tickets 57 and 63; K1, K9, C15 and C13's quiz): a calm
## grey-blue studio with the display boat (PartTags.build_boat, the same model the K1 quiz
## pictures show) on a cradle, a camera orbiting it once every 20 s, a soft key light and fill.
## The lesson's LessonRunner (brief, quiz through QuizHost, results) and a pause menu (Retry,
## Brief, Quit lesson) run here. No sailing World: the runner's boat checks find no boat and the
## common rules only keep the time limit.

const ORBIT_S: float = 20.0
const ORBIT_R: float = 19.0
const ORBIT_Y: float = 6.5
const LOOK := Vector3(0.0, 5.0, 0.0)
const BOAT_Y: float = 2.1  # keel bulb clear of the floor on the cradle
const STUDIO := Color("#5d7282")
const FLOOR := Color("#4f6271")
const CRADLE := Color(0.22, 0.24, 0.27)
const PAUSE_SCENE := preload("res://ui/menus/pause_menu.tscn")

var runner: LessonRunner
var boat: Node3D
var camera: Camera3D
var orbit_t: float = 0.0  # real seconds (the orbit runs under the brief and the quiz)

var _pause: PauseMenu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = STUDIO
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.78, 0.82, 0.88)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = STUDIO
	e.fog_density = 0.004
	env.environment = e
	add_child(env)
	var key := DirectionalLight3D.new()
	key.name = "KeyLight"
	key.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	key.light_energy = 1.05
	key.shadow_enabled = true
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.name = "FillLight"
	fill.rotation_degrees = Vector3(-20.0, -140.0, 0.0)
	fill.light_energy = 0.35
	add_child(fill)
	_add_floor()
	boat = Node3D.new()
	boat.name = "BoatModel"
	boat.position = Vector3(0.0, BOAT_Y, 0.0)
	add_child(boat)
	PartTags.build_boat(boat)
	_add_cradle()
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 45.0
	add_child(camera)
	_place_camera()
	camera.make_current()
	_pause = PAUSE_SCENE.instantiate() as PauseMenu
	add_child(_pause)
	var l: LessonData = LearnProgress.lesson(Game.pending_lesson)
	if l == null:
		return
	runner = LessonRunner.new()
	runner.name = "LessonRunner"
	add_child(runner)
	runner.begin(l)


## LessonRunner finds the pause menu here (Retry, Brief, Quit lesson).
func pause_menu() -> PauseMenu:
	return _pause


func _add_floor() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(400.0, 400.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = FLOOR
	mat.roughness = 0.9
	var mi := MeshInstance3D.new()
	mi.name = "Floor"
	mi.mesh = plane
	mi.material_override = mat
	add_child(mi)


## Two padded cradle frames under the hull and a block under the keel.
func _add_cradle() -> void:
	var c := Node3D.new()
	c.name = "Cradle"
	add_child(c)
	for z: float in [-2.0, 1.6]:
		var d: Vector2 = PartTags.deck_at(z)
		for s: float in [-1.0, 1.0]:
			var post := BoxMesh.new()
			post.size = Vector3(0.14, BOAT_Y + 0.1, 0.14)
			c.add_child(HullMesh.flat(post, CRADLE, Vector3(s * d.x * 0.8, post.size.y * 0.5, z)))
		var beam := BoxMesh.new()
		beam.size = Vector3(d.x * 1.8, 0.14, 0.16)
		c.add_child(HullMesh.flat(beam, CRADLE, Vector3(0.0, 0.07, z)))
	var block := BoxMesh.new()
	block.size = Vector3(0.5, BOAT_Y - 1.7, 1.6)
	c.add_child(HullMesh.flat(block, CRADLE, Vector3(0.0, block.size.y * 0.5, 0.1)))


func _place_camera() -> void:
	var a: float = TAU * orbit_t / ORBIT_S + 0.8
	var eye := Vector3(sin(a) * ORBIT_R, ORBIT_Y, cos(a) * ORBIT_R)
	camera.look_at_from_position(eye, LOOK, Vector3.UP)


func _process(delta: float) -> void:
	orbit_t = fmod(orbit_t + delta, ORBIT_S)
	_place_camera()


func _physics_process(delta: float) -> void:
	if Clock.paused or runner == null:
		return
	Clock.advance(delta)
	runner.tick(delta)
