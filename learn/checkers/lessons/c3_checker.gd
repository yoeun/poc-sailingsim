extends LessonChecker
## Lesson C3 Piloting out (ticket 64): from the fuel dock out of Port Calder; the full chart opens
## once at Start. In order: "Leave the dock" (cast off and 20 m from the berth), "Every mark on
## its correct side to the safe-water buoy" (a ChannelChecker on the entrance channel, leaving:
## its first wrong side fails the lesson), "Reach the safe-water buoy" (within 50 m). A chart
## question (bank chart, one generated question per chart spot in params "spots") is asked at
## the first and second mark passed and at the safe-water buoy; 2 of the 3 must be right
## ("Chart questions: 1 of 3").

const CHANNEL: StringName = &"port_calder_entrance"
const CLEAR_M: float = 20.0
const BUOY_M: float = 50.0
const NEED_RIGHT: int = 2

var channel: ChannelChecker
var asked: int = 0
var answered: int = 0
var right: int = 0

var _berth: Vector2 = Vector2.INF
var _cast: bool = false
var _chart_done: bool = false
var _buoy: Vector2 = Vector2.INF
var _at_buoy: bool = false


func _setup() -> void:
	add_step("LESSON_C3_STEP_LEAVE")
	add_step("LESSON_C3_STEP_MARKS")
	add_step("LESSON_C3_STEP_BUOY")
	channel = ChannelChecker.new()
	channel.channel_id = CHANNEL
	channel.setup(world, {}, &"learn")
	channel.mark_passed.connect(_on_mark_passed)
	channel.channel_run.connect(func(_id: StringName) -> void: complete_step(1))
	channel.finished.connect(_on_channel_finished)
	var r: RegionData = Seabed.region
	if r != null:
		for m: MarkData in r.marks:
			if m.kind == MarkData.Kind.SAFE_WATER and String(m.id).begins_with("port_calder"):
				_buoy = m.position


func _tick(dt: float) -> void:
	if _berth == Vector2.INF:
		_berth = pos()
	if not _chart_done:
		_chart_done = true
		var fc: FullChart = world.get(&"full_chart") as FullChart if world != null else null
		if fc != null:
			fc.open()
	channel.tick(world, dt)
	if result != Result.RUNNING:
		return
	if _cast and pos().distance_to(_berth) >= CLEAR_M:
		complete_step(0)
	if not _at_buoy and _buoy != Vector2.INF and pos().distance_to(_buoy) <= BUOY_M:
		_at_buoy = true
		_ask()


func _on_event(name: StringName, data: Dictionary) -> void:
	channel.on_event(name, data)
	if name == &"cast_off":
		_cast = true


func _on_mark_passed(m: MarkData, _correct: bool) -> void:
	if m.channel_id == CHANNEL and asked < 2:
		_ask()


func _on_channel_finished(r: Result) -> void:
	if r == Result.FAILED:
		fail_now(channel.fail_reason, channel.fail_args)


func _ask() -> void:
	var spots: Array = params.get("spots", [])
	var spot: String = str(spots[asked % spots.size()]) if not spots.is_empty() else ""
	asked += 1
	quiz_requested.emit(&"chart", 1, 0, {"spot": StringName(spot)})


func on_quiz_result(correct: int, _total: int) -> void:
	answered += 1
	right += correct
	if answered < 3 or result != Result.RUNNING:
		return
	if right < NEED_RIGHT:
		fail_now("LESSON_C3_FAIL_CHART", [right, answered])
	else:
		complete_step(2)
