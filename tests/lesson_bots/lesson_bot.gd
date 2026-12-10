class_name LessonBot
extends RefCounted
## Tests only (ticket 64): the base of every scripted lesson player (tests/lesson_bots/<id>_bot.gd).
## step(world, tick) returns one tick of input for InputScript: stick, triggers, held keys and
## routed commands, so the lesson is played exactly as by a player. Subclasses override
## _drive() (called every tick with `t` seconds since Start), faults() (fault name -> the fail
## reason key the lesson must end with) and quiz_answers(). `fault` is &"" for the good run.
## Helpers: heading PD helm, sheet servos to an angle of attack, crew calls by number key
## (command_N), horn patterns and a one-command-per-tick queue.

const DT: float = 1.0 / 60.0
const KN: float = 0.514444
const HELM_P: float = 1.3
const HELM_D: float = 1.6
const MAIN_AOA_DEG: float = 15.0
const JIB_AOA_DEG: float = 14.0
const QUANT: float = 0.05  # stick and trigger values are sent in steps of this

var fault: StringName = &""
var world: Node
var boat: PlayerBoat
var p: BoatPhysics
var controls: BoatControls
var motor: Motor
var anchor: Anchor
var runner: LessonRunner
var checker: SkillChecker
var t: float = 0.0  # seconds since Start (sim)
var tick_i: int = 0
var out: Dictionary = {}
var phase: int = 0  # free for subclasses: a simple state machine
var phase_t: float = 0.0  # seconds since phase last changed
var mem: Dictionary = {}  # free for subclasses

var _queue: Array[String] = []
var _log_on: bool = OS.get_environment("LESSON_LOG") == "1"
var _last_phase: int = 0


func _init(f: StringName = &"") -> void:
	fault = f


## fault name -> the reason key the lesson must fail with (good run: not listed).
func faults() -> Dictionary:
	return {}


## A bad run that only waits for the time limit may ask for a shorter limit (seconds, 0 = the
## lesson's own): the rule is the same, the test is quicker.
func test_limit_s() -> float:
	return 0.0


## Answers for QuizHost.auto_answers (true = right), in order.
func quiz_answers() -> Array[bool]:
	return []


## Longest sim run the test allows (default: the lesson's limit + 60 s, or 1800 s).
func max_s() -> float:
	var l: LessonData = runner.lesson if runner != null else null
	return l.limit_s + 60.0 if l != null and l.limit_s > 0.0 else 1800.0


func bind(w: Node) -> void:
	world = w
	boat = w.call(&"boat") as PlayerBoat if w != null and w.has_method(&"boat") else null
	if boat != null:
		p = boat.physics
		controls = boat.controls
		motor = boat.motor
		anchor = boat.anchor
	runner = w.get(&"lesson_runner") as LessonRunner if w != null else null
	if runner == null and w != null:
		runner = w.get_node_or_null(^"LessonRunner") as LessonRunner
	checker = runner.checker if runner != null else null


func step(w: Node, tick: int) -> Dictionary:
	if w != world:
		bind(w)
	tick_i = tick
	t = tick * DT
	if phase != _last_phase:
		_last_phase = phase
		phase_t = 0.0
	else:
		phase_t += DT
	out = {}
	_drive()
	for k: String in ["steer", "main_trim", "main_ease", "jib_trim", "jib_ease"]:
		if out.has(k):  # coarse steps keep recordings small (a value is stored when it changes)
			out[k] = snappedf(float(out[k]), QUANT)
	if not _queue.is_empty():
		out["c"] = [_queue.pop_front()]
	return out


## Override: one tick of driving.
func _drive() -> void:
	pass


## Debug log (only with the environment variable LESSON_LOG=1; read from mem["log"]).
func log_every(seconds: float, text: String) -> void:
	if not _log_on:
		return
	if tick_i % maxi(1, roundi(seconds / DT)) != 0:
		return
	var l: Array = mem.get("log", [])
	l.append("t %.1f ph %d | %s" % [t, phase, text])
	mem["log"] = l


func go(next_phase: int) -> void:
	phase = next_phase


## Ticket 100: a position written for the layout before the islands moved closer (layout 1),
## mapped into the lesson region's current layout (LayoutMap); unchanged without a region.
func old_layout(pos: Vector2) -> Vector2:
	var r: RegionData = Seabed.region
	return LayoutMap.for_region(r, 1).map_point(pos) if r != null else pos


## The position of the region's mark `id` (Vector2.ZERO when there is none).
func mark_pos(id: StringName) -> Vector2:
	for m: MarkData in Seabed.region.marks if Seabed.region != null else []:
		if m.id == id:
			return m.position
	return Vector2.ZERO


# --- helm ---


## Steer toward heading (radians) with a PD on heading and yaw rate.
func helm(heading: float, gain: float = 1.0) -> void:
	var err: float = angle_difference(heading, p.heading)
	var lim: float = deg_to_rad(p.cfg.rudder_max_deg)
	var rud: float = clampf((-HELM_P * err - HELM_D * p.yaw_rate) * gain, -lim, lim)
	out["steer"] = rud / lim


func helm_deg(heading_deg: float, gain: float = 1.0) -> void:
	helm(deg_to_rad(heading_deg), gain)


## Steer to put the true wind at twa_deg (+ = wind over starboard).
func helm_twa(twa_deg: float, gain: float = 1.0) -> void:
	helm(heading_for_twa(twa_deg), gain)


func heading_for_twa(twa_deg: float) -> float:
	return wrapf(wind_from() - deg_to_rad(twa_deg), 0.0, TAU)


## Steer toward a world point.
func helm_to(target: Vector2, gain: float = 1.0) -> void:
	helm(bearing_to(target), gain)


func bearing_to(target: Vector2) -> float:
	var d: Vector2 = target - p.pos
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


func rudder(stick: float) -> void:
	out["steer"] = clampf(stick, -1.0, 1.0)


# --- wind and boat ---


func wind_from() -> float:
	return Wind.main.speed_from_at(p.pos).y


func tws_kn() -> float:
	return Wind.main.speed_from_at(p.pos).x / KN


func twa_deg() -> float:
	return rad_to_deg(p.twa)


func stw_kn() -> float:
	return p.stw / KN


func sog_kn() -> float:
	return p.sog / KN


func dist(target: Vector2) -> float:
	return p.pos.distance_to(target)


# --- sheets ---


## Servo the main sheet to target (0 = in .. 1 = out) with the triggers.
func main_to(target: float) -> void:
	var e: float = clampf(target, 0.0, 1.0) - p.main_sheet
	var press: float = clampf(e / maxf(p.cfg.main_sheet_rate * 0.2, 1e-3), -1.0, 1.0)
	if absf(e) < 0.004:
		press = 0.0
	out["main_ease"] = maxf(press, 0.0)
	out["main_trim"] = maxf(-press, 0.0)


func jib_to(target: float) -> void:
	var e: float = clampf(target, 0.0, 1.0) - p.jib_sheet
	var press: float = clampf(e / maxf(p.cfg.jib_sheet_rate * 0.2, 1e-3), -1.0, 1.0)
	if absf(e) < 0.004:
		press = 0.0
	out["jib_ease"] = maxf(press, 0.0)
	out["jib_trim"] = maxf(-press, 0.0)


## Trim both sails to their best angle of attack (as auto-sail's trim targets).
func trim(main_aoa_deg: float = MAIN_AOA_DEG, jib_aoa_deg: float = JIB_AOA_DEG) -> void:
	main_to(main_target(main_aoa_deg))
	jib_to(jib_target(jib_aoa_deg))


func main_target(aoa_deg: float = MAIN_AOA_DEG) -> float:
	var b: float = absf(rad_to_deg(p.awa))
	return clampf((b - aoa_deg - p.cfg.main_sheet_min_deg) / p.cfg.main_sheet_range_deg, 0.0, 1.0)


func jib_target(aoa_deg: float = JIB_AOA_DEG) -> float:
	var b: float = absf(rad_to_deg(p.awa))
	return clampf((b - aoa_deg - p.cfg.jib_sheet_min_deg) / p.cfg.jib_sheet_range_deg, 0.0, 1.0)


## Hold a key for the run of this tick (InputRecording.HELD: jib_trim, jib_ease, jib_furl).
func hold(action: String, seconds: float) -> void:
	var h: Dictionary = out.get("h", {})
	h[action] = seconds
	out["h"] = h


# --- commands ---


## A routed command (engine_toggle, throttle_up, reef_in, main_hoist_drop, furl_tap,
## anchor_tap, anchor_hold, secure, helm_lock, ...), queued one per tick.
func cmd(name: String) -> void:
	_queue.append(name)


## A crew call by its number key (CrewCommands.IDS slot + 1).
func call_crew(id: StringName) -> void:
	cmd("command_%d" % (CrewCommands.IDS.find(id) + 1))


## A horn signal: the horn page (key =) then the pattern's number.
func horn(kind: StringName) -> void:
	cmd("command_12")
	cmd("command_%d" % (CrewCommands.HORN_IDS.find(kind) + 1))


## The extinguisher page then &"extinguisher_b" or &"extinguisher_abc".
func extinguisher(kind: StringName) -> void:
	cmd("command_11")
	cmd("command_%d" % (CrewCommands.EXTINGUISHER_IDS.find(kind) + 1))


func queue_empty() -> bool:
	return _queue.is_empty()


## Throttle lever to step index (0 full astern .. 2 neutral .. 5 full ahead), one press a tick.
func throttle_to(index: int) -> void:
	if not _queue.is_empty():
		return
	if motor.step_index < index:
		cmd("throttle_up")
	elif motor.step_index > index:
		cmd("throttle_down")


func step_done(i: int) -> bool:
	return checker != null and i < checker.steps.size() and bool(checker.steps[i]["done"])


func steps_done() -> int:
	return checker.done_count() if checker != null else 0
