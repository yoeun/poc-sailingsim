class_name Logbook
extends Node
## The Cruise skills logbook (ticket 42, spec section 25): Cruise quietly notices when the player
## does a real sailing skill well by hand and ticks it. Child of World in Cruise only (not Learn,
## not the attract scene); World._inner_step calls tick() after heavy weather. Runs one checker
## per available row of data/logbook.tres that names one (mode logbook: a pass ticks
## LearnProgress), gives them the boat (physics, controls, autopilot, anchor, motor fields when the
## checker has them) and the World's traffic, and forwards the sailing events (tacked, jibed,
## boom_crossed, anchor_state, fix_plotted, command; ticket 60: systems, radio_check,
## engine_refused; ticket 61: emergency) to them. The crew-overboard row is ticked by
## the pause menu's practice (MobPractice runs its own MobChecker in logbook mode).
## Any skill ticked while it runs shows "Logbook: Heaving to ✓" (info) and emits ticked. Ticks
## live in user://learn.json with the game day and hour (LearnProgress), so they outlast a new
## Cruise game. Pause menu item "Logbook" (order 35, Cruise) opens LogbookScreen.

signal ticked(skill_id: StringName)

const MENU_ID: StringName = &"logbook"
const MENU_ORDER: int = 35
const SCREEN_SCENE := preload("res://ui/menus/logbook_screen.tscn")
## Checker fields filled from the boat (when the checker has them and they are not set).
const BOAT_FIELDS: Array[StringName] = [
	&"physics", &"controls", &"autopilot", &"anchor", &"motor", &"systems"
]

var data: LogbookData
var world: Node  # World: boat(), traffic, pause_menu(); null in tests that set `boat`
var boat: Node  # PlayerBoat or a stand-in with physics / controls / autopilot / anchor / motor
var traffic: Traffic  # GiveWayChecker's encounters (default world.traffic)
var checkers: Dictionary = {}  # skill id -> SkillChecker (running and finished)

var _running: Array[SkillChecker] = []
var _physics: BoatPhysics  # boom_crossed comes from here
var _connected: Array[Array] = []  # [signal, callable]


func _init() -> void:
	name = "Logbook"
	data = LogbookData.load_default()


func _ready() -> void:
	if boat == null and world != null and world.has_method(&"boat"):
		boat = world.call(&"boat") as Node
	if traffic == null and world != null:
		traffic = world.get(&"traffic") as Traffic
	_build_checkers()
	_connect_events()
	PauseMenu.register_item(
		MENU_ID,
		"PAUSE_LOGBOOK",
		MENU_ORDER,
		open_screen,
		Callable(),
		func() -> bool: return Game.mode != &"learn"
	)


func _exit_tree() -> void:
	PauseMenu.unregister_item(MENU_ID)
	for c: Array in _connected:
		var s: Signal = c[0]
		if s.is_connected(c[1]):
			s.disconnect(c[1])
	_connected.clear()


# --- checkers ---


func _build_checkers() -> void:
	checkers.clear()
	_running.clear()
	for r: LogbookRow in data.rows:
		if not r.available or r.checker == null:
			continue
		var c := r.checker.new() as SkillChecker
		if c == null:
			continue
		_give_boat(c)
		c.setup(_target(), {}, &"logbook")
		checkers[r.id] = c
		_running.append(c)


func _give_boat(c: SkillChecker) -> void:
	if boat != null:
		for f: StringName in BOAT_FIELDS:
			var v: Variant = boat.get(f)
			if f in c and v != null and c.get(f) == null:
				c.set(f, v)
	if traffic != null and &"traffic" in c and c.get(&"traffic") == null:
		c.set(&"traffic", traffic)


## The checkers' world: the World when there is one, else the boat.
func _target() -> Node:
	return world if world != null else boat


func checker(id: StringName) -> SkillChecker:
	return checkers.get(id) as SkillChecker


## One sim step (World._inner_step). A checker that has finished stops (the channel checker never
## finishes in logbook mode: its wrong-side warnings go on).
func tick(dt: float) -> void:
	var w: Node = _target()
	var i: int = 0
	while i < _running.size():
		var c: SkillChecker = _running[i]
		c.tick(w, dt)
		if c.result != SkillChecker.Result.RUNNING:
			_running.remove_at(i)
		else:
			i += 1


## Hands an event to every running checker.
func on_event(event: StringName, d: Dictionary) -> void:
	for c: SkillChecker in _running.duplicate():
		c.on_event(event, d)


func _connect_events() -> void:
	_listen(LearnProgress.skill_ticked, _on_skill_ticked)
	_listen(Events.tacked, func() -> void: on_event(&"tacked", {}))
	_listen(Events.jibed, func() -> void: on_event(&"jibed", {}))
	_listen(Events.crew_command, func(id: StringName) -> void: on_event(&"command", {"id": id}))
	_listen(
		Events.fix_plotted,
		func(fp: Vector2, tp: Vector2) -> void:
			on_event(&"fix_plotted", {"fix_p": fp, "true_p": tp})
	)
	_listen(
		Events.anchor_state_changed, func(st: int) -> void: on_event(&"anchor_state", {"state": st})
	)
	_listen(  # ticket 60: the boat's systems
		Events.systems_changed,
		func(what: StringName, v: Variant) -> void: on_event(&"systems", {"what": what, "value": v})
	)
	_listen(
		Events.radio_check,
		func(ch: int, ok: bool) -> void: on_event(&"radio_check", {"channel": ch, "answered": ok})
	)
	_listen(
		Events.engine_start_refused,
		func(r: StringName) -> void: on_event(&"engine_refused", {"reason": r})
	)
	_listen(Events.emergency, _on_emergency)  # ticket 61
	_physics = boat.get(&"physics") as BoatPhysics if boat != null else null
	if _physics != null:
		_listen(_physics.boom_crossed, _on_boom_crossed)


func _listen(s: Signal, c: Callable) -> void:
	s.connect(c)
	_connected.append([s, c])


func _on_boom_crossed(angular_speed: float) -> void:
	on_event(&"boom_crossed", {"angular_speed": angular_speed, "main_sheet": _physics.main_sheet})


func _on_emergency(kind: StringName, phase: StringName, reason: StringName) -> void:
	on_event(&"emergency", {"kind": kind, "phase": phase, "reason": reason})


func _on_skill_ticked(id: StringName) -> void:
	var r: LogbookRow = data.row(id)
	var title: String = tr(r.title_key) if r != null else String(id)
	Events.message.emit(tr("LOGBOOK_MSG_TICKED") % title, &"info")
	ticked.emit(id)


# --- rows and the screen ---


## Every row in order: { "id", "title", "description", "ticked", "lesson_id", "available",
## "earned" } (earned: "Day 3, 15:40", the game day and time of the tick, "" when not ticked).
func rows() -> Array[Dictionary]:
	return rows_of(data)


static func rows_of(d: LogbookData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: LogbookRow in d.rows:
		var t: bool = LearnProgress.is_ticked(r.id)
		(
			out
			. append(
				{
					"id": r.id,
					"title": TranslationServer.translate(r.title_key),
					"description": TranslationServer.translate(r.description_key),
					"ticked": t,
					"lesson_id": r.lesson_id,
					"available": r.available,
					"earned": earned_text(r.id) if t else "",
				}
			)
		)
	return out


## "Day 3, 15:40": when the skill was ticked (game day and time), "" when it is not.
static func earned_text(id: StringName) -> String:
	var info: Dictionary = LearnProgress.skill_info(id)
	if info.is_empty():
		return ""
	return TranslationServer.translate("SAVE_DAY_TIME").format(
		{"day": int(info["game_day"]), "time": ClockPill.hhmm(float(info["game_hour"]))}
	)


## The pause menu's Logbook: the screen over the menu (B back to it).
func open_screen() -> LogbookScreen:
	var s := SCREEN_SCENE.instantiate() as LogbookScreen
	s.rows = rows()
	var pm: PauseMenu = world.call(&"pause_menu") as PauseMenu if world != null else null
	if pm != null:
		s.back_requested.connect(pm.close_overlay.bind(true))
		s.leaving.connect(pm.close)
		pm.open_overlay(s)
	return s
