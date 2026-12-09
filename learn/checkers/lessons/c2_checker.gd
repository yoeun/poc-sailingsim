extends LessonChecker
## Lesson C2 Engine and leaving the slip (ticket 64): in order "Battery on" (already on: ticks at
## once, it stays to teach the order), "Gear in neutral" (the lever in neutral when the start is
## pressed), "Start the engine", "Cast off", "Back out of the slip" (going astern until the CoG
## is 15 m from the berth marker), "Reach the fairway" (within 30 m of the marina entrance
## point). Fail: a start tried in gear (BoatSystems' engine_started_in_gear).

const BACK_M: float = 15.0
const FAIRWAY_M: float = 30.0

var _berth: Vector2 = Vector2.INF
var _entrance: Vector2 = Vector2.INF


func _setup() -> void:
	add_step("LESSON_C2_STEP_BATTERY")
	add_step("LESSON_C2_STEP_NEUTRAL")
	add_step("LESSON_C2_STEP_START")
	add_step("LESSON_C2_STEP_CAST_OFF")
	add_step("LESSON_C2_STEP_BACK_OUT")
	add_step("LESSON_C2_STEP_FAIRWAY")


func _tick(_dt: float) -> void:
	var b: PlayerBoat = boat()
	if b == null:
		return
	if _berth == Vector2.INF:
		_berth = pos()
		_entrance = MarinaLessons.entrance_point(world, &"port_calder_visitor")
	if b.systems == null or b.systems.battery_on:
		complete_step(0)
	var m: Motor = b.motor
	if m.state == Motor.State.STARTING or m.state == Motor.State.RUNNING:
		complete_step(1)
	if m.state == Motor.State.RUNNING:
		complete_step(2)
	if current_step() == 4 and m.lever() < 0.0 and pos().distance_to(_berth) >= BACK_M:
		complete_step(4)
	if current_step() == 5 and pos().distance_to(_entrance) <= FAIRWAY_M:
		complete_step(5)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name == &"systems" and data.get("what") == &"engine_started_in_gear":
		fail_now("LESSON_C2_FAIL_IN_GEAR")
	elif name == &"cast_off":
		complete_step(3)
