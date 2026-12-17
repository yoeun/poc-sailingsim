extends QualityScript
## ice_autosail (#18): auto-sail and passage mode in the Northern Sound's ice, behaviour only. The
## player's Cruise game rules (World.ice on, 12 kn from 315 degrees, the field warm-started with the
## fixed seed), the routes of tests/test_ice_autosail.gd. Part 1: a passage at x16 from open water
## at (700, 700) toward Ice Bay's dock runs until it stops (reason ice, 500 m before the field). A
## passage straight from the entrance would stop for the shoal after 65 to 145 m and never reach
## the ice, and it runs first because the shoal check reads the tide. Part 2: the boat goes back to
## Port Harlow's entrance, auto-sail on toward the dock, until it warns (ICE_AHEAD) and hands the
## helm over (ICE_HANDOVER). Then IceVisuals.update is timed with the camera in the field.
## Markers: start, passage_start, passage_stop, auto_start, ice_ahead, handover. Result:
## ice_handover (1/0), ice_handover_dist_m (the zone ahead on the course at the handover),
## ice_warn_dist_m, ice_contacts_auto (ice contacts while auto-sail was on), ice_hull_contacts,
## ice_passage_stop (1 = reason ice), ice_passage_dist_m, ice_step_ms (the mean of IceField.step's
## wall clock over the whole run), ice_step_max_ms, ice_visual_ms (the mean of IceVisuals.update's
## CPU time over VISUAL_FRAMES frames, the camera in the field).

enum Phase { PASSAGE, AUTO, DONE }

const REGION: StringName = &"northwest"
const START: Vector2 = Vector2(150.0, 630.0)  # Port Harlow's entrance (the region's start)
const START_HEADING_DEG: float = 160.0
const ICE_BAY: Vector2 = Vector2(2545.77, 2856.31)  # the dock
const PASSAGE_AT: Vector2 = Vector2(700.0, 700.0)  # open water off the inlet's mouth
const PASSAGE_FACTOR: int = 16
const PASSAGE_MAX_S: float = 1500.0
const HANDOVER_MAX_S: float = 2400.0
const VISUAL_FRAMES: int = 120
const DT: float = 1.0 / 60.0

var _f: IceField
var _passage: Passage
var _phase: Phase = Phase.PASSAGE
var _msgs: Array[Array] = []  # [text, boat pos, zone ahead (m)]
var _ice_auto: int = 0
var _ice_all: int = 0
var _hull: int = 0
var _stop: String = ""
var _stop_dist: float = -1.0
var _passage_t0: float = 0.0
var _step_us: float = 0.0
var _step_max_us: float = 0.0
var _steps: int = 0
var _visual_ms: float = -1.0
var _gap_before: float = INF  # the zone ahead on the course at the last tick with auto-sail on


func setup(parent: Node) -> void:
	RegionIndex.play_id = REGION
	open_water(parent, START_HEADING_DEG, true, true)
	RegionIndex.play_id = &""
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	_f = world.get("ice_field") as IceField
	_f.setup(world.get("region") as RegionData)  # fresh generators (World's warm start used some)
	_f.spawn_field()  # the fixed seed, now the wind is set
	_passage = world.get("passage") as Passage
	_passage.stopped.connect(_on_stopped)
	Events.message.connect(_on_message)
	Events.ice_contact.connect(_on_ice)
	Events.hull_contact.connect(_on_hull)
	mark("start")
	_begin_passage()


func tick(t: float) -> void:
	if _steps > 0:
		var us: float = float(_f.step_usec)
		_step_us += us
		_step_max_us = maxf(_step_max_us, us)
	_steps += 1
	if boat.autopilot.enabled:  # the zone ahead as auto-sail saw it, a step before its message
		_gap_before = _f.zone.first_on_line(
			boat.physics.pos,
			AutoIce.course_dir(boat.autopilot, boat.physics),
			1000.0,
			AutoIce.HALF_W_M
		)
	match _phase:
		Phase.PASSAGE:
			if not _passage.active or t >= PASSAGE_MAX_S:
				_end_passage(t)
		Phase.AUTO:
			if has_mark("handover") and t >= float(_marks.get("handover_t", 0.0)) + 2.0:
				_phase = Phase.DONE
				_time_visuals()
				finish()
			elif t >= HANDOVER_MAX_S:
				finish()


func result() -> Dictionary:
	var hand: Array[Array] = _texts(tr("ICE_HANDOVER"))
	var ahead: Array[Array] = _ahead()
	return {
		"ice_handover": 1.0 if hand.size() == 1 else 0.0,
		"ice_handover_dist_m": _gap(hand[0]) if hand.size() == 1 else -1.0,
		"ice_warn_dist_m": _gap(ahead[0]) if not ahead.is_empty() else -1.0,
		"ice_warnings": ahead.size(),
		"ice_contacts_auto": _ice_auto,
		"ice_contacts_all": _ice_all,
		"ice_hull_contacts": _hull,
		"ice_passage_stop": 1.0 if _stop == "ice" else 0.0,
		"ice_passage_reason": _stop,
		"ice_passage_dist_m": _stop_dist,
		"ice_step_ms": snappedf(_step_us / 1000.0 / maxf(float(_steps - 1), 1.0), 0.0001),
		"ice_step_max_ms": snappedf(_step_max_us / 1000.0, 0.001),
		"ice_visual_ms": _visual_ms,
		"ice_pieces": _f.pieces.size(),
		"ice_brash": _f.brash.size(),
		"ice_sail_s": float(_marks.get("handover_t", -1.0)) - float(_marks.get("auto_t", 0.0)),
	}


## Part 1: a passage at x16 from open water off the inlet's mouth. It runs first, at the start
## tide (the shoal check reads the tide: hours later it can stop for the shoal instead).
func _begin_passage() -> void:
	var dir: Vector2 = (ICE_BAY - PASSAGE_AT).normalized()
	teleport(PASSAGE_AT, atan2(dir.x, -dir.y))
	boat.physics.u = 3.0
	var ap: Autopilot = boat.autopilot
	ap.toggle()
	ap.set_destination(ICE_BAY, &"point")
	(world.get("full_chart") as FullChart).open()
	_passage.set_factor(PASSAGE_FACTOR)
	if _passage.can_start() != "":
		_stop = "refused: " + _passage.can_start()
		_phase = Phase.AUTO
		return
	_passage.start()
	mark("passage_start")


## The passage stopped: where, then part 2, auto-sail from the entrance.
func _end_passage(t: float) -> void:
	if _stop == "":
		_stop = "running"
	var ap: Autopilot = boat.autopilot
	var at: Vector2 = boat.physics.pos
	_stop_dist = _f.zone.first_on_line(
		at, (ap.destination - at).normalized(), 1000.0, AutoIce.HALF_W_M
	)
	if is_inf(_stop_dist):
		_stop_dist = -1.0
	mark("passage_stop")
	(world.get("full_chart") as FullChart).close()
	_passage.set_factor(1)
	Clock.passage_factor = 1
	if ap.enabled:
		ap.toggle()
	_msgs.clear()  # the passage's messages are not the auto-sail run's
	_phase = Phase.AUTO
	_marks["auto_t"] = t
	teleport(START, deg_to_rad(START_HEADING_DEG))
	ap.toggle()
	ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")
	mark("auto_start")


func _on_stopped(reason: StringName) -> void:
	_stop = String(reason)


func _on_message(text: String, _kind: StringName) -> void:
	_msgs.append([text, boat.physics.pos, _gap_before])
	if text == tr("ICE_HANDOVER") and not has_mark("handover"):
		_marks["handover_t"] = Clock.sim_time
		mark("handover")
	elif text.begins_with(tr("ICE_AHEAD").split("%d")[0]) and not has_mark("ice_ahead"):
		mark("ice_ahead")


func _on_ice(_kind: StringName, _speed: float, _damage: float) -> void:
	_ice_all += 1
	if boat.autopilot.enabled:
		_ice_auto += 1


func _on_hull(_speed: float, _hard: bool, _damage: float) -> void:
	_hull += 1


## IceVisuals.update's CPU time with the camera in the thickest part of the field (the piece with
## the most others within 100 m): the mean over VISUAL_FRAMES frames. The render itself (the GPU)
## is not in it; the headless run has no renderer to measure.
func _time_visuals() -> void:
	var vis: IceVisuals = world.get_node_or_null("IceVisuals") as IceVisuals
	if vis == null or _f.pieces.is_empty():
		return
	var best: Vector2 = _f.pieces[0].pos
	var most: int = -1
	for p: IcePiece in _f.pieces:
		var n: int = _f.pieces_within(p.pos, 100.0).size()
		if n > most:
			most = n
			best = p.pos
	var cam := Vector3(best.x, 4.0, best.y)
	vis.set_camera_position(cam)
	vis.update(cam, DT)  # one frame to size the buffers
	var t0: int = Time.get_ticks_usec()
	for i: int in VISUAL_FRAMES:
		vis.update(cam, DT)
	_visual_ms = snappedf(float(Time.get_ticks_usec() - t0) / 1000.0 / float(VISUAL_FRAMES), 0.0001)
	vis.set_camera_position(null)


func _texts(text: String) -> Array[Array]:
	var out: Array[Array] = []
	for m: Array in _msgs:
		if str(m[0]) == text:
			out.append(m)
	return out


func _ahead() -> Array[Array]:
	var out: Array[Array] = []
	var head: String = tr("ICE_AHEAD").split("%d")[0]
	for m: Array in _msgs:
		if str(m[0]).begins_with(head):
			out.append(m)
	return out


static func _gap(m: Array) -> float:
	var g: float = float(m[2])
	return -1.0 if is_inf(g) else snappedf(g, 0.1)
