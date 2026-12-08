class_name T1Pilot
extends RefCounted
## A scripted keyboard helmsman for test lesson T1 (ticket 57): it presses the steer keys through
## Input (as a player would), so InputRouter sees real input and a recorder can record it. It
## holds the start heading until tack_at_s, then turns through the wind: the good run settles
## close-hauled on port (heading 90); the bad run (stall) stops head to wind just past the tack
## (heading 50) and never gets going again. Used live by the lesson tests and to (re)make
## tests/recordings/T1_pass.json and T1_fail_speed.json (record()).

const TACK_AT_S: float = 26.0
const PASS_HEADING_DEG: float = 90.0
const STALL_HEADING_DEG: float = 50.0
const DEADBAND_DEG: float = 2.0
const LEAD_S: float = 1.2  # yaw-rate lead: release early so the turn does not overshoot

var stall: bool = false
var tack_at_s: float = TACK_AT_S
var physics: BoatPhysics


func _init(p: BoatPhysics, stall_run: bool = false) -> void:
	physics = p
	stall = stall_run


## One tick at t seconds since Start: press or release the steer keys.
func tick(t: float) -> void:
	var target: float = 0.0
	if t >= tack_at_s:
		target = STALL_HEADING_DEG if stall else PASS_HEADING_DEG
	var err: float = rad_to_deg(
		angle_difference(physics.heading + physics.yaw_rate * LEAD_S, deg_to_rad(target))
	)
	release()
	if err > DEADBAND_DEG:
		Input.action_press(&"steer_right", 1.0)
	elif err < -DEADBAND_DEG:
		Input.action_press(&"steer_left", 1.0)


static func release() -> void:
	Input.action_release(&"steer_left")
	Input.action_release(&"steer_right")


## Flies T1 with this pilot in a LessonHarness World and records it to path (res:// path when
## run from the editor checkout). Returns the harness result.
static func record(host: Node, stall_run: bool, path: String, max_s: float = 120.0) -> Dictionary:
	var h := LessonHarness.new(host)
	h.build(&"T1")
	var boat: PlayerBoat = h.world.call(&"boat")
	var pilot := T1Pilot.new(boat.physics, stall_run)
	var rec := InputRecording.new()
	rec.lesson_id = &"T1"
	InputRouter.recorder = rec
	var r: LessonRunner = h.runner
	h.sim.run_until(
		func() -> bool:
			pilot.tick(r.time_used())
			return r.phase == LessonRunner.Phase.FINISHED,
		max_s
	)
	InputRouter.recorder = null
	release()
	var out: Dictionary = h.result()
	rec.save(path)
	h.free_world()
	return out
