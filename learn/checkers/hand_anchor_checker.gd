class_name HandAnchorChecker
extends LogbookChecker
## Logbook rule "anchoring" (ticket 42, spec 34.1 C8): anchor by hand (the drop was the player's:
## auto-sail off or the anchor handed over, not auto-anchoring) with a scope of min_scope (params,
## default 5:1) or more, and hold hold_s (default 600 s) set without dragging. Dragging, raising
## or a shorter scope starts the 10 minutes again.

const SKILL_ID: StringName = &"anchoring"
const DEFAULT_MIN_SCOPE: float = 5.0
const DEFAULT_HOLD_S: float = 600.0

var held_s: float = 0.0
var hand_drop: bool = false  # the anchor down now was dropped by hand
var anchor_step: int = -1
var _last_state: int = -1


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	anchor_step = add_step(
		"SKILL_ANCHOR_STEP",
		[roundi(_p(&"min_scope", DEFAULT_MIN_SCOPE)), roundi(_p(&"hold_s", DEFAULT_HOLD_S) / 60.0)]
	)


func _p(key: StringName, default: float) -> float:
	return float(params.get(key, default))


func _tick(dt: float) -> void:
	if not resolve() or anchor == null:
		return
	var st: int = anchor.state
	if st != _last_state:
		if st == Anchor.State.UP:
			hand_drop = false
		elif _last_state == Anchor.State.UP:  # the drop (an anchor down at load: unknown, no)
			hand_drop = task_by_hand(&"anchor")
		_last_state = st
	var ok: bool = (
		hand_drop
		and st == Anchor.State.SET
		and not anchor.dragging
		and anchor.scope() >= _p(&"min_scope", DEFAULT_MIN_SCOPE) - 1e-3
	)
	held_s = held_s + dt if ok else 0.0
	if held_s >= _p(&"hold_s", DEFAULT_HOLD_S) - 1e-6:
		complete_step(anchor_step)
