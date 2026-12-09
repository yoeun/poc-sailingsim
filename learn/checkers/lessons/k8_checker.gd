extends LessonChecker
## Lesson K8 Leaving and returning (ticket 64): from a visitor slip, in order: start the engine
## (the battery on, in neutral: a start tried in gear fails as in C2), cast off, clear the slip
## (CoG 30 m from the berth marker), hoist the main, unfurl the jib (0.9 or more), round two
## practice marks spawned at params "mark1" and "mark2" (400 m and 800 m from pc_clear; rounding
## = within 30 m, then the bearing to the mark turned by more than 90 degrees), furl the jib
## (0.05 or less), drop the main, then secure at any dock or pick up any mooring.

const CLEAR_M: float = 30.0
const ROUND_M: float = 30.0
const ROUND_DEG: float = 90.0

var marks: Array[Vector2] = []
var _berth: Vector2 = Vector2.INF
var _spawned: bool = false
var _round_brg: float = NAN  # bearing to the mark when the boat came within 30 m


func _setup() -> void:
	add_step("LESSON_K8_STEP_START")
	add_step("LESSON_K8_STEP_CAST_OFF")
	add_step("LESSON_K8_STEP_CLEAR")
	add_step("LESSON_K8_STEP_HOIST")
	add_step("LESSON_K8_STEP_UNFURL")
	add_step("LESSON_K8_STEP_MARK", [1])
	add_step("LESSON_K8_STEP_MARK", [2])
	add_step("LESSON_K8_STEP_FURL")
	add_step("LESSON_K8_STEP_DROP")
	add_step("LESSON_K8_STEP_SECURE")
	for k: String in ["mark1", "mark2"]:
		marks.append(params.get(k, Vector2.ZERO) as Vector2)


func _tick(_dt: float) -> void:
	var b: PlayerBoat = boat()
	if b == null:
		return
	if not _spawned:
		_spawned = true
		_berth = pos()
		for i: int in marks.size():
			LessonMarks.spawn_practice(world, StringName("k8_mark_%d" % (i + 1)), marks[i])
	var p: BoatPhysics = b.physics
	match current_step():
		0:
			if b.motor.state == Motor.State.RUNNING:
				complete_step(0)
		2:
			if p.pos.distance_to(_berth) >= CLEAR_M:
				complete_step(2)
		3:
			if b.controls.main_state == BoatControls.MainState.UP:
				complete_step(3)
		4:
			if p.jib_furl >= 0.9:
				complete_step(4)
		5, 6:
			_round(current_step() - 5, p.pos)
		7:
			if p.jib_furl <= 0.05:
				complete_step(7)
		8:
			if b.controls.main_state == BoatControls.MainState.DOWN:
				complete_step(8)


func _round(i: int, at: Vector2) -> void:
	var m: Vector2 = marks[i]
	var d: Vector2 = m - at
	var brg: float = atan2(d.x, -d.y)
	if is_nan(_round_brg):
		if d.length() <= ROUND_M:
			_round_brg = brg
		return
	if absf(rad_to_deg(angle_difference(_round_brg, brg))) > ROUND_DEG:
		_round_brg = NAN
		complete_step(5 + i)


func _on_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"systems":
			if data.get("what") == &"engine_started_in_gear":
				fail_now("LESSON_C2_FAIL_IN_GEAR")
		&"cast_off":
			complete_step(1)
		&"secured":
			if current_step() == 9:
				complete_step(9)
