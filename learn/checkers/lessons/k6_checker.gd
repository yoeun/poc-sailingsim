extends LessonChecker
## Lesson K6 Aids to navigation (ticket 64): in through Blue Lagoon's pass with every mark on its
## correct side (a ChannelChecker on params "channel", returning), to the anchorage marker
## (within params "marker_m" of params "marker"), out through the pass again (a fresh
## ChannelChecker, leaving), then the marks quiz (params "bank", "count", "pass"). The first mark
## passed on its wrong side fails the lesson with ChannelChecker's reason ("Wrong side of the
## green can 1: keep green to port when returning").

var _channel: ChannelChecker
var _marker: Vector2 = Vector2.INF
var _asked: bool = false


func _setup() -> void:
	add_step("LESSON_K6_STEP_ENTER")
	add_step("LESSON_K6_STEP_MARKER")
	add_step("LESSON_K6_STEP_LEAVE")
	add_step("LESSON_K6_STEP_QUIZ", [int(params.get("pass", 8)), int(params.get("count", 10))])
	var id := StringName(str(params.get("marker", "")))
	for m: MarkData in Seabed.region.marks if Seabed.region != null else []:
		if m.id == id:
			_marker = m.position
	_new_channel()


func _new_channel() -> void:
	_channel = ChannelChecker.new()
	_channel.channel_id = StringName(str(params.get("channel", "")))
	_channel.setup(world, {}, &"learn")
	_channel.channel_run.connect(_on_run)


func _tick(dt: float) -> void:
	_channel.tick(world, dt)
	if _channel.result == SkillChecker.Result.FAILED:
		fail_now(_channel.fail_reason, _channel.fail_args)
		return
	var s: int = current_step()
	if s == 1 and pos().distance_to(_marker) <= float(params.get("marker_m", 30.0)):
		complete_step(1)
		_new_channel()  # the entering run is done: watch the way out afresh
	elif s == 3 and not _asked:
		_asked = true
		quiz_requested.emit(
			StringName(str(params.get("bank", "marks"))),
			int(params.get("count", 10)),
			int(params.get("pass", 8)),
			{}
		)


func _on_run(_id: StringName) -> void:
	var returning: bool = (
		bool(_channel.passes[-1]["returning"]) if not _channel.passes.is_empty() else true
	)
	if current_step() == 0 and returning:
		complete_step(0)
	elif current_step() == 2 and not returning:
		complete_step(2)


func on_quiz_result(correct: int, total: int) -> void:
	var need: int = int(params.get("pass", 8))
	if correct >= need:
		complete_step(3)
	else:
		fail_now("LESSON_FAIL_QUIZ", [correct, total, need])
