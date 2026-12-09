class_name MobChecker
extends SkillChecker
## The crew-overboard rule (ticket 35, spec sections 25 and 34.1 K7): after the dummy drops, stop
## with the bow (BOW_M forward of the CoG) within STOP_RADIUS_M of it at under STOP_SPEED_MPS
## SOG, within LIMIT_S of the drop. Fails: any part of the hull's centreline passing within
## TOO_FAST_RADIUS_M of the dummy at over STOP_SPEED_MPS ("Too fast: you'd hit them"); the engine
## used (started, running or its lever out of neutral) unless allow_engine; the time running out;
## in Learn with require_command, no "Man overboard" call (ticket 59's command event) within
## COMMAND_WINDOW_S of the drop.
##
## Nothing runs until the dummy has dropped (dummy.dropped): a lesson may make the checker first.
## Steps: "Call 'Man overboard'" (call_step, only with require_command), then "Stop alongside the
## dummy" (recover_step). In logbook mode (the Cruise practice) a pass ticks the skill "mob". The
## boat comes from physics / motor, or from `world` (a PlayerBoat, or World.boat()).
## Params (all optional): allow_engine, require_command (bool) override the fields.

const STOP_RADIUS_M := 3.0
const STOP_SPEED_MPS := 0.514  # 1 kn
const TOO_FAST_RADIUS_M := 1.0
const LIMIT_S := 240.0
const COMMAND_WINDOW_S := 5.0
const BOW_M := 4.6  # the bow point, forward of the CoG
const STERN_M := 4.85  # the transom, aft of the CoG (the too-fast check spans bow to transom)
## The too-fast check arms once the hull has been this far from the dummy (it drops 0.5 m behind
## the transom, so the boat sailing away from it is not "passing" it).
const ARM_M := 3.0
const SKILL_ID: StringName = &"mob"
const COMMAND_ID: StringName = &"man_overboard"
## fail_reason keys -> short ids (tests, ticket 64's bad runs).
const REASONS: Dictionary = {
	"MOB_FAIL_TOO_FAST": &"too_fast",
	"MOB_FAIL_ENGINE": &"engine",
	"MOB_FAIL_TIME": &"time",
	"MOB_FAIL_NO_CALL": &"no_call",
}

var allow_engine: bool = false  # C10 run 1 allows it
var require_command: bool = false  # Learn: "Man overboard" on the wheel within 5 s (ticket 59)
var dummy: DummyOverboard
var physics: BoatPhysics  # optional: set instead of a world
var motor: Motor  # null = no engine to check
var call_step: int = -1
var recover_step: int = -1
var since_drop: float = 0.0  # sim seconds since the drop (counts once the dummy has dropped)
var _called: bool = false
var _armed: bool = false


func _setup() -> void:
	allow_engine = bool(params.get("allow_engine", allow_engine))
	require_command = bool(params.get("require_command", require_command))
	if require_command:
		call_step = add_step("MOB_STEP_CALL")
	recover_step = add_step("MOB_STEP_RECOVER")


## The short id of the fail reason (&"time", &"too_fast", &"engine", &"no_call"), &"" otherwise.
func reason_id() -> StringName:
	return REASONS.get(fail_reason, &"")


## Distance from the bow point to the dummy, m (INF before the drop).
func bow_distance() -> float:
	var p: BoatPhysics = _physics()
	if p == null or dummy == null or not dummy.dropped:
		return INF
	return (p.pos + p.forward() * BOW_M).distance_to(dummy.pos)


## Distance from the hull's centreline (bow point to transom) to the dummy, m.
func hull_distance() -> float:
	var p: BoatPhysics = _physics()
	if p == null or dummy == null or not dummy.dropped:
		return INF
	var bow: Vector2 = p.pos + p.forward() * BOW_M
	var stern: Vector2 = p.pos - p.forward() * STERN_M
	return Geometry2D.get_closest_point_to_segment(dummy.pos, stern, bow).distance_to(dummy.pos)


func _tick(dt: float) -> void:
	if dummy == null or not dummy.dropped:
		return
	since_drop += dt
	var p: BoatPhysics = _physics()
	if p == null:
		return
	if not allow_engine and _engine_used():
		fail_now("MOB_FAIL_ENGINE")
		return
	if require_command and not _called and since_drop > COMMAND_WINDOW_S + 1e-6:
		fail_now("MOB_FAIL_NO_CALL")
		return
	var slow: bool = p.sog < STOP_SPEED_MPS
	var hull: float = hull_distance()
	_armed = _armed or hull > ARM_M
	if _armed and not slow and hull < TOO_FAST_RADIUS_M:
		fail_now("MOB_FAIL_TOO_FAST")
		return
	if slow and bow_distance() <= STOP_RADIUS_M and current_step() == recover_step:
		if mode == &"logbook":
			LearnProgress.tick_skill(SKILL_ID)
		complete_step(recover_step)
		return
	if since_drop >= LIMIT_S - 1e-6:
		fail_now("MOB_FAIL_TIME")


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"command" or StringName(str(data.get("id", ""))) != COMMAND_ID:
		return
	if dummy == null or not dummy.dropped or since_drop > COMMAND_WINDOW_S + 1e-6:
		return
	_called = true
	if call_step >= 0:
		complete_step(call_step)


func _engine_used() -> bool:
	var m: Motor = motor
	if m == null:
		var b: Node = _boat()
		m = b.get(&"motor") as Motor if b != null else null
	if m == null:
		return false
	return (
		m.state == Motor.State.STARTING or m.state == Motor.State.RUNNING or absf(m.lever()) > 1e-6
	)


func _physics() -> BoatPhysics:
	if physics != null:
		return physics
	var b: Node = _boat()
	return b.get(&"physics") as BoatPhysics if b != null else null


func _boat() -> Node:
	if world == null:
		return null
	if world.get(&"physics") is BoatPhysics:  # a PlayerBoat (or a test's stand-in)
		return world
	if not world.has_method(&"boat"):
		return null
	return world.call(&"boat") as Node
