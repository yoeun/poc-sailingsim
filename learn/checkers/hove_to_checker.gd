class_name HoveToChecker
extends SkillChecker
## Logbook rule "heave_to" (ticket 34, spec 34.1 C7): hove to (HelmLock.is_hove_to: the jib
## backed, the helm locked 10 degrees or more to windward, under 2 kn) continuously for hold_s
## (params, default 120 s), by hand: auto-sail off, or the helm handed over to the player. Any
## break starts the 2 minutes again. In logbook mode (Cruise) the pass ticks the skill
## (LearnProgress.tick_skill); HeavyWeather runs it there until ticket 42's Logbook takes it over.
## Learn C7 (ticket 64) uses the same checker: it adds its own steps around hove_step (any order
## or in sequence) and the 2 minutes run while that step is current. The boat comes from `world`
## (World.boat() or a PlayerBoat), or from controls / physics / autopilot when those are set.

const SKILL_ID: StringName = &"heave_to"
const DEFAULT_HOLD_S: float = 120.0

var hove_step: int = -1
var controls: BoatControls  # optional: set instead of a world
var physics: BoatPhysics
var autopilot: Autopilot  # null = no auto-sail
var _timer: WindowTimer


func _setup() -> void:
	var hold: float = float(params.get("hold_s", DEFAULT_HOLD_S))
	hove_step = add_step("SKILL_HOVE_TO_STEP", [roundi(hold / 60.0)])
	_timer = WindowTimer.new(hold, 1.0)


func _tick(dt: float) -> void:
	if current_step() == hove_step or (any_order and not bool(steps[hove_step]["done"])):
		_tick_hove_to(dt)


## Feeds the 2-minute timer; completes hove_step (and ticks the skill) when it is full.
func _tick_hove_to(dt: float) -> void:
	var c: BoatControls = controls
	var p: BoatPhysics = physics
	var ap: Autopilot = autopilot
	if p == null:
		var b: Node = _boat()
		if b == null:
			return
		c = b.get(&"controls") as BoatControls
		p = b.get(&"physics") as BoatPhysics
		ap = b.get(&"autopilot") as Autopilot
	_timer.feed(HelmLock.is_hove_to(c, p) and by_hand(ap), dt)
	if _timer.done():
		if mode == &"logbook":
			LearnProgress.tick_skill(SKILL_ID)
		complete_step(hove_step)


## The player has the helm: auto-sail off, or its helm assist off (the helm handed over).
static func by_hand(ap: Autopilot) -> bool:
	return ap == null or not ap.enabled or not ap.assist_helm


func _boat() -> Node:
	if world == null:
		return null
	if world.get(&"physics") is BoatPhysics:  # a PlayerBoat (or a test's stand-in)
		return world
	if not world.has_method(&"boat"):
		return null
	return world.call(&"boat") as Node
