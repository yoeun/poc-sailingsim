class_name SquallReefChecker
extends LogbookChecker
## Logbook rule "squall_reef" (ticket 41, spec 34.1 C11): a squall warning was given for a cell
## ahead (Squalls, ticket 17, SquallCell.warned) and the player had reef 1 or more in, tucked in
## by hand, when the cell's leading edge reached the boat. Each warned cell is judged once, when
## the boat first gets inside it; a reef made after that does not count.
##
## A SkillChecker (ticket 42): Logbook runs it in Cruise (mode logbook: the pass ticks
## LearnProgress "squall_reef"); Learn C11 (ticket 64) runs it with its scripted 25 kn gust front.
## Each tick judges `squalls` (default Squalls.main) against the boat (physics, controls,
## autopilot: reefing by hand is LogbookChecker.task_by_hand(&"reef")); judge() is the same check
## with the state given (tests).

signal ticked(id: StringName)

const SKILL_ID: StringName = &"squall_reef"

var squalls: Squalls  # null = Squalls.main
var passed: bool = false
var reef_step: int = -1
var _judged: Dictionary = {}  # SquallCell -> true once the boat has entered it
var _last_reef: int = 0
var _hand_reef: bool = false  # the reef now in was tucked in by hand


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	reef_step = add_step("SKILL_SQUALL_REEF_STEP")


func _tick(_dt: float) -> void:
	if not resolve() or controls == null:
		return
	var sq: Squalls = squalls if squalls != null else Squalls.main
	judge(sq, physics.pos, controls, task_by_hand(&"reef"))


## One check. reef_by_hand: reefing is the player's task now (auto-sail off, its reef assist off,
## or reef in its hand tasks).
func judge(sq: Squalls, boat_pos: Vector2, c: BoatControls, reef_by_hand: bool) -> void:
	var reef: int = c.reef
	if reef > _last_reef:
		_hand_reef = reef_by_hand
	elif reef == 0:
		_hand_reef = false
	_last_reef = reef
	if sq == null:
		return
	for cell: SquallCell in sq.cells:
		if not cell.warned or _judged.has(cell):
			continue
		if boat_pos.distance_to(cell.center) > cell.radius:
			continue
		_judged[cell] = true
		if reef >= 1 and _hand_reef and not passed:
			_pass()
	for cell: SquallCell in _judged.keys():
		if not sq.cells.has(cell):
			_judged.erase(cell)


func _pass() -> void:
	passed = true
	ticked.emit(SKILL_ID)
	complete_step(reef_step)  # the pass ticks the skill in logbook mode
