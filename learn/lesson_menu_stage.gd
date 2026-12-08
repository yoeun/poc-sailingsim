class_name LessonMenuStage
extends Node3D
## The light stage for menu-only lessons (ticket 57; K1's quiz images, K9 and C15): an empty 3D
## stage with the boat model on a stand, a camera and the lesson's LessonRunner (brief, quiz
## through ticket 63's QuizHost, results). Ticket 63 fills its content. No sailing World: the
## runner's boat checks find no boat and the common rules only keep the time limit.

const CAMERA_POS := Vector3(9.0, 4.0, 9.0)

var runner: LessonRunner


func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0e2333")
	e.ambient_light_color = Color(0.7, 0.75, 0.8)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	add_child(sun)
	var boat := Node3D.new()
	boat.name = "BoatModel"
	boat.position = Vector3(0.0, 1.0, 0.0)
	add_child(boat)
	HullMesh.build(boat)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = CAMERA_POS
	cam.look_at(Vector3(0.0, 3.0, 0.0))
	cam.make_current()
	var l: LessonData = LearnProgress.lesson(Game.pending_lesson)
	if l == null:
		return
	runner = LessonRunner.new()
	runner.name = "LessonRunner"
	add_child(runner)
	runner.begin(l)


func _physics_process(delta: float) -> void:
	if Clock.paused or runner == null:
		return
	Clock.advance(delta)
	runner.tick(delta)
