class_name AudioDirector
extends Node
## The continuous sound of the World (#58): wind, water, sails, engine, anchor chain and
## windlass, rain, surf, gulls and music, each a looping player whose volume follows a target
## computed from simulation values (apparent wind, STW, heel, sea state, luff, throttle, rain)
## with 0.3 s smoothing; the mix rules (alarms duck Music and Ambience, the chart and menus
## lower Ambience, passage mode keeps only Ambience); and the one-shot cues wired to their
## events (Cues.play). Levels come from audio/cue_table.tres. Created by world.gd; every
## reference may be null (tests set only what they need and call update_targets / tick).

const KN: float = 0.514444
const SILENT_DB: float = -80.0
const SMOOTH_S: float = 0.3  # layer volumes follow their targets with this time constant
## Wind (Ambience): light full at 5 kn AWS, strong full at 30 kn (equal-power crossfade),
## rigging whistle from 25 kn, full at 35 kn; pitch +0..10 % over 0..40 kn.
const WIND_LIGHT_FULL_KN: float = 5.0
const WIND_STRONG_FULL_KN: float = 30.0
const WIND_TOP_KN: float = 40.0
const WHISTLE_FROM_KN: float = 25.0
const WHISTLE_FULL_KN: float = 35.0
const WIND_PITCH_GAIN: float = 0.10
## Water (Boat): bow wave silent under 0.5 kn STW, full at 7 kn; wake fizz from 5 kn.
const BOW_FROM_KN: float = 0.5
const BOW_FULL_KN: float = 7.0
const RUSH_FULL_KN: float = 8.0
const FIZZ_FROM_KN: float = 5.0
const FIZZ_FULL_KN: float = 8.0
## #135: hull rush and wake fizz keep growing above their full speed, up to OVER_GAIN more
## (+4 dB) at OVER_FULL_KN (a Cruise game's boosted speeds); up to the full speed as before.
const OVER_FULL_KN: float = 13.0
const OVER_GAIN: float = 0.585
const SLAP_HEEL_FULL_DEG: float = 25.0
const SURF_RANGE_M: float = 600.0
## Sails: flutter by luff factor (scaled in by AWS up to LUFF_AWS_FULL_KN); flogging cracks
## every 0.2-0.6 s while a sail luffs hard in more than 15 kn AWS.
const LUFF_AWS_FULL_KN: float = 8.0
const FLOG_AWS_KN: float = 15.0
const FLOG_LUFF: float = 0.6
const FLOG_GAP_S := Vector2(0.2, 0.6)
const WINCH_CLICK_S: float = 0.15
const FURLER_GAP_S: float = 1.1
const ACTIVE_HOLD_S: float = 0.25  # a sheet, the rode or the windlass counts as moving this long
## Engine: pitch 0.8-1.4 over idle..max rpm, volume by throttle. #86: a fouled propeller
## labours (EmergencyConfig labour_pitch and labour_gain).
const ENGINE_PITCH := Vector2(0.8, 1.4)
const ENGINE_IDLE_GAIN: float = 0.55
## Issue #86: the fire's crackle from the companionway, louder as the smoke thickens.
const FIRE_GAIN := Vector2(0.45, 1.0)
const FIRE_PITCH: float = 0.55
const GULL_RANGE_M: float = 80.0
const GULL_GAP_S: float = 4.0
const GULL_CHANCE: float = 0.5  # per check, once the gap has passed
const GULL_CHECK_S: float = 0.5
const THUNDER_REF_M: float = 500.0  # thunder at full level within this distance
const THUNDER_NEAR_M: float = 1500.0  # nearer than this: the cracking variant
const THUNDER_MIN_DB: float = -30.0
const CALVING_RUMBLE_DB: float = -12.0  # a calving is a low rumble, not a storm
## Music: tense layer crossfades in 8 s, a track change (and the start) fades over 20 s.
const MUSIC_TENSE_FADE_S: float = 8.0
const MUSIC_TRACK_FADE_S: float = 20.0
## Mix rules (bus MixGain offsets, dB).
const DUCK_MUSIC_DB: float = -12.0
const DUCK_AMBIENCE_DB: float = -6.0
const DUCK_RELEASE_S: float = 0.3
const OVERLAY_AMBIENCE_DB: float = -6.0  # the chart or a menu is open
const PASSAGE_AMBIENCE_DB: float = -10.0
const OFFSET_RATE_DB_S: float = 150.0
const MIX_BUSES: Array[StringName] = [&"Music", &"Ambience", &"Boat"]
## Layer -> where its player sits: &"2d", or a point on the boat (boat-local, m; bow = -Z).
const LAYERS: Dictionary = {
	&"wind_light": &"2d",
	&"wind_strong": &"2d",
	&"rigging_whistle": &"2d",
	&"bow_wave": &"bow",
	&"hull_rush": &"mid",
	&"water_slap": &"mid",
	&"wake_fizz": &"stern",
	&"surf": &"world",
	&"sail_luff_main": &"main",
	&"sail_luff_jib": &"jib",
	&"engine": &"stern",
	&"fire": &"cabin",
	&"rain_deck": &"2d",
	&"rain_sea": &"2d",
	&"chain_run": &"bow",
	&"windlass": &"bow",
	&"music_calm": &"2d",
	&"music_tense": &"2d",
}

var table: CueTable
var boat: PlayerBoat
var physics: BoatPhysics
var controls: BoatControls
var motor: Motor
var anchor: Anchor
var grounding: Grounding
var weather: Weather
var birds: Birds
var shallow_alarm: ShallowAlarm
var squalls: Squalls
var full_chart: FullChart
var pause_menu: PauseMenu
## (boat pos Vector2) -> Vector3: the nearest point of any reef surf band, Vector3.INF = none.
## Issue #91 provides the surf bands; until then there is no surf.
var surf_source: Callable = Callable()
## Issue #18: the ice field, for the calving rumble (set_ice_field).
var ice_field: IceField
var passage: bool = false  # passage mode (#80 calls set_passage on started / stopped)
var ambience_only: bool = false  # #76: the main menu's background plays only Ambience

var _targets: Dictionary = {}  # layer -> target dB
var _levels: Dictionary = {}  # layer -> smoothed linear gain (of the full level)
var _pitch: Dictionary = {}  # layer -> pitch scale
var _players: Dictionary = {}  # layer -> AudioStreamPlayer / AudioStreamPlayer3D
var _offsets: Dictionary = {&"Music": 0.0, &"Ambience": 0.0, &"Boat": 0.0}
var _alarm_hold: float = 0.0
var _rng := RandomNumberGenerator.new()
var _prev: Dictionary = {}  # last seen main_sheet, jib_sheet, jib_furl, rode_out
var _hold: Dictionary = {&"trim": 0.0, &"chain": 0.0, &"windlass": 0.0}
var _winch_t: float = 0.0
var _furler_t: float = 0.0
var _flog_t: Dictionary = {&"main": 0.0, &"jib": 0.0}
var _gull_since: float = GULL_GAP_S
var _gull_check: float = 0.0
var _surf_point: Vector3 = Vector3.INF


func _init() -> void:
	name = "AudioDirector"
	process_mode = Node.PROCESS_MODE_ALWAYS
	table = load(Cues.TABLE_PATH) as CueTable
	for layer: StringName in LAYERS:
		_targets[layer] = SILENT_DB
		_levels[layer] = 0.0
		_pitch[layer] = 1.0


func _ready() -> void:
	if boat != null:
		physics = boat.physics if physics == null else physics
		controls = boat.controls if controls == null else controls
		motor = boat.motor if motor == null else motor
		anchor = boat.anchor if anchor == null else anchor
	_make_players()
	_connect()


func _exit_tree() -> void:
	_disconnect()
	set_ice_field(null)
	for bus: StringName in MIX_BUSES:
		_apply_offset(bus, 0.0)


func set_passage(on: bool) -> void:
	passage = on


## The target volume of a continuous layer (dB, SILENT_DB = off). Tests read it.
func layer_volume_db(layer: StringName) -> float:
	return float(_targets.get(layer, SILENT_DB))


## The current mix offset on a bus (dB): alarm ducking, chart and menus, passage mode.
func mix_offset_db(bus: StringName) -> float:
	return float(_offsets.get(bus, 0.0))


func _process(delta: float) -> void:
	tick(delta)


## One audio frame (real seconds): targets, smoothing, one-shot triggers, the bus offsets.
func tick(dt: float) -> void:
	update_targets()
	_smooth(dt)
	_triggers(dt)
	_update_mix(dt)


# --- targets ---


## Computes every layer's target volume and pitch from the simulation now.
func update_targets() -> void:
	var a: Dictionary = {}
	for layer: StringName in LAYERS:
		a[layer] = 0.0
	if physics != null:
		_wind_targets(a)
		_water_targets(a)
		_sail_targets(a)
	_engine_target(a)
	_fire_target(a)
	if weather != null:
		a[&"rain_deck"] = clampf(weather.rain, 0.0, 1.0)
		a[&"rain_sea"] = clampf(weather.rain, 0.0, 1.0)
	_surf_target(a)
	a[&"chain_run"] = 1.0 if float(_hold[&"chain"]) > 0.0 else 0.0
	a[&"windlass"] = 1.0 if float(_hold[&"windlass"]) > 0.0 else 0.0
	var stormy: bool = weather != null and weather.is_stormy()
	a[&"music_calm"] = 0.0 if passage else 1.0
	a[&"music_tense"] = 1.0 if stormy and not passage else 0.0
	if passage or ambience_only:
		for layer: StringName in LAYERS:
			var cue: CueDef = _cue(layer)
			if cue != null and cue.bus != &"Ambience":
				a[layer] = 0.0
	for layer: StringName in LAYERS:
		_targets[layer] = _gain_db(layer, float(a[layer]))


func _wind_targets(a: Dictionary) -> void:
	var aws: float = physics.aws / KN
	var x: float = clampf(
		(aws - WIND_LIGHT_FULL_KN) / (WIND_STRONG_FULL_KN - WIND_LIGHT_FULL_KN), 0.0, 1.0
	)
	a[&"wind_light"] = clampf(aws / WIND_LIGHT_FULL_KN, 0.0, 1.0) * cos(x * PI * 0.5)
	a[&"wind_strong"] = sin(x * PI * 0.5)
	a[&"rigging_whistle"] = clampf(
		(aws - WHISTLE_FROM_KN) / (WHISTLE_FULL_KN - WHISTLE_FROM_KN), 0.0, 1.0
	)
	var p: float = 1.0 + WIND_PITCH_GAIN * clampf(aws / WIND_TOP_KN, 0.0, 1.0)
	for layer: StringName in [&"wind_light", &"wind_strong", &"rigging_whistle"]:
		_pitch[layer] = p


func _water_targets(a: Dictionary) -> void:
	var stw: float = physics.shown_stw / KN  # #135: the speed the player sees
	var over: float = (
		OVER_GAIN * clampf((stw - RUSH_FULL_KN) / (OVER_FULL_KN - RUSH_FULL_KN), 0.0, 1.0)
	)
	a[&"bow_wave"] = clampf((stw - BOW_FROM_KN) / (BOW_FULL_KN - BOW_FROM_KN), 0.0, 1.0)
	a[&"hull_rush"] = clampf((stw - BOW_FROM_KN) / (RUSH_FULL_KN - BOW_FROM_KN), 0.0, 1.0) + over
	a[&"wake_fizz"] = clampf((stw - FIZZ_FROM_KN) / (FIZZ_FULL_KN - FIZZ_FROM_KN), 0.0, 1.0) + over
	var heel: float = clampf(absf(rad_to_deg(physics.heel)) / SLAP_HEEL_FULL_DEG, 0.0, 1.0)
	a[&"water_slap"] = clampf(0.5 * Waves.sea_scale, 0.0, 1.0) * (0.6 + 0.4 * heel)


func _sail_targets(a: Dictionary) -> void:
	var wind: float = clampf(physics.aws / KN / LUFF_AWS_FULL_KN, 0.0, 1.0)
	a[&"sail_luff_main"] = luff_amount(&"main") * wind
	a[&"sail_luff_jib"] = luff_amount(&"jib") * wind


## How much a sail luffs (0..1): its luff factor times how much of it is set.
func luff_amount(sail: StringName) -> float:
	if physics == null:
		return 0.0
	if sail == &"main":
		if physics.main_hoist <= 0.05:
			return 0.0
		var lf: float = 1.0 if not physics.main_lift_enabled else _luff(physics.main_aoa)
		return lf * physics.main_hoist
	if physics.jib_furl <= 0.05:
		return 0.0
	return _luff(physics.jib_aoa) * physics.jib_furl


static func _luff(aoa: float) -> float:
	return CloseSails.luff_factor(aoa)


func _engine_target(a: Dictionary) -> void:
	if motor == null or motor.state != Motor.State.RUNNING:
		return
	a[&"engine"] = lerpf(ENGINE_IDLE_GAIN, 1.0, absf(motor.throttle))
	var span: float = maxf(motor.cfg.max_rpm - motor.cfg.idle_rpm, 1.0)
	var r: float = clampf((motor.rpm() - motor.cfg.idle_rpm) / span, 0.0, 1.0)
	_pitch[&"engine"] = lerpf(ENGINE_PITCH.x, ENGINE_PITCH.y, r)
	if motor.prop_fouled:
		var ec: EmergencyConfig = _emergency_cfg()
		if ec != null:
			_pitch[&"engine"] *= ec.labour_pitch
			a[&"engine"] = float(a[&"engine"]) * ec.labour_gain


func _emergency_cfg() -> EmergencyConfig:
	var e: Emergencies = boat.emergencies if boat != null else null
	return e.cfg if e != null else load(Emergencies.CONFIG_PATH) as EmergencyConfig


func _fire_target(a: Dictionary) -> void:
	_pitch[&"fire"] = FIRE_PITCH
	var e: Emergencies = boat.emergencies if boat != null else null
	if e != null and e.fire_burning():
		a[&"fire"] = lerpf(FIRE_GAIN.x, FIRE_GAIN.y, e.fire_density())


func _surf_target(a: Dictionary) -> void:
	_surf_point = Vector3.INF
	if not surf_source.is_valid() or physics == null:
		return
	var q: Variant = surf_source.call(physics.pos)
	if not (q is Vector3) or q == Vector3.INF:
		return
	var p: Vector3 = q
	var d: float = Vector2(p.x, p.z).distance_to(physics.pos)
	if d <= SURF_RANGE_M:
		_surf_point = p
		a[&"surf"] = clampf(1.0 - d / SURF_RANGE_M, 0.0, 1.0)


func _gain_db(layer: StringName, g: float) -> float:
	var cue: CueDef = _cue(layer)
	if cue == null or g <= 0.001:
		return SILENT_DB
	return maxf(cue.volume_db + linear_to_db(g), SILENT_DB)


func _cue(layer: StringName) -> CueDef:
	return table.get_cue(layer) if table != null else null


# --- players ---


func _make_players() -> void:
	for layer: StringName in LAYERS:
		var cue: CueDef = _cue(layer)
		if cue == null or cue.streams.is_empty():
			continue
		var where: StringName = LAYERS[layer]
		var p: Node
		if where == &"2d" or (boat == null and where != &"world"):
			p = AudioStreamPlayer.new()
			add_child(p)
		else:
			var p3 := AudioStreamPlayer3D.new()
			p3.unit_size = cue.unit_size
			p3.max_distance = maxf(cue.unit_size * 60.0, SURF_RANGE_M * 1.5)
			if where == &"world" or boat == null:
				add_child(p3)
			else:
				boat.add_child(p3)
				p3.position = _points()[where]
			p = p3
		p.name = "Layer_" + String(layer)
		p.set(&"stream", cue.streams[0])
		p.set(&"bus", cue.bus)
		p.set(&"volume_db", SILENT_DB)
		_players[layer] = p


func _smooth(dt: float) -> void:
	for layer: StringName in LAYERS:
		var target: float = float(_targets[layer])
		var cue: CueDef = _cue(layer)
		var full: float = cue.volume_db if cue != null else 0.0
		var g_target: float = 0.0 if target <= SILENT_DB else db_to_linear(target - full)
		var tau: float = SMOOTH_S
		if layer == &"music_tense":
			tau = MUSIC_TENSE_FADE_S / 3.0
		elif layer == &"music_calm":
			tau = MUSIC_TRACK_FADE_S / 3.0
		var g: float = float(_levels[layer])
		g += (g_target - g) * (1.0 - exp(-maxf(dt, 0.0) / tau))
		_levels[layer] = g
		_apply_player(layer, g, full)


func _apply_player(layer: StringName, g: float, full: float) -> void:
	var p: Node = _players.get(layer)
	if p == null:
		return
	var audible: bool = g > 0.001
	p.set(&"volume_db", full + linear_to_db(g) if audible else SILENT_DB)
	p.set(&"pitch_scale", float(_pitch[layer]))
	if layer == &"surf" and _surf_point != Vector3.INF and p is Node3D:
		(p as Node3D).global_position = _surf_point
	var playing: bool = bool(p.get(&"playing"))
	if audible and not playing:
		var s: AudioStream = p.get(&"stream")
		var start: float = _rng.randf() * s.get_length() if s != null else 0.0
		p.call(&"play", start)
	elif not audible and playing:
		p.call(&"stop")


# --- one-shots ---


func _connect() -> void:
	Events.crash_jibe.connect(_on_crash_jibe)
	Events.thunder.connect(_on_thunder)
	Events.grounded.connect(_on_grounded)
	Events.hull_contact.connect(_on_hull_contact)
	Events.ice_contact.connect(_on_ice_contact)
	Events.payment.connect(_on_payment)
	if motor != null:
		motor.state_changed.connect(_on_motor_state)
	if anchor != null:
		anchor.state_changed.connect(_on_anchor_state)
		anchor.alarm.connect(_on_anchor_alarm)
	if shallow_alarm != null:
		shallow_alarm.changed.connect(_on_shallow)
	if squalls != null:
		squalls.warned.connect(_on_squall_warned)


func _disconnect() -> void:
	for pair: Array in [
		[Events.crash_jibe, _on_crash_jibe],
		[Events.thunder, _on_thunder],
		[Events.grounded, _on_grounded],
		[Events.hull_contact, _on_hull_contact],
		[Events.ice_contact, _on_ice_contact],
		[Events.payment, _on_payment],
	]:
		var sig: Signal = pair[0]
		if sig.is_connected(pair[1]):
			sig.disconnect(pair[1])


## Per-frame cues: winch clicks while a sheet is trimmed in, the furler line, flogging cracks,
## the anchor chain and windlass holds, gull calls.
func _triggers(dt: float) -> void:
	for k: StringName in _hold:
		_hold[k] = maxf(0.0, float(_hold[k]) - dt)
	_furler_t = maxf(0.0, _furler_t - dt)
	if ambience_only:
		return  # no winch, flog or chain one-shots under the menu
	if physics != null:
		_watch_lines(dt)
		_flogging(dt)
	if anchor != null:
		var rode: float = anchor.rode_out
		var before: float = float(_prev.get(&"rode", rode))
		if rode > before + 1e-4:
			_hold[&"chain"] = ACTIVE_HOLD_S
		if anchor.state == Anchor.State.RAISING and not anchor.paused and rode < before - 1e-4:
			_hold[&"windlass"] = ACTIVE_HOLD_S
		_prev[&"rode"] = rode
	_gulls(dt)


func _watch_lines(dt: float) -> void:
	var main: float = physics.main_sheet
	var jib: float = physics.jib_sheet
	var furl: float = physics.jib_furl
	if main < float(_prev.get(&"main", main)) - 1e-5 or jib < float(_prev.get(&"jib", jib)) - 1e-5:
		_hold[&"trim"] = ACTIVE_HOLD_S
	if float(_hold[&"trim"]) > 0.0:
		_winch_t += dt
		if _winch_t >= WINCH_CLICK_S:
			_winch_t = 0.0
			Cues.play(&"winch_click", _boat_point(Vector3(0.0, 0.9, 2.6)))
	else:
		_winch_t = WINCH_CLICK_S  # the first click comes at once
	if absf(furl - float(_prev.get(&"furl", furl))) > 1e-5 and _furler_t <= 0.0:
		_furler_t = FURLER_GAP_S
		Cues.play(&"furler_run", _boat_point(_points()[&"jib"]))
	_prev[&"main"] = main
	_prev[&"jib"] = jib
	_prev[&"furl"] = furl


func _flogging(dt: float) -> void:
	var hard: bool = physics.aws / KN > FLOG_AWS_KN
	for sail: StringName in [&"main", &"jib"]:
		if not hard or luff_amount(sail) < FLOG_LUFF:
			_flog_t[sail] = 0.0
			continue
		_flog_t[sail] = float(_flog_t[sail]) - dt
		if float(_flog_t[sail]) <= 0.0:
			_flog_t[sail] = _rng.randf_range(FLOG_GAP_S.x, FLOG_GAP_S.y)
			Cues.play(&"sail_flog", _boat_point(_points()[sail]))


func _gulls(dt: float) -> void:
	_gull_since += dt
	_gull_check -= dt
	if birds == null or _gull_check > 0.0:
		return
	_gull_check = GULL_CHECK_S
	if _gull_since < GULL_GAP_S or passage:
		return
	var ear: Vector3 = _listener()
	if ear == Vector3.INF or birds.nearest_to(ear) > GULL_RANGE_M:
		return
	if _rng.randf() >= GULL_CHANCE:
		return
	var best: Vector3 = Vector3.INF
	for p: Vector3 in birds.positions():
		if best == Vector3.INF or ear.distance_to(p) < ear.distance_to(best):
			best = p
	_gull_since = 0.0
	Cues.play(&"gull", best)


func _listener() -> Vector3:
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if cam != null:
		return cam.global_position
	if boat != null:
		return boat.global_position
	return Vector3.INF


## A boat-local point in world space (INF = play 2D when there is no boat).
## Where the boat's sounds come from (boat local), from its boat type (#110): bow, mid,
## stern, cabin (the companionway), main and jib.
func _points() -> Dictionary:
	return (
		BoatTypes.of(boat).sound_points if boat != null else BoatTypes.default_type().sound_points
	)


func _boat_point(local: Vector3) -> Vector3:
	if boat == null or not boat.is_inside_tree():
		return Vector3.INF
	return boat.to_global(local)


## Issue #18: the field whose live calvings rumble (thunder, low). World hands it over; null
## lets go. Cues.play has no pitch argument, so the rumble is the cue as the table has it.
func set_ice_field(f: IceField) -> void:
	if is_instance_valid(ice_field) and ice_field.calving_seen.is_connected(_on_calving_seen):
		ice_field.calving_seen.disconnect(_on_calving_seen)
	ice_field = f
	if f != null:
		f.calving_seen.connect(_on_calving_seen)


## A hard touch with ice: the crunch, not the hull bump (HullContact sends no hard hull_contact
## for ice). Louder with speed, as the bump is.
func _on_ice_contact(_kind: StringName, speed_mps: float, _damage_pct: float) -> void:
	var db: float = linear_to_db(clampf(0.4 + speed_mps, 0.4, 1.0))
	Cues.play(&"ground_crunch", _boat_point(_points()[&"bow"]), db)


## A calving at the glacier face, dist_m away: a low rumble, quieter with distance as thunder is.
func _on_calving_seen(_at: Vector2, dist_m: float) -> void:
	var db: float = -20.0 * log(maxf(dist_m, THUNDER_REF_M) / THUNDER_REF_M) / log(10.0)
	Cues.play(
		&"thunder",
		Vector3.INF,
		maxf(db, THUNDER_MIN_DB) + CALVING_RUMBLE_DB,
		0 if dist_m < THUNDER_NEAR_M else 1
	)


func _on_crash_jibe() -> void:
	Cues.play(&"boom_bang", _boat_point(_points()[&"main"]))


func _on_thunder(distance_m: float) -> void:
	var near: bool = distance_m < THUNDER_NEAR_M
	var db: float = -20.0 * log(maxf(distance_m, THUNDER_REF_M) / THUNDER_REF_M) / log(10.0)
	Cues.play(&"thunder", Vector3.INF, maxf(db, THUNDER_MIN_DB), 0 if near else 1)


## Sand, mud and weed scrape; coral, rock and land crunch. The grounding alarm sounds too.
func _on_grounded(severity: float) -> void:
	var kind: Seabed.Bottom = grounding.contact_kind if grounding != null else Seabed.Bottom.SAND
	var soft: bool = kind in [Seabed.Bottom.SAND, Seabed.Bottom.MUD, Seabed.Bottom.WEED]
	var db: float = linear_to_db(lerpf(0.4, 1.0, clampf(severity, 0.0, 1.0)))
	Cues.play(&"ground_scrape" if soft else &"ground_crunch", _boat_point(_points()[&"mid"]), db)
	Cues.play(&"alarm_grounding")


func _on_hull_contact(speed_mps: float, hard: bool, _damage_pct: float) -> void:
	var db: float = linear_to_db(clampf(0.4 + speed_mps, 0.4, 1.0))
	Cues.play(&"hull_bump_hard" if hard else &"hull_bump_soft", _boat_point(_points()[&"mid"]), db)


func _on_payment(_amount: float) -> void:
	Cues.play(&"coin")


func _on_motor_state(state: Motor.State) -> void:
	if state == Motor.State.STARTING:
		Cues.play(&"engine_start", _boat_point(_points()[&"stern"]))
	elif state == Motor.State.STOPPING:
		Cues.play(&"engine_stop", _boat_point(_points()[&"stern"]))


func _on_anchor_state(state: Anchor.State, _dragging: bool) -> void:
	if state == Anchor.State.DROPPING and int(_prev.get(&"anchor_state", -1)) != int(state):
		Cues.play(&"anchor_splash", _boat_point(_points()[&"bow"] + Vector3(0.0, -0.6, -0.4)))
	_prev[&"anchor_state"] = int(state)


func _on_anchor_alarm(_kind: StringName) -> void:
	Cues.play(&"alarm_drag")


func _on_shallow(_kind: StringName, active: bool) -> void:
	if active:
		Cues.play(&"alarm_shallow")


func _on_squall_warned(_bearing_deg: int) -> void:
	Cues.play(&"squall_bell")


# --- mix ---


func _update_mix(dt: float) -> void:
	if Cues.alarm_playing():
		_alarm_hold = DUCK_RELEASE_S
	else:
		_alarm_hold = maxf(0.0, _alarm_hold - dt)
	var duck: bool = _alarm_hold > 0.0
	var overlay: bool = (
		(full_chart != null and full_chart.is_open) or (pause_menu != null and pause_menu.is_open())
	)
	var want: Dictionary = {&"Music": 0.0, &"Ambience": 0.0, &"Boat": 0.0}
	if duck:
		want[&"Music"] = DUCK_MUSIC_DB
		want[&"Ambience"] = DUCK_AMBIENCE_DB
	if overlay:
		want[&"Ambience"] = float(want[&"Ambience"]) + OVERLAY_AMBIENCE_DB
	if passage:
		want[&"Music"] = SILENT_DB
		want[&"Boat"] = SILENT_DB
		want[&"Ambience"] = float(want[&"Ambience"]) + PASSAGE_AMBIENCE_DB
	for bus: StringName in MIX_BUSES:
		var v: float = move_toward(
			float(_offsets[bus]), float(want[bus]), OFFSET_RATE_DB_S * maxf(dt, 0.0)
		)
		_offsets[bus] = v
		_apply_offset(bus, v)


## The director's gain sits in the bus's first effect (an AudioEffectAmplify, "MixGain"), so the
## bus faders stay free for the volume settings (#77).
static func _apply_offset(bus: StringName, db: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus)
	if idx < 0 or AudioServer.get_bus_effect_count(idx) == 0:
		return
	var amp := AudioServer.get_bus_effect(idx, 0) as AudioEffectAmplify
	if amp != null:
		amp.volume_db = maxf(db, SILENT_DB)
