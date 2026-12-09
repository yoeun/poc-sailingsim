class_name CrewCommands
extends RefCounted
## The crew command wheel's table (ticket 59, Learn): the twelve calls in slot order (clockwise
## from 12 o'clock, 30 degrees each), the horn page's sound signals (COLREGs Rules 34 and 35) and
## the extinguisher page's choices, with their text keys and horn patterns.

## Slot order, clockwise from the top (slot 0 at 12 o'clock, 30 degrees each).
const IDS: Array[StringName] = [
	&"ready_about",
	&"hard_alee",
	&"ready_to_jibe",
	&"jibe_ho",
	&"heading_up",
	&"bearing_away",
	&"prepare_to_anchor",
	&"let_go",
	&"man_overboard",
	&"rig_emergency_tiller",
	&"use_extinguisher",
	&"horn",
]
## Ticket 62 added two_prolonged (Rule 35(b): power-driven, stopped in the water) after prolonged.
const HORN_IDS: Array[StringName] = [
	&"prolonged",
	&"two_prolonged",
	&"one_prolonged_two_short",
	&"short",
	&"two_short",
	&"three_short",
	&"five_short",
]
## The extinguisher page (ticket 60 uses the ids): the cabin's class B, the companionway's A/B/C.
const EXTINGUISHER_IDS: Array[StringName] = [&"extinguisher_b", &"extinguisher_abc"]
## Slots that open a page instead of giving a call.
const PAGES: Dictionary = {&"use_extinguisher": &"extinguisher", &"horn": &"horn"}
## Horn blasts per pattern: true = prolonged (5 s), false = short (1 s); 1 s gaps.
const PATTERNS: Dictionary = {
	&"prolonged": [true],
	&"two_prolonged": [true, true],
	&"one_prolonged_two_short": [true, false, false],
	&"short": [false],
	&"two_short": [false, false],
	&"three_short": [false, false, false],
	&"five_short": [false, false, false, false, false],
}
const PROLONGED_S: float = 5.0
const SHORT_S: float = 1.0
const GAP_S: float = 1.0


## The ids of a page: &"main", &"horn" or &"extinguisher".
static func page_ids(page: StringName) -> Array[StringName]:
	match page:
		&"horn":
			return HORN_IDS
		&"extinguisher":
			return EXTINGUISHER_IDS
	return IDS


## The short label on the wheel's wedge.
static func label_key(id: StringName) -> String:
	return "CREW_LABEL_" + String(id).to_upper()


## The full name (the wheel's centre circle).
static func name_key(id: StringName) -> String:
	return "CREW_NAME_" + String(id).to_upper()


## The spoken call, in quotes ("“Ready about!”"); both extinguishers say "Fire extinguisher!".
static func caption_key(id: StringName) -> String:
	if id in EXTINGUISHER_IDS:
		return "CREW_CALL_EXTINGUISHER"
	return "CREW_CALL_" + String(id).to_upper()


## The horn page's line under the ring: what the signal means.
static func meaning_key(id: StringName) -> String:
	return "CREW_MEANS_" + String(id).to_upper()


static func is_horn(id: StringName) -> bool:
	return id in HORN_IDS


## The horn pattern's length in seconds: blasts plus 1 s gaps (one prolonged, two short = 9 s).
static func pattern_seconds(kind: StringName) -> float:
	var blasts: Array = PATTERNS.get(kind, [])
	var s: float = 0.0
	for b: Variant in blasts:
		s += PROLONGED_S if bool(b) else SHORT_S
	return s + GAP_S * maxf(0.0, blasts.size() - 1.0)
