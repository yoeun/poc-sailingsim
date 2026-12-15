extends QualityScript
## leg_encounters (#17): the Calder Islands at 10:00, sunny, 10 kn from 075. Auto-sail on
## the main route from Port Calder toward Saltwind (the ticket named Palm Cay; that leg has no
## water 50 m deep 550 m from land for the whale after #114, so the scenario sails the
## deep route). In open water the script forces each kind in turn through the leg planner
## (LegPlanner.force): dolphins at the bow, a humpback blowing, a feeding flock with a bird
## mid-plunge, an AI boat crossing ahead, a bait ball. Then it stops 45 m off the weather buoy
## (its boobies perched), and last lies by it for the night still (22:00: its yellow flash, an
## AI boat's lights). Markers: dolphins_up, whale_blow, bird_plunge, boat_ahead, ball_busy,
## at_buoy, night_flash.

const FROM: StringName = &"port_calder_cargo"
const TO: StringName = &"saltwind_dock"
const START_F: float = 0.3  # along the route from Port Calder's entrance
const DOLPHINS_AT_S: float = 5.0
const WHALE_AT_S: float = 75.0
const BIRDS_AT_S: float = 135.0
const BOAT_AT_S: float = 60.0  # early: a crossing boat takes minutes to its closest point
const BALL_AT_S: float = 290.0
const BALL_BUSY_S: float = 25.0
const BUOY_AT_S: float = 370.0
const BUOY_OFF_M: float = 45.0
const NIGHT_AT_S: float = 390.0
const NIGHT_OFF_M: float = 150.0
const NIGHT_LOOK_S: float = 70.0  # the AI boats come into view
## The night's two motorboats: start distance, bearing off the bow, aimed miss, speed.
const NIGHT_RUNS: Array[Dictionary] = [
	{"distance_m": 175.0, "angle_deg": 12.0, "speed_kn": 5.0},
	{"distance_m": 250.0, "angle_deg": -14.0, "speed_kn": 5.0},
]
const NIGHT_SEEN_S: float = 3.0  # the still: the first flash after this
const FALLBACK_S: float = 60.0
const WHALE_RING_M := Vector2(380.0, 450.0)
const BIRDS_RING_M := Vector2(120.0, 140.0)
const BIRDS_CONE_DEG: float = 15.0
const BALL_RING_M := Vector2(200.0, 215.0)  # a marker not seen by then is set anyway (the still still runs)

var lp: LegPlanner
var _ml: MarineLife
var _birds: Birds
var _blows: int = 0
var _whale: Animal
var _flock: int = -1
var _ai: AiBoat
var _ball: BaitBall
var _buoy: MarkData
var _night_t: float = INF
var _keep: EncounterConfig
var _pc := Vector2.ZERO  # Port Calder's entrance
var _ai_min: float = INF
var _boat_log: Dictionary = {}
var _night_ais: Array[AiBoat] = []
var _night_from: float = INF


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	lp = world.get("leg_planner") as LegPlanner
	_ml = world.get("marine_life") as MarineLife
	_birds = world.get_node("Birds") as Birds
	var r: RegionData = world.get("region")
	var e: Dictionary = RouteMarks.dock_entrances(r)
	var a: Vector2 = e[FROM][0]
	var b: Vector2 = e[TO][0]
	_pc = a
	var p: Vector2 = a.lerp(b, START_F)
	teleport(p, bearing(p, b))
	for m: MarkData in r.marks:
		if m.kind == MarkData.Kind.SPECIAL:
			_buoy = m
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.autopilot.toggle()
	boat.autopilot.set_destination(b, &"dock", TO)
	mark("start")


func tick(t: float) -> void:
	if t >= DOLPHINS_AT_S and not has_mark("dolphins"):
		lp.force(&"dolphins")
		mark("dolphins")
	if has_mark("dolphins") and not has_mark("dolphins_up"):
		_watch_dolphins()
	if t >= WHALE_AT_S and not has_mark("whale"):
		_force_whale()
	if _whale != null and not has_mark("whale_blow") and _ml.fx.blow_count > _blows:
		mark("whale_blow")
	if t >= BIRDS_AT_S and not has_mark("birds"):
		_force_feeding_flock()
	if _flock >= 0 and not has_mark("bird_plunge"):
		_watch_plunge(t)
	if t >= BOAT_AT_S and not has_mark("boat"):
		lp.force(&"boat")
		_ai = lp.current.get("boat") as AiBoat
		mark("boat")
	if _ai != null and not has_mark("boat_ahead"):
		_watch_boat()
	if t >= BALL_AT_S and not has_mark("ball"):
		_force_ball()
	if has_mark("ball") and not has_mark("ball_busy") and t >= BALL_AT_S + BALL_BUSY_S:
		mark("ball_busy")
	if t >= BUOY_AT_S and not has_mark("at_buoy"):
		_to_buoy(BUOY_OFF_M, 0.2)
		mark("at_buoy")
	_fallbacks(t)
	if t >= NIGHT_AT_S and not has_mark("night"):
		_to_buoy(NIGHT_OFF_M, 0.0)
		if _ai != null and is_instance_valid(_ai):
			(world.get("traffic") as Traffic).remove_boat(_ai)
		lp.current = {}
		_night_boats()
		_night_from = t
		mark("night")
	if has_mark("night") and _night_t == INF and _night_ai_in_view(t):
		_night_t = t
	if t >= _night_t and not has_mark("night_flash") and _flash_on(t):
		_log_boats("night", _night_ais)
		mark("night_flash")
		finish()
	drive()


## The clip: the same telephoto on the bait ball as its still (ScenarioRunner hook).
func shot_overrides(shot: String) -> Dictionary:
	if shot == "clip":
		return {"fov_deg": 14.0, "back_m": -8.0, "pitch_deg": -1.5, "hud": false}
	return {}


## Issue #17's look camera hook (ScenarioRunner): aim at the whale, the ball, the buoy.
func look_bearing_deg(shot: String) -> float:
	var at := Vector2.INF
	match shot:
		"enc_whale":
			if _whale != null and is_instance_valid(_whale):
				at = _whale.xz()
		"enc_bait_ball", "clip":
			if _ball != null and is_instance_valid(_ball):
				at = _ball.centre
		"enc_boat":
			if _ai != null and is_instance_valid(_ai):
				at = _ai.pos
		"enc_night", "enc_buoy":
			if _buoy != null:
				at = _buoy.position
	if not at.is_finite():
		return NAN
	return rad_to_deg(bearing(boat.physics.pos, at))


## Where the AI boats are against the camera's line (the result, for framing the stills).
func _log_boats(what: String, list: Array[AiBoat]) -> void:
	var p: Vector2 = boat.physics.pos
	var out: Array = []
	for b: AiBoat in list:
		if is_instance_valid(b):
			var rel: float = rad_to_deg(angle_difference(boat.physics.heading, bearing(p, b.pos)))
			var aim: float = bearing(p, _buoy.position) if _buoy != null else boat.physics.heading
			var cam: float = rad_to_deg(angle_difference(aim, bearing(p, b.pos)))
			(
				out
				. append(
					{
						"d": snappedf(p.distance_to(b.pos), 1.0),
						"off_bow_deg": snappedf(rel, 1.0),
						"off_camera_deg": snappedf(cam, 1.0),
						"state": int(b.state),
						"avoiding": b.avoiding,
					}
				)
			)
	_boat_log[what] = out


func result() -> Dictionary:
	var h: Array = []
	for e: Dictionary in lp.history:
		h.append({"kind": str(e["kind"]), "real_s": snappedf(float(e["real_s"]), 0.1)})
	return {"history": h, "boats": _boat_log, "night_spawned": _night_ais.size()}


func _fallbacks(t: float) -> void:
	var due: Array = [
		["dolphins_up", DOLPHINS_AT_S],
		["whale_blow", WHALE_AT_S],
		["bird_plunge", BIRDS_AT_S],
		["boat_ahead", BOAT_AT_S],
	]
	for d: Array in due:
		var wait: float = FALLBACK_S * (4.0 if String(d[0]) == "boat_ahead" else 1.0)
		if t >= float(d[1]) + wait and not has_mark(String(d[0])):
			push_warning("leg_encounters: %s not seen, marked anyway" % d[0])
			if _ai != null:
				_boat_log["ai_min_m"] = _ai_min
				_log_boats(String(d[0]), [_ai] as Array[AiBoat])
			mark(String(d[0]))


func _watch_dolphins() -> void:
	var bow: Vector2 = _ml.bow()
	for a: Animal in _ml.active():
		if a.species.id == &"dolphin" and a.airborne and a.xz().distance_to(bow) < 15.0:
			mark("dolphins_up")
			return


## The whale about 400 m off for the telephoto still (the ring narrowed for this run).
func _force_whale() -> void:
	mark("whale")
	_blows = _ml.fx.blow_count
	_with_config(func(c: EncounterConfig) -> void: c.whale_ring_m = WHALE_RING_M)
	if lp.force(&"whale"):
		var animals: Array = lp.current.get("animals", [])
		if not animals.is_empty():
			_whale = animals[0]
	_restore_config()


## The run's own tuning on a copy of the planner's config (restored after).
func _with_config(edit: Callable) -> void:
	_keep = lp.config
	var c: EncounterConfig = lp.config.duplicate()
	edit.call(c)
	lp.config = c


func _restore_config() -> void:
	if _keep != null:
		lp.config = _keep


## A feeding flock near the bow (a passing one is sent away and another forced, up to 6 times).
func _force_feeding_flock() -> void:
	mark("birds")
	_with_config(
		func(c: EncounterConfig) -> void:
			c.birds_ring_m = BIRDS_RING_M
			c.bow_cone_deg = BIRDS_CONE_DEG
	)
	_feed()
	_restore_config()


func _feed() -> void:
	for k: int in 6:
		if not lp.force(&"birds"):
			continue
		if lp.current.get("mode") == &"feed":
			_flock = int(lp.current["flock"])
			return
		_birds.end_flock(int(lp.current["flock"]))


func _watch_plunge(t: float) -> void:
	if t < BIRDS_AT_S + 8.0:
		return
	for b: Birds.Bird in _birds.group_birds(_flock):
		if b.plunge_t > 0.35 and b.plunge_t < 0.6:
			mark("bird_plunge")
			return


func _watch_boat() -> void:
	if not is_instance_valid(_ai):
		_ai = null
		return
	# Its closest approach: marked just after the distance stops falling.
	var d: float = _ai.pos.distance_to(boat.physics.pos)
	if d > _ai_min + 2.0 and _ai_min < 600.0:
		_log_boats("boat_ahead", [_ai] as Array[AiBoat])
		mark("boat_ahead")
	_ai_min = minf(_ai_min, d)


func _force_ball() -> void:
	mark("ball")
	_with_config(
		func(c: EncounterConfig) -> void:
			c.bait_ball_ring_m = BALL_RING_M
			c.bow_cone_deg = BIRDS_CONE_DEG
	)
	_ball_now()
	_restore_config()


func _ball_now() -> void:
	for k: int in 8:
		if lp.force(&"bait_ball"):
			_ball = lp.current.get("ball") as BaitBall
			return
		boat.physics.heading = wrapf(boat.physics.heading + PI / 4.0, 0.0, TAU)


## The boat `off_m` from the weather buoy, heading so that it lies `rad` off the bow; auto-sail
## on toward a far point along that heading.
## The boat `off_m` from the weather buoy on the side away from Port Calder (so the harbour's
## lights lie beyond the buoy at night), heading so that the buoy lies `rad` off the bow, at rest
## with the sails down.
func _to_buoy(off_m: float, rad: float) -> void:
	if _buoy == null:
		return
	var away: Vector2 = (_buoy.position - _pc).normalized()
	var p: Vector2 = _buoy.position + away * off_m
	var h: float = bearing(p, _buoy.position) - rad
	teleport(p, h)
	_stop()


func _stop() -> void:
	if boat.autopilot.enabled:
		boat.autopilot.toggle()
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	helm_on = true


## Two motorboats coming on toward the stopped boat at night, just either side of the buoy and
## within about 250 m (farther night lights fade out: #12's known glitch)
## (Traffic head_on_power; they keep clear of the stopped boat), so their lights (sidelights and
## steaming lights, bow-on) are in the view with the buoy's.
func _night_boats() -> void:
	var traffic: Traffic = world.get("traffic") as Traffic
	for rel: Dictionary in NIGHT_RUNS:
		var b: AiBoat = traffic.spawn_encounter(&"head_on_power", rel)
		if b != null:
			_night_ais.append(b)


## The night boats have come on for NIGHT_SEEN_S (both still well ahead, bow-on).
func _night_ai_in_view(t: float) -> bool:
	return t >= _night_from + NIGHT_SEEN_S


## The weather buoy's lamp is in a flash now (its characteristic and phase; lit at 22:00).
func _flash_on(t: float) -> bool:
	if _buoy == null:
		return true
	var ch: Dictionary = LightChar.parse(_buoy.light)
	var ph: float = Mark.phase_for(_buoy)
	return (
		LightChar.level_parsed(ch, t + ph, 0.0) > 0.5
		and LightChar.level_parsed(ch, t + ph + 0.25, 0.0) > 0.5
	)
