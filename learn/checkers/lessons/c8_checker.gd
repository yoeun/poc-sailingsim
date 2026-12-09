extends LessonChecker
## Lesson C8 Anchoring (ticket 64). Three numbered spot floats off Palm Cay (params "spots":
## [right, coral, shallow] world positions): spot 1 is sand, sheltered, deep enough at the day's
## lowest tide; spot 2 is coral; spot 3 is sand too shallow at low tide. The drop (the anchor
## state leaving UP) is judged against the first four steps in order: within params "spot_m" of
## spot 1; engine RUNNING and |TWA| under 20 degrees; "Prepare to anchor" within 120 s before;
## "Let go" 0-10 s before with STW under 0.5 kn. A drop that misses one stops there (raise and
## try again). Then scope 5:1 once SET, half astern for 20 s with under 2 m of drag, raise and
## get under way at 2 kn. Fails: a drop near spot 2 or 3 ("Wrong spot: coral bottom" / "Wrong
## spot: too shallow at low tide"); the anchor dragged over 10 m from where it set.

const HEAD_TO_WIND_DEG: float = 20.0
const PREPARE_S: float = 120.0
const LET_GO_S: float = 10.0
const LET_GO_KN: float = 0.5
const SCOPE: float = 5.0
const SCOPE_EPS: float = 0.02  # the windlass stops a hair short of 5:1
const SET_S: float = 20.0
const SET_DRAG_M: float = 2.0
const DRAG_FAIL_M: float = 10.0
const UNDER_WAY_KN: float = 2.0
const HALF_ASTERN: int = 1  # MotorConfig.steps index

var spots: Array[Vector2] = []
var _set_pos: Vector2 = Vector2.INF  # where the anchor set (drag is measured from here)
var _astern_t: float = 0.0
var _astern_from: Vector2 = Vector2.INF
var _raised: bool = false


func _setup() -> void:
	add_step("LESSON_C8_STEP_SPOT")
	add_step("LESSON_C8_STEP_HEAD_TO_WIND")
	add_step("LESSON_C8_STEP_PREPARE")
	add_step("LESSON_C8_STEP_LET_GO")
	add_step("LESSON_C8_STEP_SCOPE")
	add_step("LESSON_C8_STEP_SET")
	add_step("LESSON_C8_STEP_RAISE")
	for v: Variant in params.get("spots", []):
		spots.append(v as Vector2)
	for i: int in spots.size():
		LessonMarks.spawn_spot_float(world, str(i + 1), spots[i])


func _anchor() -> Anchor:
	var b: PlayerBoat = boat()
	return b.anchor if b != null else null


func _tick(dt: float) -> void:
	var a: Anchor = _anchor()
	if a == null:
		return
	if a.state == Anchor.State.SET and _set_pos == Vector2.INF:
		_set_pos = a.anchor_pos
	if _set_pos != Vector2.INF and a.state != Anchor.State.UP:
		var drag: float = a.anchor_pos.distance_to(_set_pos)
		if drag > DRAG_FAIL_M:
			fail_now("LESSON_C8_FAIL_DRAGGED", [ceili(drag)])
			return
	match current_step():
		4:
			if a.state == Anchor.State.SET and a.scope() >= SCOPE - SCOPE_EPS:
				complete_step(4)
		5:
			var b: PlayerBoat = boat()
			if a.state == Anchor.State.SET and b.motor.step_index == HALF_ASTERN:
				if (
					_astern_from == Vector2.INF
					or a.anchor_pos.distance_to(_astern_from) >= SET_DRAG_M
				):
					_astern_from = a.anchor_pos
					_astern_t = 0.0
				_astern_t += dt
				if _astern_t >= SET_S - 1e-6:
					complete_step(5)
			else:
				_astern_t = 0.0
				_astern_from = Vector2.INF
		6:
			if _raised and a.state == Anchor.State.UP and stw_kn() >= UNDER_WAY_KN:
				complete_step(6)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"anchor_state":
		return
	var st: int = int(data.get("state", 0))
	if st == Anchor.State.DROPPING and current_step() <= 3:
		_judge_drop()
	elif st == Anchor.State.UP and current_step() == 6:
		_raised = true
	if st == Anchor.State.UP:
		_set_pos = Vector2.INF


func _judge_drop() -> void:
	var a: Anchor = _anchor()
	var at: Vector2 = a.anchor_pos
	var near: float = float(params.get("spot_m", 25.0))
	if spots.size() >= 3:
		if at.distance_to(spots[1]) <= near:
			fail_now("LESSON_C8_FAIL_CORAL")
			return
		if at.distance_to(spots[2]) <= near:
			fail_now("LESSON_C8_FAIL_SHALLOW")
			return
	_set_pos = Vector2.INF
	if spots.is_empty() or at.distance_to(spots[0]) > near:
		show_hint("LESSON_C8_HINT_SPOT")
		return
	complete_step(0)
	var b: PlayerBoat = boat()
	if b.motor.state != Motor.State.RUNNING or absf(twa_deg()) >= HEAD_TO_WIND_DEG:
		show_hint("LESSON_C8_HINT_HEAD_TO_WIND")
		return
	complete_step(1)
	if not had_command(&"prepare_to_anchor", PREPARE_S):
		show_hint("LESSON_C8_HINT_PREPARE")
		return
	complete_step(2)
	if not had_command(&"let_go", LET_GO_S) or stw_kn() >= LET_GO_KN:
		show_hint("LESSON_C8_HINT_LET_GO")
		return
	complete_step(3)
