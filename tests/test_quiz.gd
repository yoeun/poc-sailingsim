extends GutTest
## Issue #88: the quiz system. A made-up 5-question bank with pass mark 4 and scripted answers
## (4 right) finishes (4, 5); options are shuffled but the right one is always recorded right;
## the same attempt draws the same questions in the same order and a new attempt does not;
## the clocks stop while the card is open; keys 1-4 and the pad's D-pad + A both answer.

const PATH := "user://test_quiz/learn.json"

var _old_path: String
var _results: Array = []


func before_all() -> void:
	InputSetup.apply_defaults()
	_old_path = LearnProgress.path


func after_all() -> void:
	LearnProgress.path = _old_path
	LearnProgress.load_file()


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	DirAccess.remove_absolute(PATH)
	LearnProgress.path = PATH
	LearnProgress.load_file()
	_results.clear()
	if not QuizHost.finished.is_connected(_on_finished):
		QuizHost.finished.connect(_on_finished)
	QuizHost.show_ui = false
	QuizHost.auto_answers.clear()
	QuizHost.pause_menu = null
	Clock.paused = false


func after_each() -> void:
	QuizHost.close()
	QuizHost.show_ui = true
	QuizHost.auto_answers.clear()
	Clock.paused = false


func _on_finished(c: int, t: int) -> void:
	_results.append([c, t])


func _bank(n: int = 5) -> QuizBank:
	var b := QuizBank.new()
	b.id = &"fake"
	b.title_key = "QZ_SAFETY_RULES_TITLE"
	for i: int in n:
		var q := QuizQuestion.new()
		q.id = StringName("q%d" % i)
		q.tags = [&"even" if i % 2 == 0 else &"odd"]
		q.stem_text = "Question %d" % i
		q.option_texts = ["right %d" % i, "wrong a", "wrong b", "wrong c"]
		q.option_keys = ["", "", "", ""]
		q.explain_text = "Because."
		q.source = "test"
		b.questions.append(q)
	return b


func _ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for q: QuizQuestion in QuizHost.questions:
		out.append(q.id)
	return out


func test_scripted_answers_finish_four_of_five() -> void:
	QuizHost.start_bank(_bank(), 5, 4, {}, {}, 11)
	for i: int in 5:
		var pos: int = QuizHost.right_position()
		var right: bool = QuizHost.choose(pos if i != 2 else (pos + 1) % 4)
		assert_eq(right, i != 2)
		QuizHost.next()
	assert_eq(_results, [[4, 5]])
	assert_false(QuizHost.is_open())


func test_shuffled_options_record_the_right_one() -> void:
	var moved: bool = false
	for s: int in 6:
		QuizHost.start_bank(_bank(), 5, 4, {}, {}, 100 + s)
		for i: int in 5:
			var q: QuizQuestion = QuizHost.current()
			var pos: int = QuizHost.right_position()
			moved = moved or pos != 0
			assert_eq(q.option(QuizHost.orders[i][pos]), "right %d" % int(String(q.id).substr(1)))
			assert_true(QuizHost.choose(pos))
			QuizHost.next()
	assert_true(moved, "the right option is not always first")
	for r: Array in _results:
		assert_eq(r, [5, 5])


func test_same_attempt_same_draw_new_attempt_different() -> void:
	var b: QuizBank = _bank(20)
	var a1: int = QuizHost.seed_for("K9", 1)
	QuizHost.start_bank(b, 10, 8, {}, {}, a1)
	var first: Array[StringName] = _ids()
	var order1: Array = QuizHost.orders.duplicate()
	QuizHost.close()
	QuizHost.start_bank(b, 10, 8, {}, {}, a1)
	assert_eq(_ids(), first)
	assert_eq(QuizHost.orders, order1)
	QuizHost.close()
	QuizHost.start_bank(b, 10, 8, {}, {}, QuizHost.seed_for("K9", 2))
	assert_ne(_ids(), first)


func test_attempt_counter_advances() -> void:
	QuizHost.run(&"safety_rules", 3, 2, {}, {"lesson_id": "K9"})
	var first: Array[StringName] = _ids()
	assert_eq(LearnProgress.session_counter(&"attempt_K9"), 1)
	QuizHost.close()
	QuizHost.run(&"safety_rules", 3, 2, {}, {"lesson_id": "K9"})
	assert_eq(LearnProgress.session_counter(&"attempt_K9"), 2)
	assert_ne(_ids(), first)


func test_tag_filter() -> void:
	QuizHost.start_bank(_bank(10), 10, 1, {"tags": [&"odd"]}, {}, 5)
	assert_eq(QuizHost.total(), 5)
	for q: QuizQuestion in QuizHost.questions:
		assert_true(q.tags.has(&"odd"))


func test_clocks_pause_while_open() -> void:
	Clock.paused = false
	QuizHost.auto_answers.clear()
	QuizHost.start_bank(_bank(), 2, 1, {}, {}, 3)
	assert_true(Clock.paused)
	var t0: float = Clock.sim_time
	Clock.advance(1.0)
	assert_eq(Clock.sim_time, t0)
	for i: int in 2:
		QuizHost.choose(0)
		QuizHost.next()
	assert_false(Clock.paused)
	assert_eq(_results.size(), 1)


func test_auto_answers() -> void:
	QuizHost.auto_answers = [true, false, true]
	QuizHost.start_bank(_bank(), 3, 2, {}, {}, 9)
	assert_eq(_results, [[2, 3]])


func test_runner_gets_the_result() -> void:
	var r := FakeRunner.new()
	add_child_autofree(r)
	QuizHost.auto_answers = [true, true]
	QuizHost.ask(r, &"emergencies", 2, 2, {})
	assert_eq(r.got, [2, 2])


func test_quitting_closes_without_result() -> void:
	var r := FakeRunner.new()
	add_child(r)
	QuizHost.ask(r, &"emergencies", 3, 2, {})
	assert_true(QuizHost.is_open())
	remove_child(r)
	r.free()
	assert_false(QuizHost.is_open())
	assert_eq(_results.size(), 0)
	assert_false(Clock.paused)


func _key(k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var up := e.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()


func _pad(b: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var up := e.duplicate() as InputEventJoypadButton
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()


func test_keys_and_pad_answer_on_the_card() -> void:
	QuizHost.show_ui = true
	QuizHost.start_bank(_bank(), 2, 1, {}, {}, 21)
	await wait_physics_frames(3)
	var card: QuizCard = QuizHost.card as QuizCard
	assert_not_null(card)
	var pos: int = QuizHost.right_position()
	_key([KEY_1, KEY_2, KEY_3, KEY_4][pos])
	await wait_physics_frames(3)
	assert_eq(QuizHost.chosen[0], 0, "key %d chose the right option" % (pos + 1))
	assert_eq(QuizHost.state, QuizHost.State.FEEDBACK)
	assert_true(card.next_button.has_focus())
	_pad(JOY_BUTTON_A)
	await wait_physics_frames(3)
	assert_eq(QuizHost.index, 1)
	assert_true(card.options[0].has_focus())
	pos = QuizHost.right_position()
	for i: int in pos:
		_pad(JOY_BUTTON_DPAD_DOWN)
		await wait_physics_frames(2)
	assert_true(card.options[pos].has_focus())
	_pad(JOY_BUTTON_A)
	await wait_physics_frames(3)
	assert_eq(QuizHost.chosen[1], 0, "D-pad and A chose the right option")
	_pad(JOY_BUTTON_A)
	await wait_physics_frames(3)
	assert_eq(QuizHost.state, QuizHost.State.END)
	assert_eq(card.end_title.text, tr("QUIZ_PASSED") % [2, 2])
	_pad(JOY_BUTTON_A)
	await wait_physics_frames(3)
	assert_eq(_results, [[2, 2]])
	assert_false(QuizHost.is_open())


class FakeRunner:
	extends Node
	var got: Array = []
	var show_ui: bool = false

	func on_quiz_done(c: int, t: int) -> void:
		got = [c, t]
