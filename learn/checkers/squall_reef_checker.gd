class_name SquallReefChecker
extends RefCounted
## Logbook rule "squall_reef" (ticket 41, spec 34.1 C11): a squall warning was given for a cell
## ahead (Squalls, ticket 17, SquallCell.warned) and the player had reef 1 or more in, tucked in
## by hand, when the cell's leading edge reached the boat. Each warned cell is judged once, when
## the boat first gets inside it; a reef made after that does not count.
##
## A plain checker for now: tick() it with the boat's state; a pass emits `ticked` and calls
## LearnProgress.tick_skill (ticket 57). Ticket 42 makes it a SkillChecker subclass (mode logbook)
## run by Logbook, and Learn C11 runs it with its scripted 25 kn gust front.

signal ticked(id: StringName)

const SKILL_ID: StringName = &"squall_reef"

var passed: bool = false
var _judged: Dictionary = {}  # SquallCell -> true once the boat has entered it
var _last_reef: int = 0
var _hand_reef: bool = false  # the reef now in was tucked in by hand


## One tick. reef_by_hand: reefing is the player's task now (auto-sail off, its reef assist off,
## or reef in its hand tasks).
func tick(squalls: Squalls, boat_pos: Vector2, controls: BoatControls, reef_by_hand: bool) -> void:
	var reef: int = controls.reef
	if reef > _last_reef:
		_hand_reef = reef_by_hand
	elif reef == 0:
		_hand_reef = false
	_last_reef = reef
	if squalls == null:
		return
	for c: SquallCell in squalls.cells:
		if not c.warned or _judged.has(c):
			continue
		if boat_pos.distance_to(c.center) > c.radius:
			continue
		_judged[c] = true
		if reef >= 1 and _hand_reef and not passed:
			_pass()
	for c: SquallCell in _judged.keys():
		if not squalls.cells.has(c):
			_judged.erase(c)


func _pass() -> void:
	passed = true
	LearnProgress.tick_skill(SKILL_ID)
	ticked.emit(SKILL_ID)
