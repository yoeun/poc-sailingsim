class_name MobPractice
extends Node
## The Cruise crew-overboard practice (#65): pause menu > Boat > "Man overboard drill" (Cruise
## only; enabled while sailing with the main up and the engine off, not docked, anchored, towed,
## in an automated sequence or on a passage). Using it switches auto-sail off, and a seeded random
## 5-30 s later a DummyOverboard drops off the stern with an alarm. A MobChecker (logbook mode)
## judges the K7 rule; a pass says "Dummy recovered in 2:14", removes the dummy and ticks the
## skill "mob" (LearnProgress); a fail says why and removes the dummy after fail_linger_s.
## Auto-sail stays off afterwards. While the dummy is in the water the HUD's MOB pill (pill_text)
## replaces the objective pill and the charts draw the drop point and the dummy (draw_chart).
## Child of World; World's sim step calls tick() after the boat.

signal finished(passed: bool, reason_key: String)

enum State { IDLE, WAITING, RUNNING, ENDED }

const MENU_ID: StringName = &"mob_practice"
const MENU_ORDER: int = 45
const RNG_OFFSET: int = 808  # Game.rng_seed offset of the drop delays
const ALARM_CUE: StringName = &"alarm_drag"
const SPLASH_CUE: StringName = &"marine_splash"
const DROP_COL := Color("#ff5a14")
const CHART_MOB_R: float = 8.0
const EXACT_M: float = 100.0  # the pill shows whole metres below this

var boat: Node  # PlayerBoat: physics, controls, motor, anchor, autopilot
var docking: DockingSequence  # null = never docked (tests)
var passage: Passage  # null = no passage mode
var tow: Tow  # null = no tow
var pause_menu: PauseMenu
var cfg: MobConfig
var state: State = State.IDLE
var delay_s: float = 0.0  # the drop delay this practice drew
var dummy: DummyOverboard
var checker: MobChecker
var drop_point: Vector2 = Vector2.ZERO
var last_passed: bool = false
var last_reason: String = ""  # tr key of the last fail
var last_time_s: float = 0.0  # the last practice's time from the drop to its end

var _wait: float = 0.0
var _linger: float = 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	cfg = load(DummyOverboard.CONFIG_PATH) as MobConfig
	name = "MobPractice"


func _ready() -> void:
	_rng.seed = Game.rng_seed(RNG_OFFSET)
	PauseMenu.register_item(
		MENU_ID,
		"PAUSE_MOB",
		MENU_ORDER,
		_menu_use,
		can_start,
		func() -> bool: return Game.mode != &"learn",
		func() -> String: return tr("MOB_ONLY_WHEN"),
		PauseMenu.PAGE_BOAT
	)
	if not Events.towed.is_connected(_on_towed):
		Events.towed.connect(_on_towed)
		Events.docked.connect(_on_docked)


func _exit_tree() -> void:
	PauseMenu.unregister_item(MENU_ID)
	if Events.towed.is_connected(_on_towed):
		Events.towed.disconnect(_on_towed)
		Events.docked.disconnect(_on_docked)


## The menu item is usable: Cruise, no practice running, sailing with the main up and the engine
## off, not docked, anchored, towed, in a sequence or on a passage.
func can_start() -> bool:
	if Game.mode == &"learn" or state != State.IDLE or boat == null:
		return false
	return _boat_free() and _sailing_free()


## The boat: the main up, the player's input on, the engine off, the anchor up.
func _boat_free() -> bool:
	var c: BoatControls = boat.get(&"controls")
	var m: Motor = boat.get(&"motor")
	var a: Anchor = boat.get(&"anchor")
	if c == null or c.main_state != BoatControls.MainState.UP or not c.input_enabled:
		return false
	return (m == null or m.state == Motor.State.OFF) and (a == null or a.state == Anchor.State.UP)


## No automated sequence: auto-anchoring, docking, mooring, a tow or a passage.
func _sailing_free() -> bool:
	var ap: Autopilot = boat.get(&"autopilot")
	if ap != null and (ap.paused_by_sequence or ap.phase == Autopilot.Phase.ANCHORING):
		return false
	if docking != null and docking.state != DockingSequence.State.NONE:
		return false
	if tow != null and (tow.towing or tow.is_docked()):
		return false
	return passage == null or not passage.active


## Starts a practice: auto-sail off, the drop delay drawn (seeded), the dummy still aboard.
func start() -> void:
	if state != State.IDLE:
		return
	_clear()
	var ap: Autopilot = boat.get(&"autopilot") if boat != null else null
	if ap != null and ap.enabled:
		ap._set_enabled(false)  # as Autopilot.cancel_sequence, with our own message
		ap.assist_helm = false
		ap.assist_trim = false
		ap.assist_reef = false
	Events.message.emit(tr("MSG_MOB_AUTO_OFF"), &"info")
	delay_s = _rng.randf_range(cfg.delay_min_s, cfg.delay_max_s)
	_wait = delay_s
	state = State.WAITING


## Ends a practice without a result (towed, docked, a passage started).
func cancel() -> void:
	_clear()
	state = State.IDLE


func is_running() -> bool:
	return state == State.RUNNING


## One sim step: the countdown to the drop, then the dummy and the rule.
func tick(dt: float) -> void:
	match state:
		State.WAITING:
			if passage != null and passage.active:
				cancel()
				return
			_wait -= dt
			if _wait <= 0.0:
				_drop()
		State.RUNNING:
			if passage != null and passage.active:
				cancel()
				return
			dummy.tick(dt)
			checker.tick(null, dt)
		State.ENDED:
			dummy.tick(dt)
			_linger -= dt
			if _linger <= 0.0:
				cancel()


func _drop() -> void:
	var p: BoatPhysics = boat.get(&"physics")
	dummy = DummyOverboard.new()
	add_child(dummy)
	dummy.drop_from(p)
	drop_point = dummy.pos
	checker = MobChecker.new()
	checker.dummy = dummy
	checker.physics = p
	checker.motor = boat.get(&"motor")
	checker.finished.connect(_on_finished)
	checker.setup(null, {}, &"logbook")
	state = State.RUNNING
	Events.message.emit(tr("MSG_MOB_DROPPED"), &"alarm")
	Cues.play(ALARM_CUE)
	Cues.play(SPLASH_CUE, dummy.position)


func _on_finished(result: SkillChecker.Result) -> void:
	last_passed = result == SkillChecker.Result.PASSED
	last_reason = checker.fail_reason
	last_time_s = checker.since_drop
	if last_passed:
		Events.message.emit(tr("MSG_MOB_RECOVERED") % time_text(last_time_s), &"info")
		cancel()
	else:
		Events.message.emit(tr(last_reason), &"warning")
		state = State.ENDED
		_linger = cfg.fail_linger_s
	finished.emit(last_passed, last_reason)


func _clear() -> void:
	if dummy != null:
		dummy.queue_free()
		if dummy.get_parent() == self:
			remove_child(dummy)
	dummy = null
	checker = null


# --- HUD and chart ---


## "MOB 45 m · 210°M · 0:42" while the dummy is in the water and the rule runs; "" otherwise.
func pill_text() -> String:
	if state != State.RUNNING or dummy == null or boat == null:
		return ""
	var p: BoatPhysics = boat.get(&"physics")
	var brg: float = NavUtil.to_magnetic_deg(NavUtil.bearing_true_deg(p.pos, dummy.pos))
	return (
		tr("HUD_MOB_PILL")
		% [
			distance_text(p.pos.distance_to(dummy.pos)),
			roundi(brg) % 360,
			time_text(checker.since_drop),
		]
	)


## "45 m" in whole metres under EXACT_M (close in, where it counts), else NavUtil's "340 m" /
## "1.8 nm".
static func distance_text(m: float) -> String:
	if m < EXACT_M:
		return TranslationServer.translate("NAV_M") % roundi(m)
	return NavUtil.format_distance(m)


## "2:14" (minutes and seconds).
static func time_text(s: float) -> String:
	var t: int = maxi(0, floori(s))
	return "%d:%02d" % [t / 60, t % 60]


## ChartView overlay: the MOB symbol at the drop point and the dummy where it is now.
func draw_chart(view: ChartView) -> void:
	if dummy == null or state == State.IDLE:
		return
	var ci: Control = view.canvas()
	var q: Vector2 = view.world_to_view(drop_point)
	ChartSymbols.mob(ci, q, CHART_MOB_R)
	var d: Vector2 = view.world_to_view(dummy.pos)
	if d.distance_to(q) > 3.0:
		ci.draw_line(q, d, DROP_COL, 1.0, true)
	ci.draw_circle(d, 4.0, Color.WHITE, true, -1.0, true)
	ci.draw_circle(d, 3.0, DROP_COL, true, -1.0, true)


# --- events ---


func _menu_use() -> void:
	if pause_menu != null:
		pause_menu.close()
	start()


func _on_towed(_dock_id: StringName, _cost: float, _free: bool) -> void:
	cancel()


func _on_docked(_dock_id: StringName) -> void:
	cancel()
