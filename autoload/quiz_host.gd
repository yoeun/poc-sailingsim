extends Node
## The quiz system (ticket 63, autoload QuizHost): draws questions from a bank, shows them one at
## a time on the quiz card (ui/learn/quiz_card.tscn) and reports the score. LessonRunner (57)
## calls ask(runner, ...) for a checker's quiz_requested and gets runner.on_quiz_done(correct,
## total); anything else can call run() and listen to finished. The clocks stop while the card
## is open (I19); the pause menu still opens over it; quitting the lesson (the runner leaving the
## tree) closes it without a result. Headless (show_ui false) a test answers with choose() and
## next(), or fills auto_answers (true = answer right) before the quiz starts.

signal finished(correct: int, total: int)
signal question_shown(index: int)
signal answered(index: int, right: bool)

enum State { CLOSED, QUESTION, FEEDBACK, END }

const LAYER: int = 45  # above the Learn layer (30), below the pause menu (50)
const CARD_SCENE: String = "res://ui/learn/quiz_card.tscn"
const SOUND_RIGHT: StringName = &"quiz_right"
const SOUND_WRONG: StringName = &"quiz_wrong"

## Build the card (LessonHarness and headless tests turn it off).
var show_ui: bool = true
## Scripted answers for headless runs: each question takes the first (true = the right option,
## false = a wrong one) and the quiz moves on by itself.
var auto_answers: Array[bool] = []
var bank: QuizBank
var questions: Array[QuizQuestion] = []
var orders: Array[PackedInt32Array] = []  # per question: shown position -> option index
var chosen: Array[int] = []  # per question: the option index chosen (-1: not answered)
var pass_mark: int = 0
var index: int = 0
var correct: int = 0
var state: State = State.CLOSED
var ctx: Dictionary = {}
var card: Control  # QuizCard while shown
var pause_menu: PauseMenu  # the scene's pause menu: input waits while it is open

var _runner: Node
var _layer: CanvasLayer
var _was_paused: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func is_open() -> bool:
	return state != State.CLOSED


## A quiz for LessonRunner: the seed comes from the lesson id and its attempt counter, the card
## sits over the lesson, and the result goes to runner.on_quiz_done(correct, total).
func ask(
	runner: Node,
	bank_id: StringName,
	count: int,
	need: int,
	filter: Dictionary = {},
	data: Dictionary = {}
) -> void:
	var c: Dictionary = data.duplicate()
	var lesson: Resource = runner.get(&"lesson") as Resource
	if lesson != null and not c.has("lesson_id"):
		c["lesson_id"] = String(lesson.get(&"id"))
	var world: Node = runner.get(&"world") as Node
	if world != null and not c.has("world"):
		c["world"] = world
	if runner.get(&"show_ui") != null:
		show_ui = bool(runner.get(&"show_ui"))
	pause_menu = null
	if world != null and world.has_method(&"pause_menu"):
		pause_menu = world.call(&"pause_menu") as PauseMenu
	_runner = runner
	if not runner.tree_exiting.is_connected(_on_runner_exiting):
		runner.tree_exiting.connect(_on_runner_exiting)
	run(bank_id, count, need, filter, c)


## Draws `count` questions from the bank (tag filter: { "tags": [..] }; ctx: data for the
## generators, e.g. { "point": &"beam_reach" }, { "forecast": blocks }, { "spot": &"..." })
## and shows them. The seed is hash(lesson id + attempt number) (ctx "lesson_id", else the bank
## id; the attempt is LearnProgress's "attempt_<lesson id>" counter), so a retry draws again.
func run(
	bank_id: StringName, count: int, need: int, filter: Dictionary = {}, data: Dictionary = {}
) -> void:
	var lesson_id: String = String(data.get("lesson_id", String(bank_id)))
	var attempt: int = LearnProgress.add_to_counter(StringName("attempt_" + lesson_id))
	start(bank_id, count, need, filter, data, seed_for(lesson_id, attempt))


## run() with an explicit seed (tests).
func start(
	bank_id: StringName, count: int, need: int, filter: Dictionary, data: Dictionary, seed: int
) -> void:
	var b: QuizBank = QuizBank.load_bank(bank_id)
	if b == null:
		push_error("QuizHost: no quiz bank %s" % bank_id)
	start_bank(b, count, need, filter, data, seed)


## start() with a bank resource (tests use made-up banks).
func start_bank(
	b: QuizBank, count: int, need: int, filter: Dictionary, data: Dictionary, seed: int
) -> void:
	if is_open():
		close()
	bank = b
	ctx = data
	pass_mark = need
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	questions.clear()
	if bank != null:
		questions = draw(bank, count, rng, filter, ctx)
	orders.clear()
	chosen.clear()
	for q: QuizQuestion in questions:
		orders.append(shuffled_order(q.option_count(), rng))
		chosen.append(-1)
	index = 0
	correct = 0
	_was_paused = Clock.paused
	Clock.paused = true
	InputRouter.request_context(InputRouter.Context.MENUS, true)
	if pause_menu != null and not pause_menu.closed.is_connected(_on_pause_closed):
		pause_menu.closed.connect(_on_pause_closed)
	if questions.is_empty():
		state = State.END
		_finish()
		return
	if show_ui:
		_open_card()
	_show(0)


static func seed_for(lesson_id: String, attempt: int) -> int:
	return hash(lesson_id + str(attempt))


## Generated questions first, then the bank's fixed ones (after the tag filter) in an order
## shuffled by rng, `count` in all without repeats.
static func draw(
	b: QuizBank, count: int, rng: RandomNumberGenerator, filter: Dictionary, c: Dictionary
) -> Array[QuizQuestion]:
	var gctx: Dictionary = c.duplicate()
	gctx.merge(filter)
	var out: Array[QuizQuestion] = b.generate(count, rng, gctx)
	var pool: Array[QuizQuestion] = b.filtered(filter)
	for i: int in range(pool.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: QuizQuestion = pool[i]
		pool[i] = pool[j]
		pool[j] = t
	for q: QuizQuestion in pool:
		if out.size() >= count:
			break
		out.append(q)
	if out.size() > count:
		out.resize(count)
	return out


static func shuffled_order(n: int, rng: RandomNumberGenerator) -> PackedInt32Array:
	var o := PackedInt32Array()
	for i: int in n:
		o.append(i)
	for i: int in range(n - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: int = o[i]
		o[i] = o[j]
		o[j] = t
	return o


func current() -> QuizQuestion:
	return questions[index] if index < questions.size() else null


## Shown position of the right answer for the current question.
func right_position() -> int:
	return orders[index].find(0) if index < orders.size() else -1


func total() -> int:
	return questions.size()


func passed() -> bool:
	return correct >= pass_mark


## Answers the current question with the option at shown position i; returns whether it was
## right. Ignored unless a question is waiting.
func choose(shown_i: int) -> bool:
	if state != State.QUESTION or shown_i < 0 or shown_i >= orders[index].size():
		return false
	var opt: int = orders[index][shown_i]
	chosen[index] = opt
	var right: bool = opt == 0
	if right:
		correct += 1
	state = State.FEEDBACK
	Cues.play(SOUND_RIGHT if right else SOUND_WRONG)
	if card != null:
		card.call(&"show_feedback", shown_i, right_position(), right)
	answered.emit(index, right)
	return right


## After an answer: the next question, or the end screen after the last.
func next() -> void:
	if state == State.FEEDBACK:
		if index + 1 < questions.size():
			_show(index + 1)
			return
		state = State.END
		if card != null:
			card.call(&"show_end")
			return
		_finish()
	elif state == State.END:
		_finish()


## Questions answered wrong, in order.
func missed() -> Array[QuizQuestion]:
	var out: Array[QuizQuestion] = []
	for i: int in questions.size():
		if chosen[i] != 0:
			out.append(questions[i])
	return out


## Whether input to the card waits (the pause menu is open over it).
func blocked() -> bool:
	return pause_menu != null and is_instance_valid(pause_menu) and pause_menu.is_open()


## Closes the quiz without a result (the lesson was quit or retried).
func close() -> void:
	if state == State.CLOSED:
		return
	state = State.CLOSED
	_close_card()
	_release()


func _show(i: int) -> void:
	index = i
	state = State.QUESTION
	if card != null:
		card.call(&"show_question")
	question_shown.emit(i)
	if not auto_answers.is_empty():
		var want: bool = auto_answers.pop_front()
		var pos: int = right_position()
		choose(pos if want else (pos + 1) % orders[index].size())
		next()


func _finish() -> void:
	var c: int = correct
	var t: int = questions.size()
	state = State.CLOSED
	_close_card()
	_release()
	var r: Node = _runner
	_runner = null
	finished.emit(c, t)
	if r != null and is_instance_valid(r) and r.has_method(&"on_quiz_done"):
		r.call(&"on_quiz_done", c, t)


func _release() -> void:
	Clock.paused = _was_paused
	InputRouter.request_context(InputRouter.Context.MENUS, false)
	if pause_menu != null and is_instance_valid(pause_menu):
		if pause_menu.closed.is_connected(_on_pause_closed):
			pause_menu.closed.disconnect(_on_pause_closed)
	if _runner != null and is_instance_valid(_runner):
		if _runner.tree_exiting.is_connected(_on_runner_exiting):
			_runner.tree_exiting.disconnect(_on_runner_exiting)


func _open_card() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "QuizLayer"
	_layer.layer = LAYER
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	card = (load(CARD_SCENE) as PackedScene).instantiate() as Control
	card.set(&"host", self)
	_layer.add_child(card)


func _close_card() -> void:
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	card = null


## The pause menu releases MENUS when it closes; the card still needs it.
func _on_pause_closed() -> void:
	if is_open():
		InputRouter.request_context(InputRouter.Context.MENUS, true)


func _on_runner_exiting() -> void:
	_runner = null
	close()
	pause_menu = null
