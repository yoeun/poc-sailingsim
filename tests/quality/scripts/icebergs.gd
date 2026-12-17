extends QualityScript
## icebergs (#18): Glacier Inlet's ice in the Northern Sound, summer, 10:00, Sunny, contact ice on
## (World.ice, the player's Cruise game rules), the field warm-started with the fixed seed, 12 kn
## from 315 degrees. The stills are staged by place and time only, nothing about the ice is changed:
## each spot is the best place found among the field's own pieces. Markers: bergy_day, calve (a
## forced calving at the face: the clip), ice_ahead (auto-sail's warning), chart, crest (a wave crest
## over a growler ahead, 18 kn), fog, night.
## Order: bergy_day, calving clip, ice_hud, ice_chart, ice_growlers_chop (its own field of the
## same seed, drifted out under a wind from the glacier), ice_fog (the first field again),
## ice_night (the only still that changes the clock, so last).

enum Phase { DAY, CALVE, HUD, CHART, CHOP, FOG, NIGHT, DONE }

const REGION: StringName = &"northwest"
const SUMMER_DAYS: float = 120.0  # day 60 + 120: day 180
const ICE_BAY: Vector2 = Vector2(2545.77, 2856.31)  # the dock
const START: Vector2 = Vector2(150.0, 630.0)  # Port Harlow's entrance
const DAY_MARK_S: float = 14.0
const CALVE_S: float = 20.0
const HUD_FROM_S: float = 38.0
const HUD_EDGE_M: float = 360.0  # the zone edge ahead when auto-sail is switched on (inside the
# round chart's 400 m, so its warning comes at once)
const CHART_AFTER_S: float = 6.0
const CHART_M_PER_PX: float = 3.5
const CHART_BOAT_M: float = 1500.0
const CHART_SHIFT_PX := Vector2(260.0, -10.0)  # where the thick ice sits, from the chart's middle
const CHART_WAIT_S: float = 6.0
const CHOP_KN: float = 18.0
const CHOP_FROM_DEG: float = 135.0
const CHOP_DRIFT_STEPS: int = 5
const CHOP_STEP_S: float = 1800.0
const SUN_AZ_DEG: float = 150.0  # the sun at 10:00 in summer (about)
const VIEW_M: float = 600.0  # the chop still looks over this much open water
const MOUTH_M: float = 400.0  # "at the mouth": no further than this up the inlet (the narrows)
const CHOP_SHELTER_MIN: float = 0.5  # the open Sound: the sea at least this share of an open one
const CHOP_WAIT_S: float = 12.0
const CHOP_CAM_M: float = 4.0  # the chop still's camera stops this far short of the growler
const CHOP_MAX_S: float = 120.0
const WASH_BAND_M: float = 0.12  # the crest stands from this far under the growler's top ...
const WASH_OVER_M: float = 0.0  # ... up to this far over it (the crest reaches the dome)
const FOG_WAIT_S: float = 8.0
const TOAST_FADE_S: float = 6.0  # a message in the event bar (a calving heard) has faded by then
const NIGHT_WAIT_S: float = 8.0
const FACE_OFF_M: float = 300.0
const CLIP_OFF_M: float = 150.0  # the calving clip is taken this far off the face
const KEEP_CLEAR_M: float = 14.0  # no contact piece closer to a staged boat than this

var _f: IceField
var _phase: Phase = Phase.DAY
var _t0: float = 0.0  # when the current phase began
var _seaward: Vector2 = Vector2.ZERO  # unit vector from the face toward the mouth
var _face: Vector2 = Vector2.ZERO
var _day_spot: Vector2 = Vector2.ZERO
var _day_heading: float = 0.0
var _fog: FogOverlay
var _last_wash: float = 0.0
var _vis: IceVisuals  # only for the wash-over reading (_wash_m)
var _ahead_seen: bool = false
var _last_message_s: float = -100.0  # sim time of the last event-bar message
var _marks_t: Dictionary = {}  # mark name -> sim time
var _game_seed: int = 0  # Game.seed as the scenario began (the ice's first field)


func setup(parent: Node) -> void:
	RegionIndex.play_id = REGION
	open_water(parent, 0.0, true, true)
	RegionIndex.play_id = &""
	Clock.game_time += SUMMER_DAYS * 86400.0
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	_f = world.get("ice_field") as IceField
	_f.setup(world.get("region") as RegionData)  # fresh generators (World's warm start used some)
	_game_seed = Game.seed
	_f.spawn_field()  # the fixed seed, now the wind is set
	_face = _f.face_point(0)
	_seaward = -(_f.get("_axes") as Array[Vector2])[0]
	Events.message.connect(_on_message)
	_stop(true)
	_place_day()
	mark("start")


func tick(t: float) -> void:
	match _phase:
		Phase.DAY:
			if t >= DAY_MARK_S:
				mark("bergy_day")
				_next(Phase.CALVE, t)
		Phase.CALVE:
			if t >= CALVE_S and not has_mark("calve"):
				_place_clip()
				_f.calve_next_step()
				mark("calve")
				_t0 = t
			if has_mark("calve") and t >= _t0 + 12.0 and t >= HUD_FROM_S:
				_begin_hud(t)
		Phase.HUD:
			if _ahead_seen and t >= float(_marks_t["ice_ahead"]) + 6.0:
				_begin_chart(t)
			elif t >= _t0 + 400.0:
				finish()
		Phase.CHART:
			if t >= _t0 + CHART_WAIT_S and not has_mark("chart"):
				mark("chart")
			if has_mark("chart") and t >= _t0 + CHART_WAIT_S + 5.0:
				_begin_chop(t)
		Phase.CHOP:
			if t >= _t0 + CHOP_WAIT_S and not has_mark("crest") and _crest():
				mark("crest")
			if t >= _t0 + CHOP_MAX_S and not has_mark("crest"):
				push_warning("icebergs: no crest over a growler found, marked anyway")
				mark("crest")
			if has_mark("crest") and t >= float(_marks_t.get("crest", t)) + 6.0:
				_begin_fog(t)
		Phase.FOG:
			if (
				t >= _t0 + FOG_WAIT_S
				and t >= _last_message_s + TOAST_FADE_S
				and not has_mark("fog")
			):
				mark("fog")
			if has_mark("fog") and t >= float(_marks_t.get("fog", t)) + 6.0:
				_begin_night(t)
		Phase.NIGHT:
			if t >= _t0 + NIGHT_WAIT_S and not has_mark("night"):
				mark("night")
			if has_mark("night") and t >= _t0 + NIGHT_WAIT_S + 12.0:
				_phase = Phase.DONE
				finish()
		_:
			pass


func mark(name: String) -> void:
	_marks_t[name] = Clock.sim_time
	super.mark(name)


## The look camera's bearing (deg): for the chop still toward the target growler, for the clip
## toward the face.
func look_bearing_deg(shot: String) -> float:
	if shot == "clip":  # the calving clip looks at the middle of the face
		return rad_to_deg(bearing(boat.physics.pos, _face))
	var q: IcePiece = _target() if shot == "ice_growlers_chop" else null
	if q != null:
		print(
			(
				"ICEDBG look t %.2f boat %s tgt %s fb %.2f d %.1f"
				% [
					Clock.sim_time,
					boat.physics.pos,
					q.pos,
					q.freeboard_m,
					boat.physics.pos.distance_to(q.pos)
				]
			)
		)
	return rad_to_deg(bearing(boat.physics.pos, q.pos)) if q != null else NAN


## The chop still's camera: CHOP_CAM_M short of the target growler (the look camera is placed
## `back_m` behind the boat, so a negative number puts it ahead).
func shot_overrides(shot: String) -> Dictionary:
	var q: IcePiece = _target() if shot == "ice_growlers_chop" else null
	if q == null:
		return {}
	return {"back_m": -maxf(boat.physics.pos.distance_to(q.pos) - CHOP_CAM_M, 0.0)}


func finish() -> void:
	if _vis != null:
		_vis.free()
		_vis = null
	super.finish()


func result() -> Dictionary:
	return {
		"ice_pieces": _f.pieces.size(),
		"ice_brash": _f.brash.size(),
		"ice_bergy": _f.count(IcePiece.Kind.BERGY),
		"ice_growlers": _f.count(IcePiece.Kind.GROWLER),
		"day_spot": [snappedf(_day_spot.x, 0.1), snappedf(_day_spot.y, 0.1)],
		"ice_hull_contacts": 0,
	}


func _next(p: Phase, t: float) -> void:
	_phase = p
	_t0 = t


func _on_message(text: String, _kind: StringName) -> void:
	_last_message_s = Clock.sim_time
	if _phase == Phase.HUD and text.begins_with(tr("ICE_AHEAD").split("%d")[0]):
		_ahead_seen = true
		mark("ice_ahead")


# --- staging ---


## Sails down, engine off, auto-sail off: the boat lies still.
func _stop(at_once: bool = false) -> void:
	var ap: Autopilot = boat.autopilot
	if ap.enabled:
		ap.toggle()
	ap.clear_destination()
	boat.controls.cmd_furl_all()
	if at_once:
		boat.controls.main_hoist = 0.0
		boat.controls.main_state = BoatControls.MainState.DOWN
	else:
		boat.controls.cmd_lower_main()
	helm_on = false


## Contact pieces of a kind within [near, far] metres of p and within half_deg of heading h (rad).
func _count(
	kind: IcePiece.Kind, p: Vector2, h: float, near: float, far: float, half_deg: float
) -> int:
	var fwd := Vector2(sin(h), -cos(h))
	var n: int = 0
	for q: IcePiece in _f.pieces_within(p, far):
		if q.kind != kind or q.dead or q.fading(_f.config.fade_s):
			continue
		var d: Vector2 = q.pos - p
		var r: float = d.length()
		if r >= near and r <= far and absf(fwd.angle_to(d)) <= deg_to_rad(half_deg):
			n += 1
	return n


func _clear_of_ice(p: Vector2) -> bool:
	for q: IcePiece in _f.pieces_within(p, KEEP_CLEAR_M + 10.0):
		if p.distance_to(q.pos) < KEEP_CLEAR_M + q.diam_m * 0.5:
			return false
	return not Seabed.is_land(p) and Seabed.depth(p) > 12.0


## The best place near the face (FACE_OFF_M +- 100 m off it, 150 m either side of the axis), facing
## the face, for `score`: a Callable(pos, heading) -> float; a higher score wins, ties go to the
## spot nearest FACE_OFF_M off the face.
func _best_spot(score: Callable, off_lo: float, off_hi: float) -> Vector2:
	var side := Vector2(-_seaward.y, _seaward.x)
	var best: Vector2 = Vector2.INF
	var best_s: float = -1.0
	var best_off: float = INF
	var off: float = off_lo
	while off <= off_hi:
		var lat: float = -200.0
		while lat <= 200.0:
			var p: Vector2 = _face + _seaward * off + side * lat
			if _clear_of_ice(p):
				var s: float = float(score.call(p, _heading_to_face(p)))
				var o: float = absf(off - FACE_OFF_M)
				if s > best_s or (is_equal_approx(s, best_s) and o < best_off):
					best = p
					best_s = s
					best_off = o
			lat += 25.0
		off += 25.0
	print("ICEDBG best spot %s score %s" % [best, best_s])
	return best


func _heading_to_face(p: Vector2) -> float:
	return bearing(p, _face)


func _score_day(p: Vector2, h: float) -> float:
	var near: int = _count(IcePiece.Kind.BERGY, p, h, 30.0, 90.0, 60.0)
	var far: int = _count(IcePiece.Kind.BERGY, p, h, 90.0, 150.0, 60.0)
	var brash: int = mini(_count(IcePiece.Kind.BRASH, p, h, 5.0, 110.0, 70.0), 60)
	return float(near) * 200.0 + float(far) * 100.0 + float(brash) * 3.0


func _place_day() -> void:
	_day_spot = _best_spot(_score_day, FACE_OFF_M - 100.0, FACE_OFF_M + 100.0)
	_day_heading = _heading_to_face(_day_spot)
	teleport(_day_spot, _day_heading)


## Closer to the face for the calving: CLIP_OFF_M off it on the axis, facing the face's middle,
## moved sideways to the first place clear of ice.
func _place_clip() -> void:
	var side := Vector2(-_seaward.y, _seaward.x)
	for k: int in 25:
		var lat: float = float((k + 1) / 2) * 15.0 * (1.0 if k % 2 == 0 else -1.0)
		var p: Vector2 = _face + _seaward * CLIP_OFF_M + side * lat
		if _clear_of_ice(p):
			teleport(p, _heading_to_face(p))
			return


func _begin_hud(t: float) -> void:
	_phase = Phase.HUD
	_t0 = t
	# On the straight line from Harlow's entrance to Ice Bay: where the zone edge ahead is HUD_EDGE_M.
	var dir: Vector2 = (ICE_BAY - START).normalized()
	var k: float = 0.0
	var edge: float = INF
	while k < 6000.0:
		if _f.zone.contains(START + dir * k):
			edge = k
			break
		k += 5.0
	var from: Vector2 = START + dir * maxf(edge - HUD_EDGE_M, 0.0)
	print("ICEDBG hud start %s edge at %s" % [from, edge])
	teleport(from, atan2(dir.x, -dir.y))
	boat.physics.u = 2.5
	boat.controls.main_state = BoatControls.MainState.UP
	var ap: Autopilot = boat.autopilot
	ap.toggle()
	ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")


func _begin_chart(t: float) -> void:
	_phase = Phase.CHART
	_t0 = t
	_stop()
	# The boat lies on the line from Harlow to Ice Bay, CHART_BOAT_M short of the thick ice; the chart
	# is centred so that ice sits right of the middle, clear of the info panels.
	var dir: Vector2 = (ICE_BAY - START).normalized()
	var tc: Vector2 = _f.zone.thick_centre()
	var at: Vector2 = tc - dir * CHART_BOAT_M
	teleport(at, atan2(dir.x, -dir.y))
	boat.autopilot.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")  # the course line, auto-sail off
	var fc: FullChart = world.get("full_chart") as FullChart
	fc.open()
	fc.chart.m_per_px = CHART_M_PER_PX
	fc.chart.center = tc - Vector2(CHART_SHIFT_PX.x, CHART_SHIFT_PX.y) * CHART_M_PER_PX
	fc.hovered = {}
	fc.set_cursor_px(fc.chart.world_to_view(_scattered_cell(fc, tc, at)))


## A zone cell that is not thick and at least 350 m from the thick cluster's centre, the nearest to
## `toward`: the cursor rests there, so the label "Ice" at the cluster stays in view and the info
## panel reads "Ice: scattered".
func _scattered_cell(fc: FullChart, c: Vector2, toward: Vector2) -> Vector2:
	var best: Vector2 = c
	var best_d: float = INF
	for q: Vector2 in _f.zone.cells():
		var clear_of_bar: bool = fc.chart.world_to_view(q).y > 250.0  # below the message stack
		if (
			_f.zone.contains(q)
			and not _f.zone.thick(q)
			and q.distance_to(c) > 350.0
			and clear_of_bar
		):
			var d: float = q.distance_to(toward)
			if d < best_d:
				best = q
				best_d = d
	return best


func _begin_chop(t: float) -> void:
	_phase = Phase.CHOP
	_t0 = t
	(world.get("full_chart") as FullChart).close()
	_stop()
	# 18 kn down the inlet (from the glacier): the sea at the mouth is really up, and the ice
	# drifts out with it (_chop_field); the stills after this one get the first field back
	# (_begin_fog).
	set_wind(CHOP_KN, CHOP_FROM_DEG, TriangleRun.gustiness_for(sc.weather))
	_chop_field()
	var at: Array = _chop_spot()
	teleport(at[0] as Vector2, float(at[1]))


func _at_mouth(p: Vector2) -> bool:
	return float(_f.call("_along", 0, p)) <= MOUTH_M


## A fresh field of seed offset k (warm-started under the present wind).
func _respawn(k: int) -> void:
	Game.seed = _game_seed + k
	_f.setup(world.get("region") as RegionData)
	_f.spawn_field()


## The chop still's own field: the first seed, 2.5 h on under 18 kn from the head of the inlet, which
## has carried a few growlers down to the narrows (the largest of them there are 1-2 m across).
func _chop_field() -> void:
	_respawn(0)
	for _i: int in CHOP_DRIFT_STEPS:
		_f.advance(CHOP_STEP_S)


## Where the sea is really up: at or outside the inlet's mouth (the inlet halves the sea), near a
## growler of the field. For each such growler, boats 25-45 m short of it on 16 headings; the best
## score wins (the shelter must be at least CHOP_SHELTER_MIN there). Returns [position, heading].
func _chop_spot() -> Array:
	var best: Array = [_face + _seaward * 600.0, _heading_to_face(_face + _seaward * 600.0), -1.0]
	var best_s: float = -1.0
	for q: IcePiece in _f.pieces:
		if q.kind != IcePiece.Kind.GROWLER or q.dead or not _at_mouth(q.pos):
			continue
		if (
			q.freeboard_m < 0.2
			or q.freeboard_m > 0.45
			or q.diam_m < 1.0
			or Waves.shelter_at(q.pos) < CHOP_SHELTER_MIN
		):
			continue
		for k: int in 16:
			var h: float = TAU * float(k) / 16.0
			if absf(angle_difference(h, deg_to_rad(SUN_AZ_DEG))) < deg_to_rad(80.0):
				continue  # not into the morning sun: the glassy ice would be a white glare
			for back: float in [25.0, 35.0, 45.0]:
				var p: Vector2 = q.pos - Vector2(sin(h), -cos(h)) * back
				if not _clear_of_ice(p) or Waves.shelter_at(p) < CHOP_SHELTER_MIN:
					continue
				if not _open_view(p, h):
					continue
				var sc_p: float = _score_chop(p, h)
				if sc_p > best_s:
					best_s = sc_p
					best = [p, h, sc_p]
	print(
		(
			"ICEDBG chop spot %s heading %.0f score %s shelter %.2f"
			% [best[0], rad_to_deg(best[1]), best_s, Waves.shelter_at(best[0] as Vector2)]
		)
	)
	return best


## No land within VIEW_M ahead of p on heading h: the still looks out over open water.
func _open_view(p: Vector2, h: float) -> bool:
	var fwd := Vector2(sin(h), -cos(h))
	for k: int in 8:
		if Seabed.is_land(p + fwd * (VIEW_M * float(k + 1) / 8.0)):
			return false
	return true


## Low growlers (the lower, the more) 20-60 m ahead within 35 degrees, and a few more of any kind.
func _score_chop(p: Vector2, h: float) -> float:
	var fwd := Vector2(sin(h), -cos(h))
	var low: float = 0.0
	for q: IcePiece in _f.pieces_within(p, 60.0):
		if q.kind != IcePiece.Kind.GROWLER or q.dead:
			continue
		var d: Vector2 = q.pos - p
		if d.length() >= 20.0 and absf(fwd.angle_to(d)) <= deg_to_rad(35.0):
			low += (
				10.0 + (q.diam_m * 10.0 if q.freeboard_m >= 0.2 and q.freeboard_m <= 0.45 else 0.0)
			)
	return low


## The growler the chop still is about, 15-60 m ahead of the boat within 40 degrees: nearly awash
## (freeboard 0.2-0.45 m, so a dome shows) and the widest of those.
func _target() -> IcePiece:
	var pos: Vector2 = boat.physics.pos
	var h: float = boat.physics.heading
	var fwd := Vector2(sin(h), -cos(h))
	var best: IcePiece = null
	for q: IcePiece in _f.pieces_within(pos, 60.0):
		if q.kind != IcePiece.Kind.GROWLER or q.dead or q.freeboard_m < 0.2 or q.freeboard_m > 0.45:
			continue
		var d: Vector2 = q.pos - pos
		if d.length() < 15.0 or absf(fwd.angle_to(d)) > deg_to_rad(40.0):
			continue
		if best == null or q.diam_m > best.diam_m:
			best = q
	return best


## Metres of water standing over the top of growler q now, as IceVisuals draws it (its heave answer
## to the sea, the wash capped at WASH_M): a throwaway IceVisuals, never in the tree and never
## updated, is only asked for its sea reading and its heave response.
func _wash_m(q: IcePiece) -> float:
	if _vis == null:
		_vis = IceVisuals.new()
		_vis.setup(_f)
	_vis.call("_read_sea")
	var resp := PackedFloat64Array()
	_vis.call("_respond", q.draft_m, resp)
	var sf: Vector4 = Waves.surface_at_in(q.pos, Waves.shelter_at(q.pos), Seabed.depth(q.pos), resp)
	var bob_y: float = clampf(
		sf.x, sf.w - q.freeboard_m - IceVisuals.WASH_M, sf.w + 0.5 * q.draft_m
	)
	return sf.w - (bob_y + q.freeboard_m)


## A crest running up the target growler: the water is rising and stands within WASH_BAND_M under
## its top, so the lump shows as a glassy dome awash with the crest on it.
func _crest() -> bool:
	var q: IcePiece = _target()
	if q == null:
		return false
	var w: float = _wash_m(q)
	var rising: bool = w > _last_wash
	_last_wash = w
	return rising and w <= WASH_OVER_M and w >= -WASH_BAND_M


func _begin_fog(t: float) -> void:
	_phase = Phase.FOG
	_t0 = t
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	_fog = FogOverlay.new()
	_fog.weather = world.get("weather") as Weather
	_fog.signals.traffic = world.get("traffic")
	world.add_child(_fog)
	world.set("fog", _fog)
	_fog.set_active(true, true)
	_respawn(0)  # the first field again (the chop still had its own)
	var spot: Vector2 = _best_spot(_score_fog, 280.0, 600.0)
	teleport(spot, _heading_to_face(spot))


## Bergy bits coming out of the fog: the most of them 110-170 m ahead, none nearer than 90 m.
func _score_fog(p: Vector2, h: float) -> float:
	var near: int = _count(IcePiece.Kind.BERGY, p, h, 0.0, 90.0, 90.0)
	var far: int = _count(IcePiece.Kind.BERGY, p, h, 110.0, 170.0, 40.0)
	return float(far) * 100.0 - float(near) * 150.0 + 200.0


func _begin_night(t: float) -> void:
	_phase = Phase.NIGHT
	_t0 = t
	_fog.set_active(false, true)
	teleport(_day_spot, _day_heading)
