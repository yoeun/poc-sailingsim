class_name LogbookChecker
extends SkillChecker
## The base of ticket 42's simple Cruise logbook checkers (points of sail, tacking and jibing,
## irons, compass course, reefing, wing-on-wing, hand anchoring): the boat's parts, and "by hand"
## tests. Only hand work counts: a rule only runs while the tasks it needs are the player's
## (auto-sail off, its assist for that task off, or the task in Autopilot.hand_tasks), never in an
## automated sequence (docking, a tow: the controls' input off). In logbook mode a pass ticks the
## row's skill (LearnProgress.tick_skill(skill_id())); in Learn it only passes.
## The boat comes from physics / controls / autopilot / anchor when set (Logbook sets them), else
## from `world` (World.boat() or a PlayerBoat).

var physics: BoatPhysics
var controls: BoatControls
var autopilot: Autopilot  # null = no auto-sail (always by hand)
var anchor: Anchor


## The LearnProgress skill this checker ticks (subclasses).
func skill_id() -> StringName:
	return &""


## The pass (every step done) also ticks the skill in logbook mode.
func pass_now() -> void:
	if result != Result.RUNNING:
		return
	if mode == &"logbook" and skill_id() != &"":
		LearnProgress.tick_skill(skill_id())
	super.pass_now()


## Fills physics / controls / autopilot / anchor from the world's boat when not set; false
## without a boat.
func resolve() -> bool:
	if physics != null:
		return true
	var b: Node = _boat()
	if b == null:
		return false
	physics = b.get(&"physics") as BoatPhysics
	controls = b.get(&"controls") as BoatControls
	autopilot = b.get(&"autopilot") as Autopilot
	anchor = b.get(&"anchor") as Anchor
	return physics != null


## No automated sequence owns the boat (the controls' input is on, auto-sail not paused by one).
func sequence_free() -> bool:
	if controls != null and not controls.input_enabled:
		return false
	return autopilot == null or not autopilot.paused_by_sequence


## The player steers: auto-sail off or its helm assist off, and no sequence.
func helm_by_hand() -> bool:
	return sequence_free() and HoveToChecker.by_hand(autopilot)


## task (&"main", &"jib", &"reef", &"furl", &"anchor") is the player's: auto-sail off, its assist
## for the task off (trim for the sheets, reef for reefing and furling), or the task handed over.
func task_by_hand(task: StringName) -> bool:
	if not sequence_free():
		return false
	var ap: Autopilot = autopilot
	if ap == null or not ap.enabled or ap.is_hand(task):
		return true
	match task:
		&"main", &"jib":
			return not ap.assist_trim
		&"reef", &"furl":
			return not ap.assist_reef
	return false


## Both sails trimmed by the player (main and jib).
func trim_by_hand() -> bool:
	return task_by_hand(&"main") and task_by_hand(&"jib")


func _boat() -> Node:
	if world == null:
		return null
	if world.get(&"physics") is BoatPhysics:  # a PlayerBoat (or a test's stand-in)
		return world
	if not world.has_method(&"boat"):
		return null
	return world.call(&"boat") as Node
