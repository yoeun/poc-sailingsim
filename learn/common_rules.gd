class_name CommonRules
extends RefCounted
## The fails that apply to every lesson (ticket 57, spec 34.1), checked in this order: hard
## touch, grounding, collision, crash jibe (events), then knockdown, time limit and irons (each
## tick). tick and on_event return the first rule's reason key ("" = none); the reason's format
## arguments are in `args` (the hard touch speed). With irons_fails off, 15 s in irons only
## hints, once per episode.

const HARD_TOUCH_MPS: float = 0.3
const CRASH_SHEET: float = 0.5
const KNOCKDOWN_DEG: float = 35.0
const KNOCKDOWN_S: float = 3.0
const IRONS_S: float = 15.0
const EPS: float = 1e-6

var irons_fails: bool
## Ticket 64: grounding fails the lesson (off only in C13's grounding scenario).
var grounding_fails: bool = true
var args: Array = []  # format arguments of the last reason

var _runner: LessonRunner
var _heel_t: float = 0.0
var _irons_t: float = 0.0
var _irons_hinted: bool = false


func _init(runner: LessonRunner) -> void:
	_runner = runner
	irons_fails = runner.lesson.irons_fails if runner != null and runner.lesson != null else false


func tick(world: Node, dt: float) -> String:
	args = []
	var p: BoatPhysics = _physics(world)
	if p != null:
		_heel_t = _heel_t + dt if absf(rad_to_deg(p.heel)) > KNOCKDOWN_DEG else 0.0
		if _heel_t >= KNOCKDOWN_S - EPS:
			return "LEARN_FAIL_KNOCKDOWN"
	if _runner != null and _runner.lesson != null and _runner.lesson.limit_s > 0.0:
		if _runner.time_used() >= _runner.lesson.limit_s - EPS:
			return "LEARN_FAIL_TIME"
	if p == null:
		return ""
	if LearnMath.in_irons(p) and not _lying_to(world) and not _bare_poles(p):
		_irons_t += dt
	else:
		_irons_t = 0.0
		_irons_hinted = false
	if _irons_t >= IRONS_S - EPS:
		if irons_fails:
			return "LEARN_FAIL_IRONS"
		if not _irons_hinted:
			_irons_hinted = true
			if _runner != null:
				_runner.show_hint("LEARN_HINT_IRONS")
	return ""


func on_event(name: StringName, data: Dictionary) -> String:
	args = []
	match name:
		&"hull_contact":
			var s: float = float(data.get("speed", 0.0))
			if s > HARD_TOUCH_MPS:
				args = [s]
				return "LEARN_FAIL_HARD_TOUCH"
		&"grounded":
			if grounding_fails:
				return "LEARN_FAIL_GROUNDED"
		&"boat_contact":
			return "LEARN_FAIL_COLLISION"
		&"boom_crossed":
			if float(data.get("main_sheet", 0.0)) > CRASH_SHEET:
				return "LEARN_FAIL_CRASH_JIBE"
	return ""


## Ticket 58/64: secured to a dock or moored to a ball lies head to wind on purpose.
static func _lying_to(world: Node) -> bool:
	var b: Node = world.call(&"boat") if world != null and world.has_method(&"boat") else null
	var pb := b as PlayerBoat
	return pb != null and pb.controls.lying_to


## No sail set (main down, jib rolled away): a boat cannot be in irons.
static func _bare_poles(p: BoatPhysics) -> bool:
	return p.main_hoist <= 0.001 and p.jib_furl <= 0.001


static func _physics(world: Node) -> BoatPhysics:
	if world == null or not world.has_method(&"boat"):
		return null
	var b: Node = world.call(&"boat")
	return b.get(&"physics") as BoatPhysics if b != null else null
