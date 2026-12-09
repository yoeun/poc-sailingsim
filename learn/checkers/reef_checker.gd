class_name ReefChecker
extends LogbookChecker
## Logbook rule "reefing" (ticket 42, spec 34.1 C5): tuck in a reef by hand, then shake a reef out
## by hand (reefing the player's task: auto-sail off, its reef assist off, or reef handed over).
## A reef tucked in by auto-sail does not count; the main back to full reef 0 by auto-sail
## forgets the hand reef.

const SKILL_ID: StringName = &"reefing"

var tuck_step: int = -1
var shake_step: int = -1
var _last_reef: int = -1
var _hand_tuck: bool = false  # a reef now in was tucked in by hand


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	tuck_step = add_step("SKILL_REEF_IN_STEP")
	shake_step = add_step("SKILL_REEF_OUT_STEP")


func _tick(_dt: float) -> void:
	if not resolve() or controls == null:
		return
	var reef: int = controls.reef
	if _last_reef < 0:
		_last_reef = reef
		return
	var hand: bool = task_by_hand(&"reef")
	if reef > _last_reef and hand:
		_hand_tuck = true
		complete_step(tuck_step)
	elif reef < _last_reef:
		if hand and _hand_tuck:
			complete_step(shake_step)
		elif reef == 0:
			_hand_tuck = false
	_last_reef = reef
