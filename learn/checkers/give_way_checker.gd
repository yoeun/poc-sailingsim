class_name GiveWayChecker
extends SkillChecker
## Logbook rule "rules_of_road" (ticket 36, spec 34.1 K5/C12): 3 encounters in which the player
## had the GIVE_WAY role (or both gave way, head-on), steered by hand (auto-sail off for the
## whole encounter) and passed with a CPA of at least min_cpa_m (params, default 100 m). The
## count persists across sessions (LearnProgress counter "rules_of_road"); the third ticks the
## skill. The Logbook (ticket 42) makes one in Cruise (logbook mode) with the World's Traffic,
## whose encounter_resolved feeds it; a lesson may set `traffic` itself.

const SKILL_ID: StringName = &"rules_of_road"
const DEFAULT_NEEDED: int = 3
const DEFAULT_MIN_CPA_M: float = 100.0

var traffic: Traffic
var give_way_step: int = -1
var counted: int = 0  # encounters counted by this checker (tests)


func _setup() -> void:
	var n: int = int(params.get("count", DEFAULT_NEEDED))
	give_way_step = add_step("SKILL_GIVE_WAY_STEP", [n])
	if traffic == null and world != null:
		traffic = world.get(&"traffic") as Traffic
	if traffic != null and not traffic.encounter_resolved.is_connected(_on_resolved):
		traffic.encounter_resolved.connect(_on_resolved)


func _on_resolved(_other: StringName, role: Colregs.Role, cpa_m: float) -> void:
	if result != Result.RUNNING:
		return
	if role != Colregs.Role.GIVE_WAY and role != Colregs.Role.BOTH_GIVE_WAY:
		return
	if cpa_m < float(params.get("min_cpa_m", DEFAULT_MIN_CPA_M)):
		return
	if traffic != null and not bool(traffic.last_resolved.get("by_hand", true)):
		return
	counted += 1
	var total: int = LearnProgress.add_to_counter(SKILL_ID)
	if total >= int(params.get("count", DEFAULT_NEEDED)):
		if mode == &"logbook":
			LearnProgress.tick_skill(SKILL_ID)
		complete_step(give_way_step)
