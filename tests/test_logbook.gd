extends GutTest
## Ticket 42: the Cruise skills logbook. Every available row ticks when its Cruise rule is met in a
## scripted run (the boat's state set each step, the physics not stepped) and not in a run just
## short of it, nothing ticks under auto-sail, ticks persist in learn.json across a restart and a
## new Cruise game, the screen lists the rows and "Practise in Learn" opens the row's lesson.

const DT: float = 0.1
const KN: float = 0.514444
const TEST_PROGRESS := "user://test_learn/logbook_learn.json"
const WORLD_SCENE: String = "res://world/world.tscn"
const POINT_TWA: Array[float] = [47.0, 67.0, 90.0, 125.0, 165.0]  # one per point of sail


## A stand-in PlayerBoat: the parts the checkers read (nothing is stepped).
class Boat:
	extends Node
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var autopilot: Autopilot


var _cfg: BoatConfig
var _auto_cfg: AutoConfig
var _progress_saved: String
var _mode_saved: StringName
var _clock: Dictionary
var _msgs: Array[String] = []
var _lb: Logbook


func before_all() -> void:
	_cfg = load("res://data/boats/sloop32_physics.tres") as BoatConfig
	_auto_cfg = LearnMath.auto_config()
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS


func after_all() -> void:
	Wind.main = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()


func before_each() -> void:
	_clock = Clock.to_dict()
	_mode_saved = Game.mode
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.game_time = 2.0 * 86400.0 + (15.0 + 40.5 / 60.0) * 3600.0  # day 3, 15:40
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	_msgs.clear()
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)


func after_each() -> void:
	_free_logbook()
	Game.mode = _mode_saved
	Clock.from_dict(_clock)
	Clock.paused = false
	Seabed.depth_override = Callable()
	InputRouter.reset()
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)


func _on_message(text: String, _kind: StringName) -> void:
	_msgs.append(text)


## A fresh boat (and a fresh learn.json: each run starts with nothing ticked).
func _boat(auto: bool) -> Boat:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	var b := Boat.new()
	var p := BoatPhysics.new(_cfg)
	p.main_hoist = 1.0
	p.jib_furl = 1.0
	b.physics = p
	b.controls = BoatControls.new()
	b.controls.physics = p
	b.motor = Motor.new()
	b.motor.physics = p
	b.anchor = Anchor.new()
	b.anchor.physics = p
	b.autopilot = Autopilot.new()
	for n: Node in [b.controls, b.motor, b.anchor, b.autopilot]:
		b.add_child(n)
	b.autopilot.setup(p, b.controls, b.motor, b.anchor)
	add_child_autofree(b)
	b.autopilot.enabled = auto  # auto-sail on with every assist (its defaults)
	return b


## A logbook for the boat; the previous one goes (it would hear this run's events too).
func _logbook(b: Boat, traffic: Traffic = null) -> Logbook:
	_free_logbook()
	var lb := Logbook.new()
	lb.boat = b
	lb.traffic = traffic
	add_child(lb)
	_lb = lb
	return lb


func _free_logbook() -> void:
	if _lb != null and is_instance_valid(_lb):
		remove_child(_lb)
		_lb.free()
	_lb = null


## Ticks the logbook for seconds; each(t) sets the boat's state before every step.
func _run(lb: Logbook, seconds: float, each: Callable = Callable()) -> void:
	var t: float = 0.0
	for i in roundi(seconds / DT):
		if each.is_valid():
			each.call(t)
		lb.tick(DT)
		t += DT


func _ticked(id: StringName) -> bool:
	return LearnProgress.is_ticked(id)


func _trim(p: BoatPhysics, ok: bool) -> void:
	var off: float = 0.0 if ok else 10.0
	p.main_aoa = deg_to_rad(_auto_cfg.main_aoa_deg + off)
	p.jib_aoa = deg_to_rad(_auto_cfg.jib_aoa_deg + off)


# --- the rows ---


func test_rows_cover_the_spec_table() -> void:
	var d := LogbookData.load_default()
	var ids: Array[StringName] = []
	for r: LogbookRow in d.rows:
		ids.append(r.id)
		assert_ne(tr(r.title_key), r.title_key, "%s has a title" % r.id)
		assert_ne(tr(r.description_key), r.description_key, "%s has a description" % r.id)
		assert_ne(r.lesson_id, &"", "%s has a lesson" % r.id)
		if r.available and r.id != &"mob":
			assert_not_null(r.checker, "%s has a checker" % r.id)
	assert_eq(ids.size(), 15)
	for id: StringName in [&"points_of_sail", &"heave_to", &"fix", &"emergencies"]:
		assert_has(ids, id)
	assert_true(d.row(&"boat_checks").available, "boat checks: ticket 60")
	assert_true(d.row(&"emergencies").available, "emergencies: ticket 61")


func test_logbook_runs_a_checker_per_available_row() -> void:
	var b: Boat = _boat(false)
	var lb: Logbook = _logbook(b)
	for id: StringName in [
		&"points_of_sail",
		&"tack_jibe",
		&"irons",
		&"rules_of_road",
		&"channel",
		&"compass_course",
		&"reefing",
		&"wing_on_wing",
		&"heave_to",
		&"anchoring",
		&"squall_reef",
		&"fix",
		&"boat_checks",
	]:
		assert_not_null(lb.checker(id), String(id))
		assert_eq(lb.checker(id).mode, &"logbook")
	assert_null(lb.checker(&"mob"), "the crew-overboard practice runs its own")
	assert_eq((lb.checker(&"heave_to") as HoveToChecker).physics, b.physics, "the boat is given")
	assert_eq((lb.checker(&"channel") as ChannelChecker).autopilot, b.autopilot)


# --- points of sail ---


func _points_run(auto: bool, hold_s: float, trim_ok_s: float) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	for twa: float in POINT_TWA:
		b.physics.twa = deg_to_rad(twa)
		_run(lb, hold_s, func(t: float) -> void: _trim(b.physics, t < trim_ok_s))
	return _ticked(&"points_of_sail")


func test_points_of_sail() -> void:
	assert_true(_points_run(false, 30.0, 30.0), "30 s each, trimmed")
	assert_true(_msgs.has("Logbook: Points of sail ✓"), "the message")


func test_points_of_sail_not_short_or_auto() -> void:
	assert_false(_points_run(false, 25.0, 25.0), "25 s each")
	assert_false(_points_run(false, 30.0, 20.0), "trim held only 2/3 of the time")
	assert_false(_points_run(true, 30.0, 30.0))


# --- tacking and jibing ---


func _tack_jibe_run(auto: bool, crash_at: int) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	for i in 4:
		Events.tacked.emit()
		_run(lb, 5.0)
		b.physics.twa = deg_to_rad(170.0)
		b.physics.main_sheet = 0.9 if i == crash_at else 0.3
		Events.jibed.emit()
		b.physics.boom_crossed.emit(1.5)
		_run(lb, 5.0)
	return _ticked(&"tack_jibe")


func test_tack_jibe() -> void:
	assert_true(_tack_jibe_run(false, -1), "4 tacks, 4 jibes")


func test_tack_jibe_not_short_or_auto() -> void:
	assert_false(_tack_jibe_run(false, 2), "a crash jibe (sheet eased 0.9) starts again")
	assert_false(_tack_jibe_run(true, -1))


# --- irons ---


func _irons_run(auto: bool, irons_s: float, out_after_s: float) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var p: BoatPhysics = b.physics
	p.twa = deg_to_rad(20.0)
	p.stw = 0.2 * KN
	_run(lb, irons_s)
	p.twa = deg_to_rad(60.0)
	p.stw = 1.0 * KN
	_run(lb, out_after_s)
	p.stw = 2.2 * KN
	_run(lb, 1.0)
	return _ticked(&"irons")


func test_irons() -> void:
	assert_true(_irons_run(false, 16.0, 40.0), "15 s in irons, 2 kn 40 s later")


func test_irons_not_short_or_auto() -> void:
	assert_false(_irons_run(false, 14.0, 10.0), "only 14 s in irons")
	assert_false(_irons_run(false, 16.0, 65.0), "2 kn after more than 60 s")
	assert_false(_irons_run(true, 16.0, 40.0))


# --- compass course ---


func _compass_run(auto: bool, hold_s: float) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var p: BoatPhysics = b.physics
	p.stw = 4.0 * KN
	var wobble := func(t: float) -> void: p.heading = 1.0 + deg_to_rad(3.0 * sin(t * 0.2))
	_run(lb, hold_s, wobble)
	p.heading = 1.0 + deg_to_rad(9.0)  # off course: the run ends
	_run(lb, 1.0)
	return _ticked(&"compass_course")


func test_compass_course() -> void:
	assert_true(_compass_run(false, 301.0), "5 min within 5 degrees")


func test_compass_course_not_short_or_auto() -> void:
	assert_false(_compass_run(false, 290.0), "4 min 50 s, then off course")
	assert_false(_compass_run(true, 301.0))


# --- reefing ---


func _reef_run(auto: bool, shake: bool) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	_run(lb, 1.0)
	b.controls.reef = 1
	_run(lb, 10.0)
	if shake:
		b.controls.reef = 0
	_run(lb, 1.0)
	return _ticked(&"reefing")


func test_reefing() -> void:
	assert_true(_reef_run(false, true), "tucked in and shaken out by hand")


func test_reefing_not_short_or_auto() -> void:
	assert_false(_reef_run(false, false), "tucked in only")
	assert_false(_reef_run(true, true))


func test_reefing_by_hand_task_under_auto_sail() -> void:
	var b: Boat = _boat(true)
	b.autopilot.hand_tasks[&"reef"] = true  # the player took reefing over
	var lb: Logbook = _logbook(b)
	_run(lb, 1.0)
	b.controls.reef = 1
	_run(lb, 1.0)
	b.controls.reef = 0
	_run(lb, 1.0)
	assert_true(_ticked(&"reefing"), "reef a hand task counts")


# --- wing-on-wing ---


func _wing_run(auto: bool, hold_s: float, windward: bool) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var p: BoatPhysics = b.physics
	p.twa = deg_to_rad(165.0)
	p.jib_poled = true
	p.jib_side_mode = 1 if windward else -1
	_run(lb, hold_s)
	p.jib_poled = false
	p.jib_side_mode = 0
	_run(lb, 1.0)
	return _ticked(&"wing_on_wing")


func test_wing_on_wing() -> void:
	assert_true(_wing_run(false, 61.0, true), "60 s poled out to windward")


func test_wing_on_wing_not_short_or_auto() -> void:
	assert_false(_wing_run(false, 55.0, true), "55 s")
	assert_false(_wing_run(false, 70.0, false), "the jib to leeward")
	assert_false(_wing_run(true, 61.0, true))


# --- anchoring ---


## Anchored in 4 m: dropped (hand or not), set with rode_m out, held seconds, dragging from
## drag_at (s, negative = never).
func _anchor_run(auto: bool, rode_m: float, hold_s: float, drag_at: float = -1.0) -> bool:
	Seabed.depth_override = func(_p: Vector2) -> float: return 4.0
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var a: Anchor = b.anchor
	_run(lb, 1.0)
	a.state = Anchor.State.DROPPING
	a.anchor_pos = b.physics.pos
	_run(lb, 5.0)
	a.state = Anchor.State.SET
	a.rode_out = rode_m
	_run(lb, hold_s, func(t: float) -> void: a.dragging = drag_at >= 0.0 and t >= drag_at)
	return _ticked(&"anchoring")


func test_anchoring() -> void:
	assert_true(_anchor_run(false, 22.0, 601.0), "5.5:1, 10 min")


func test_anchoring_not_short_or_auto() -> void:
	assert_false(_anchor_run(false, 22.0, 590.0), "9 min 50 s")
	assert_false(_anchor_run(false, 16.0, 700.0), "4:1 scope")
	assert_false(_anchor_run(false, 22.0, 900.0, 400.0), "dragged after 400 s")
	assert_false(_anchor_run(true, 22.0, 601.0), "auto-anchoring")


# --- heaving to (ticket 34's HoveToChecker) ---


func _hove_to_run(auto: bool, hold_s: float) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var p: BoatPhysics = b.physics
	p.twa = deg_to_rad(50.0)
	p.rudder = deg_to_rad(15.0)  # to windward (starboard: the wind is from starboard)
	p.jib_side_mode = 1  # backed
	p.stw = 1.0 * KN
	b.controls.helm_lock.locked = true
	_run(lb, hold_s)
	b.controls.helm_lock.locked = false
	_run(lb, 1.0)
	return _ticked(&"heave_to")


func test_heave_to() -> void:
	assert_true(_hove_to_run(false, 121.0), "hove to for 2 min")


func test_heave_to_not_short_or_auto() -> void:
	assert_false(_hove_to_run(false, 110.0))
	assert_false(_hove_to_run(true, 121.0))


# --- squall reef (ticket 41) ---


func _squall_run(auto: bool, reef_first: bool) -> bool:
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var sq := Squalls.new()
	sq.visuals_on = false
	add_child_autofree(sq)
	(lb.checker(&"squall_reef") as SquallReefChecker).squalls = sq
	_run(lb, 1.0)
	if reef_first:
		b.controls.reef = 1
	_run(lb, 1.0)
	var c := SquallCell.new()
	c.center = b.physics.pos + Vector2(50.0, 0.0)
	c.radius = 200.0
	c.warned = true
	sq.cells.append(c)
	_run(lb, 1.0)
	b.controls.reef = 1  # too late for this cell
	_run(lb, 1.0)
	return _ticked(&"squall_reef")


func test_squall_reef() -> void:
	assert_true(_squall_run(false, true), "reefed before the gust front")


func test_squall_reef_not_short_or_auto() -> void:
	assert_false(_squall_run(false, false), "reefed after it")
	assert_false(_squall_run(true, true))


# --- chart plotting (ticket 38) ---


func test_fix() -> void:
	var lb: Logbook = _logbook(_boat(false))
	Events.fix_plotted.emit(Vector2(150.0, 0.0), Vector2.ZERO)
	assert_false(_ticked(&"fix"), "150 m off")
	Events.fix_plotted.emit(Vector2(60.0, 50.0), Vector2.ZERO)
	assert_true(_ticked(&"fix"), "78 m off")
	assert_true(lb.rows()[13]["ticked"], "the fix row")


# --- rules of the road (ticket 36) ---


func _give_way_run(by_hand: bool, n: int) -> bool:
	var t := Traffic.new()
	add_child_autofree(t)
	_logbook(_boat(not by_hand), t)
	t.last_resolved = {"by_hand": by_hand}
	for i in n:
		t.encounter_resolved.emit(StringName("b%d" % i), Colregs.Role.GIVE_WAY, 150.0)
	return _ticked(&"rules_of_road")


func test_rules_of_road() -> void:
	assert_true(_give_way_run(true, 3), "3 give-way encounters by hand")


func test_rules_of_road_not_short_or_auto() -> void:
	assert_false(_give_way_run(true, 2), "2")
	assert_false(_give_way_run(false, 3))


# --- aids to navigation (ticket 37) ---


## Blue Lagoon pass (two pairs of lateral marks) on its centreline from seaward: through both
## pairs, or stopping between them.
func _channel_run(auto: bool, whole: bool) -> bool:
	RegionLoader.load_region(RegionIndex.default_path())
	var b: Boat = _boat(auto)
	var lb: Logbook = _logbook(b)
	var g: Array[Dictionary] = Channels.gates(&"blue_lagoon_pass")
	var a: Vector2 = g[0]["centre"]
	var z: Vector2 = g[g.size() - 1]["centre"]
	var pts: Array[Vector2] = [a - (g[0]["inward"] as Vector2) * 200.0, a]
	if whole:
		pts.append_array([z, z + (g[g.size() - 1]["inward"] as Vector2) * 200.0])
	else:
		pts.append(a.lerp(z, 0.5))
	var p: BoatPhysics = b.physics
	p.pos = pts[0]
	p.u = 3.0
	for i: int in range(1, pts.size()):
		var d: Vector2 = pts[i] - p.pos
		p.heading = atan2(d.x, -d.y)
		var n: int = ceili(d.length() / (3.0 * DT))
		_run(lb, n * DT, func(_t: float) -> void: p.pos += d / float(n))
	var c: ChannelChecker = lb.checker(&"channel")
	assert_eq(c.result, SkillChecker.Result.RUNNING, "the channel checker never finishes")
	RegionLoader.clear()
	return _ticked(&"channel")


func test_channel() -> void:
	assert_true(_channel_run(false, true), "a whole channel, every mark on its correct side")


func test_channel_not_short_or_auto() -> void:
	assert_false(_channel_run(false, false), "only the first pair")
	assert_false(_channel_run(true, true))


# --- crew overboard (ticket 35: the pause menu practice's MobChecker) ---


func test_mob_practice_pass_ticks_the_row() -> void:
	var b: Boat = _boat(false)
	var lb: Logbook = _logbook(b)
	var ticks: Array[StringName] = []
	lb.ticked.connect(func(id: StringName) -> void: ticks.append(id))
	Wind.main = null
	var d := DummyOverboard.new()
	add_child_autofree(d)
	d.drop_from(b.physics)
	var c := MobChecker.new()
	c.dummy = d
	c.physics = b.physics
	c.motor = b.motor
	c.setup(null, {}, &"logbook")
	var p: BoatPhysics = b.physics
	p.heading = 0.0
	p.pos = d.pos - p.forward() * (MobChecker.BOW_M + 2.0)  # the bow 2 m short of the dummy
	p.sog = 0.2 * KN
	c.tick(null, DT)
	assert_true(_ticked(&"mob"), "stopped alongside the dummy")
	assert_eq(ticks, [&"mob"] as Array[StringName], "the logbook hears every tick")
	assert_true(_msgs.has("Logbook: Crew overboard ✓"))


# --- persistence ---


func test_ticks_persist_across_a_restart_and_a_new_game() -> void:
	assert_true(_reef_run(false, true))
	var info: Dictionary = LearnProgress.skill_info(&"reefing")
	assert_eq(int(info["game_day"]), 3, "the game day")
	LearnProgress.load_file()  # a restart reads learn.json again
	assert_true(_ticked(&"reefing"), "after a restart")
	assert_eq(Logbook.earned_text(&"reefing"), "Day 3, 15:40", "date earned")
	Clock.set_start(1, 8.0)  # a new Cruise game
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	add_child(w)
	var lb: Logbook = w.get("logbook")
	assert_not_null(lb, "Cruise has a logbook")
	var row: Dictionary = {}
	for r: Dictionary in lb.rows():
		if r["id"] == &"reefing":
			row = r
	assert_true(row["ticked"], "still ticked in the new game")
	assert_eq(row["earned"], "Day 3, 15:40")
	w.call("sim_step", 1.0 / 60.0)  # ticks the logbook in the sim step
	remove_child(w)
	w.free()


# --- the screen ---


func _screen(rows: Array[Dictionary]) -> LogbookScreen:
	var s := (load("res://ui/menus/logbook_screen.tscn") as PackedScene).instantiate()
	s.rows = rows
	add_child_autofree(s)
	return s as LogbookScreen


func test_screen_lists_the_rows_and_the_count() -> void:
	LearnProgress.tick_skill(&"heave_to")
	LearnProgress.tick_skill(&"fix")
	var rows: Array[Dictionary] = Logbook.rows_of(LogbookData.load_default())
	rows[14]["available"] = false  # every row is available since ticket 61: a stand-in
	var s: LogbookScreen = _screen(rows)
	assert_eq(s.count_text(), "2 of 15 skills")
	assert_not_null(s.row_button(&"emergencies"))
	assert_eq(s.right_lines(rows[14])[0]["text"], "Coming later", "greyed row")
	assert_eq(s.right_lines(rows[10])[0]["text"], "Day 3, 15:40", "heave to: date earned")
	assert_true(s.can_practise(&"boat_checks"), "ticket 64 wrote its lesson (C1)")


func test_practise_in_learn_opens_the_rows_lesson() -> void:
	var rows: Array[Dictionary] = Logbook.rows_of(LogbookData.load_default())
	rows[14]["available"] = false  # every row is available since ticket 61: a stand-in
	var s: LogbookScreen = _screen(rows)
	var opened: Array[StringName] = []
	var left: Array[int] = [0]
	s.lesson_ready = func(_id: StringName) -> bool: return true
	s.open_lesson = func(id: StringName) -> void: opened.append(id)
	s.leaving.connect(func() -> void: left[0] += 1)
	s.choose(&"heave_to")
	assert_true(s.is_confirming(), "asks first: Leave this game?")
	s.cancel_confirm()
	assert_eq(opened.size(), 0, "No: stays")
	s.choose(&"heave_to")
	s.confirm()
	assert_eq(opened, [&"C7"] as Array[StringName], "heave to: lesson C7")
	assert_eq(left[0], 1)
	s.choose(&"emergencies")
	assert_false(s.is_confirming(), "a row coming later opens nothing")


func test_pause_menu_item_opens_the_screen() -> void:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	add_child(w)
	var pm: PauseMenu = w.call("pause_menu")
	pm.open()
	assert_has(pm.item_ids(), Logbook.MENU_ID)
	var ids: Array[StringName] = pm.item_ids()
	assert_lt(ids.find(Logbook.MENU_ID), ids.find(&"settings"), "order 35, before Settings")
	var s: LogbookScreen = (w.get("logbook") as Logbook).open_screen()
	assert_eq(pm.overlay, s, "over the menu")
	assert_eq(s.rows.size(), 15)
	pm.close()
	remove_child(w)
	w.free()
