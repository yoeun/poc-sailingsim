class_name RoadChecker
extends LessonChecker
## Ticket 64: the base of the rules-of-the-road lessons (K5, C12): runs one EncounterJudge at a
## time, the next one GAP_S after the last resolved (and once its own condition holds), and
## fails with the judge's reason. Subclasses list the encounters and their steps.

const GAP_S: float = 60.0

var traffic: Traffic
var judge: EncounterJudge
var index: int = 0  # the encounter running or next
var gap_t: float = 0.0  # seconds since the last one resolved
var _started: bool = false


func _setup() -> void:
	traffic = world.get(&"traffic") as Traffic if world != null else null
	if traffic != null and not traffic.encounter_resolved.is_connected(_on_resolved):
		traffic.encounter_resolved.connect(_on_resolved)
	_build_steps()


## Override: add the steps.
func _build_steps() -> void:
	pass


## Override: the encounter kinds in order.
func kinds() -> Array[StringName]:
	return []


## Override: whether encounter i may spawn now (after the gap); may show a hint.
func ready_for(_i: int) -> bool:
	return true


## Override: the step index of encounter i.
func step_of(i: int) -> int:
	return i


## Override: spawn options for encounter i (Traffic.spawn_encounter's relative dict).
func relative_for(_i: int) -> Dictionary:
	return {}


## Override: called after encounter i spawned.
func _spawned(_i: int) -> void:
	pass


## Override: called after encounter i passed.
func _passed(_i: int) -> void:
	pass


func _tick(dt: float) -> void:
	if traffic == null:
		return
	var p: BoatPhysics = physics()
	if judge != null:
		if not judge.tick(dt, p):
			fail_now(judge.fail_key, judge.fail_args)
		return
	if index >= kinds().size():
		return
	gap_t += dt
	if _started and gap_t < GAP_S:
		return
	if not ready_for(index):
		return
	var j := EncounterJudge.new(traffic, kinds()[index])
	if j.spawn(relative_for(index)):
		judge = j
		_started = true
		_spawned(index)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name == &"sound" and judge != null:
		judge.on_sound(StringName(str(data.get("kind", ""))))


func _on_resolved(other_id: StringName, role: Colregs.Role, cpa_m: float) -> void:
	if result != Result.RUNNING or judge == null:
		return
	if other_id != judge.other.id:
		return
	if judge.on_resolved(other_id, role, cpa_m):
		var i: int = index
		judge = null
		index += 1
		gap_t = 0.0
		complete_step(step_of(i))
		_passed(i)
	else:
		fail_now(judge.fail_key, judge.fail_args)
