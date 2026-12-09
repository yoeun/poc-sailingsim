class_name SkillChecker
extends RefCounted
## The base class every lesson checker (ticket 57, Learn) and every skills logbook checker
## (ticket 42, Cruise) extends. A checker builds its step list in _setup(), is ticked every sim
## step and hears the sailing events (on_event); it completes steps, and passes when every step
## is done, or fails with a reason key. LessonRunner drives it in Learn, Logbook in Cruise.
##
## Event names delivered to on_event: command { id }, sound { kind }, tacked {}, jibed {},
## boom_crossed { angular_speed, main_sheet }, hull_contact { speed, hard }, boat_contact
## { other_id, speed }, grounded { severity }, anchor_state { state }, secured / cast_off { id },
## quiz_done { correct, total }, fix_plotted { fix_p, true_p } (ticket 38), systems { what, value },
## radio_check { channel, answered }, engine_refused { reason } (ticket 60).

signal step_changed(index: int)  # a step was completed or became active
signal finished(result: Result)
signal hint(text_key: String)  # shown as an info message; never fails anything
## Ticket 63 answers (QuizHost); the runner fails the lesson when there is no quiz system.
signal quiz_requested(bank: StringName, count: int, pass_mark: int, filter: Dictionary)

enum Result { RUNNING, PASSED, FAILED }

var mode: StringName = &"learn"  # &"learn" (lesson) or &"logbook" (Cruise, ticket 42)
var result: Result = Result.RUNNING
var steps: Array[Dictionary] = []  # { "key": String (tr key), "args": Array, "done": bool }
var any_order: bool = false  # steps may be done in any order (K2, C1)
var fail_reason: String = ""  # tr key of the broken rule
var fail_args: Array = []  # format arguments for tr(fail_reason)
var params: Dictionary = {}
var elapsed: float = 0.0  # sim seconds since setup
var world: Node

var _commands: Dictionary = {}  # command id -> elapsed when last given


## Stores the world, params and mode, then calls _setup() (which builds the steps).
func setup(w: Node, p: Dictionary, m: StringName = &"learn") -> void:
	world = w
	params = p
	mode = m
	_setup()


func tick(w: Node, dt: float) -> void:
	world = w
	elapsed += dt
	if result == Result.RUNNING:
		_tick(dt)


## Records crew commands (had_command) and hands the event to _on_event while running.
func on_event(name: StringName, data: Dictionary) -> void:
	if name == &"command":
		_commands[StringName(str(data.get("id", "")))] = elapsed
	if result == Result.RUNNING:
		_on_event(name, data)


## Ticket 63's quiz result (also delivered as the quiz_done event). Default: nothing.
func on_quiz_result(_correct: int, _total: int) -> void:
	pass


func add_step(key: String, args: Array = []) -> int:
	steps.append({"key": key, "args": args, "done": false})
	return steps.size() - 1


## Marks step index done (in order unless any_order: a later step waits for the ones before
## it); when every step is done the checker passes.
func complete_step(index: int) -> void:
	if result != Result.RUNNING or index < 0 or index >= steps.size():
		return
	if bool(steps[index]["done"]):
		return
	if not any_order and index != current_step():
		return
	steps[index]["done"] = true
	step_changed.emit(index)
	var nxt: int = current_step()
	if nxt >= 0:
		step_changed.emit(nxt)
	if done_count() == steps.size():
		pass_now()


## The first step not done (any_order: -1, every undone step is active).
func current_step() -> int:
	if any_order:
		return -1
	for i: int in steps.size():
		if not bool(steps[i]["done"]):
			return i
	return -1


func done_count() -> int:
	var n: int = 0
	for s: Dictionary in steps:
		if bool(s["done"]):
			n += 1
	return n


## A crew command given within the last window_s sim seconds; always true in logbook mode (the
## Cruise logbook never asks for calls).
func had_command(id: StringName, window_s: float = 10.0) -> bool:
	if mode == &"logbook":
		return true
	if not _commands.has(id):
		return false
	return elapsed - float(_commands[id]) <= window_s + 1e-9


func pass_now() -> void:
	if result != Result.RUNNING:
		return
	result = Result.PASSED
	finished.emit(result)


func fail_now(reason_key: String, args: Array = []) -> void:
	if result != Result.RUNNING:
		return
	result = Result.FAILED
	fail_reason = reason_key
	fail_args = args
	finished.emit(result)


## The step's text (tr with its args).
func step_text(index: int) -> String:
	var s: Dictionary = steps[index]
	var t: String = TranslationServer.translate(String(s["key"]))
	var args: Array = s["args"]
	return t % args if not args.is_empty() else t


# --- virtuals for subclasses ---


func _setup() -> void:
	pass


func _tick(_dt: float) -> void:
	pass


func _on_event(_name: StringName, _data: Dictionary) -> void:
	pass
