class_name EmergencyChecker
extends LogbookChecker
## Logbook rule "emergencies" (ticket 61, spec section 25): any Cruise breakdown resolved (the
## right first actions done, Emergencies.resolved) ticks the skill. Hears the `emergency` event
## (Events.emergency through Logbook): { "kind", "phase": &"started" | &"resolved" | &"failed",
## "reason" }. Lesson C13's own rules are ticket 64's.

const SKILL_ID: StringName = &"emergencies"

var step: int = -1


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	step = add_step("SKILL_EMERGENCIES_STEP")


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"emergency" or StringName(str(data.get("phase", ""))) != &"resolved":
		return
	if StringName(str(data.get("kind", ""))) in Emergencies.CRUISE_KINDS:
		complete_step(step)
