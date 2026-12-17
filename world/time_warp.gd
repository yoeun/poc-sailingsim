class_name TimeWarp
extends Node
## Time warp (#16): ×1, ×2, ×4 in the 3D view and ×8, ×16 while the full chart is open. It is
## the same simulation as ×1, more of it per frame: World.sim_step runs its inner step
## Clock.steps_per_frame() times (passage mode's loop, #80) and calls check_step() after each
## one, so a drop happens at the exact sim moment. Warp drops to ×1 by itself whenever the
## skipper is needed: StopReasons.warp_reason() (the passage rules, traffic, dock zones,
## emergencies, drills, fog, the Systems overlay), any warning or alarm message, an emergency
## starting, the hull flooding, the tow offered, Overpowered, or auto-sail switching itself off.
## Cruise only; never saved (a load, a new game and a lesson start at ×1). Child of World.

signal changed(factor: int)
signal dropped(reason: StringName, text: String)  # an automatic drop to ×1

var reasons: StopReasons
var passage: Passage
var full_chart: FullChart
var fast_view: FastView
var autopilot: Autopilot
var anchor: Anchor
var docking: DockingSequence
var hull_state: HullState
var tow: Tow
var heavy_weather: HeavyWeather
var last_message: String = ""  # the last refusal or drop text (tests)
var last_reason: StringName = &""  # the last drop's reason (tests)
var flash_s: float = 0.0  # the chip shows amber "×1" while > 0 (after an automatic drop)

var _pending: Dictionary = {}  # a one-shot drop seen during the inner step: {reason, text}
var _overpowered: bool = false
var _auto_was_on: bool = false
var _frames: int = 0
var _usec: int = 0


func _ready() -> void:
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	Events.message.connect(_on_message)
	Events.emergency.connect(_on_emergency)
	if hull_state != null:
		hull_state.leak_fast.connect(_one_shot.bind(&"emergency", "WARP_REASON_EMERGENCY"))
		hull_state.bilge_full.connect(_one_shot.bind(&"emergency", "WARP_REASON_EMERGENCY"))
	if tow != null:
		tow.offered.connect(
			func(_r: StringName) -> void: _one_shot(&"emergency", "WARP_REASON_EMERGENCY")
		)
	if heavy_weather != null:
		heavy_weather.overpowered.connect(_on_overpowered)
	if full_chart != null:
		full_chart.closed.connect(_on_chart_closed)


func _exit_tree() -> void:
	reset()
	if InputRouter.command.is_connected(_on_command):
		InputRouter.command.disconnect(_on_command)
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)
	if Events.emergency.is_connected(_on_emergency):
		Events.emergency.disconnect(_on_emergency)


func _process(delta: float) -> void:
	if flash_s > 0.0:
		flash_s = maxf(flash_s - delta, 0.0)


func factor() -> int:
	return Clock.warp_factor


func chart_open() -> bool:
	return full_chart != null and full_chart.is_open


## The speeds allowed now: warp_speeds, plus warp_chart_speeds while the chart is open.
func speeds() -> Array[int]:
	var out: Array[int] = Clock.config.warp_speeds.duplicate()
	if chart_open():
		out.append_array(Clock.config.warp_chart_speeds)
	return out


func passage_active() -> bool:
	return passage != null and passage.active


## "" if warp may go above ×1 now, else the reason text (the first that holds).
func can_raise() -> String:
	for rule: Array in _raise_rules():
		if bool((rule[0] as Callable).call()):
			return tr(str(rule[1]))
	if reasons != null:
		var r: Dictionary = reasons.warp_reason()
		if not r.is_empty():
			return str(r["text"])
	return ""


## [refuses: Callable -> bool, text key] before the drop reasons, in order.
func _raise_rules() -> Array:
	var seq: Array = [Autopilot.Phase.ANCHORING, Autopilot.Phase.RAISE, Autopilot.Phase.HOIST]
	return [
		[
			func() -> bool: return Game.mode != &"cruise" or not Clock.config.warp_allowed,
			"WARP_NOT_HERE"
		],
		[func() -> bool: return docking != null and docking.is_docked(), "PASSAGE_CAST_OFF"],
		[
			func() -> bool:
				return (
					(docking != null and docking.is_busy())
					or (autopilot != null and autopilot.phase in seq)
				),
			"PASSAGE_BUSY"
		],
		[
			func() -> bool: return anchor != null and anchor.state != Anchor.State.UP,
			"PASSAGE_RAISE_ANCHOR"
		],
		[func() -> bool: return _overpowered, "WARP_REASON_OVERPOWERED"],
	]


## Sets the factor (clamped to the allowed list for the view); refuses with an info message.
func set_factor(f: int) -> void:
	if passage_active():
		return  # the D-pad and the chips belong to the passage
	if f <= 1:
		_apply(1)
		return
	if Game.mode != &"cruise" or not Clock.config.warp_allowed:
		_say(tr("WARP_NOT_HERE"))
		return
	if not speeds().has(f):
		if Clock.config.warp_chart_speeds.has(f):
			_say(tr("WARP_CHART_ONLY"))
		return
	var why: String = can_raise()
	if why != "":
		_say(tr("WARP_REFUSED") % why)
		return
	_apply(f)


## One speed up (+1) or down (-1) in the allowed list.
func step(d: int) -> void:
	var sp: Array[int] = speeds()
	var i: int = sp.find(factor())
	if i < 0:
		i = 0
	var j: int = clampi(i + d, 0, sp.size() - 1)
	if j != i:
		set_factor(sp[j])
	elif (
		d > 0
		and factor() == sp[-1]
		and not chart_open()
		and Clock.config.warp_chart_speeds.size() > 0
	):
		_say(tr("WARP_CHART_ONLY"))


## R3 / C hold: the next speed, wrapping to ×1 after the top one.
func cycle() -> void:
	var sp: Array[int] = speeds()
	var i: int = sp.find(factor())
	var nxt: int = sp[(i + 1) % sp.size()] if i >= 0 else 1
	set_factor(nxt)


## To ×1 with a message (none for a warning or alarm that already said why).
func drop(reason: StringName, text: String = "") -> void:
	if factor() <= 1:
		return
	_print_cost()
	_apply(1)
	last_reason = reason
	flash_s = Clock.config.warp_drop_flash_s
	if reason != &"message":
		_say(tr("WARP_DROPPED") % text)
	dropped.emit(reason, text)


## To ×1 without a message (load, new game, Learn, menu background).
func reset() -> void:
	_pending.clear()
	flash_s = 0.0
	if Clock.warp_factor != 1:
		_apply(1)


## World.sim_step, after every inner step while the factor is above 1.
func check_step() -> void:
	if factor() <= 1:
		return
	var why: Dictionary = _drop_reason()
	if not why.is_empty():
		drop(why["reason"], str(why["text"]))


## The reason to drop now, in section 5's order: the persistent rules (StopReasons), then
## Overpowered, a one-shot event seen this step, auto-sail switching itself off; {} for none.
func _drop_reason() -> Dictionary:
	if Game.mode != &"cruise":
		return {"reason": &"mode", "text": tr("WARP_NOT_HERE")}
	if reasons != null:
		var r: Dictionary = reasons.warp_reason()
		if not r.is_empty():
			_pending.clear()
			return r
	if _overpowered:
		_pending.clear()
		return {"reason": &"overpowered", "text": tr("WARP_REASON_OVERPOWERED")}
	if not _pending.is_empty():
		var p: Dictionary = _pending
		_pending = {}
		return p
	if _auto_was_on and autopilot != null and not autopilot.enabled:
		return {"reason": &"auto_off", "text": tr("WARP_REASON_AUTO_OFF")}
	return {}


## World._physics_process: one frame's sim_step wall time (the debug average on a drop).
func frame_done(usec: int) -> void:
	if factor() > 1 and not passage_active():
		_frames += 1
		_usec += usec


func _apply(f: int) -> void:
	var was: int = Clock.warp_factor
	Clock.warp_factor = f
	if f > 1 and was <= 1:
		_pending.clear()
		_frames = 0
		_usec = 0
		if reasons != null:
			reasons.reset_cache()
	_auto_was_on = autopilot != null and autopilot.enabled
	if fast_view != null:
		fast_view.update()
	if f != was:
		changed.emit(f)


func _print_cost() -> void:
	if Game.debug_build and _frames > 0:
		print(
			(
				"Time warp ×%d: average sim_step %.2f ms over %d frames"
				% [factor(), float(_usec) / float(_frames) / 1000.0, _frames]
			)
		)


func _say(text: String) -> void:
	last_message = text
	Events.message.emit(text, &"info")


func _one_shot(reason: StringName, key: String) -> void:
	if factor() > 1 and _pending.is_empty():
		_pending = {"reason": reason, "text": tr(key)}


func _on_message(_text: String, kind: StringName) -> void:
	if kind == &"warning" or kind == &"alarm":
		if factor() > 1 and _pending.is_empty():
			_pending = {"reason": &"message", "text": _text}


func _on_emergency(_kind: StringName, phase: StringName, _reason: StringName) -> void:
	if phase == &"started":
		_one_shot(&"emergency", "WARP_REASON_EMERGENCY")


func _on_overpowered(active: bool) -> void:
	_overpowered = active


func _on_chart_closed() -> void:
	var top: int = Clock.config.warp_speeds.max()
	if factor() > top:
		_apply(top)


func _on_command(cmd: StringName) -> void:
	match cmd:
		&"warp_up":
			step(1)
		&"warp_down":
			step(-1)
		&"warp_cycle":
			cycle()


## Builds the World's TimeWarp, its StopReasons and the FastView it shares with the Passage, and
## adds it to the World (after every system it reads exists).
static func attach(world: Node) -> TimeWarp:
	var boat: PlayerBoat = world.call(&"boat")
	var r := StopReasons.new()
	r.physics = boat.physics
	r.autopilot = boat.autopilot
	r.anchor = boat.anchor
	for k: String in [
		"docking",
		"grounding",
		"weather",
		"squalls",
		"shallow_alarm",
		"traffic",
		"fog",
		"emergencies",
		"hull_state",
		"tow",
		"mob"
	]:
		r.set(k, world.get(k))
	r.ice = world.get(&"ice_field") as IceField  # #18: null without a calving glacier
	var fv := FastView.new()
	fv.host = world
	fv.physics = boat.physics
	fv.birds = world.get_node_or_null(^"Birds") as Birds
	fv.audio = world.get(&"audio") as AudioDirector
	var w := TimeWarp.new()
	w.name = "TimeWarp"
	w.reasons = r
	w.fast_view = fv
	w.autopilot = boat.autopilot
	w.anchor = boat.anchor
	for k: String in ["passage", "full_chart", "docking", "hull_state", "tow", "heavy_weather"]:
		w.set(k, world.get(k))
	if w.passage != null:
		w.passage.reasons = r
		w.passage.fast_view = fv
		w.passage.time_warp = w
	var hud: Hud = world.get_node_or_null(^"Hud") as Hud
	if hud != null and hud.warp_chip != null:
		hud.warp_chip.warp = w
	world.add_child(w)
	return w
