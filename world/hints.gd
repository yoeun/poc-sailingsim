class_name Hints
extends Node
## First-time hints (ticket 51, spec I26): six short cards in the HUD's lesson card slot, each
## shown once ever the first time its situation comes up in Cruise (Settings section "hints",
## key = id). Off in Learn mode and when Settings gameplay/tutorial_hints is off (ticket 52's
## Gameplay switch). One card at a time; the others wait in a queue. A card stays SHOW_S or until
## its hinted action is done. World ticks it from sim_step, so a paused game pauses the hints.

const IDS: Array[StringName] = [&"steer", &"trim", &"tack", &"dock", &"trade", &"chart"]
const SECTION := "hints"
const SETTINGS_SECTION := "gameplay"
const SETTINGS_KEY := "tutorial_hints"
const TEXT_KEYS: Dictionary = {
	&"chart": "HINT_CHART",
	&"steer": "HINT_STEER",
	&"trim": "HINT_TRIM",
	&"tack": "HINT_TACK",
	&"dock": "HINT_DOCK",
	&"trade": "HINT_TRADE",
}
const SHOW_S: float = 12.0
const CHART_DELAY_S: float = 30.0  # after the game starts
const STEER_DONE_S: float = 10.0  # of steering by hand
const STEER_MIN: float = 0.1  # stick deflection that counts as steering
const BEST_AOA_DEG: float = 14.0  # the middle of the HUD's 8-20 degree trim band
const TRIM_OFF_DEG: float = 15.0
const TRIM_OFF_S: float = 5.0
const TRIM_OK_DEG: float = 5.0
const TRIM_OK_S: float = 5.0
const TACK_TWA_DEG: float = 55.0
const TACK_HOLD_S: float = 30.0
const UPWIND_DEG: float = 45.0  # a destination within this of the wind's direction is upwind
const DOCK_NEAR_M: float = 400.0

var physics: BoatPhysics
var controls: BoatControls
var autopilot: Autopilot
var card: HintCard  # null: hints are tracked but nothing is drawn (tests)
## () -> bool sources the World wires (tests stub them).
var chart_open: Callable = Callable()
var trade_open: Callable = Callable()
var near_dock: Callable = Callable()  # () -> bool: within DOCK_NEAR_M of a dock zone
var steer_source: Callable = Callable()  # () -> float, default InputRouter.steer()

var queue: Array[StringName] = []
var current: StringName = &""
var shown_s: float = 0.0  # how long the current card has been up

var _game_s: float = 0.0
var _was_auto: bool = false
var _steer_s: float = 0.0
var _trim_bad_s: float = 0.0
var _trim_ok_s: float = 0.0
var _beat_s: float = 0.0
var _tacked: bool = false


func _init() -> void:
	name = "Hints"


func _ready() -> void:
	_was_auto = autopilot != null and autopilot.enabled
	if not Events.tacked.is_connected(_on_tacked):
		Events.tacked.connect(_on_tacked)


func _exit_tree() -> void:
	if Events.tacked.is_connected(_on_tacked):
		Events.tacked.disconnect(_on_tacked)


## Is the Gameplay "Tutorial hints" setting on (default on)?
static func enabled() -> bool:
	return bool(Settings.get_value(SETTINGS_SECTION, SETTINGS_KEY, true))


## Hints run only in Cruise with the setting on.
static func active() -> bool:
	return Game.mode == &"cruise" and enabled()


static func seen(id: StringName) -> bool:
	return bool(Settings.get_value(SECTION, String(id), false))


## Puts the bound input of each {action} in a hint for the device ("{engine}" -> "A"), so a
## rebinding (ticket 52) shows in the hints at once.
static func fill_text(t: String, device: StringName = &"") -> String:
	if device == &"":
		device = InputRouter.last_device()
	var out: String = t
	var re := RegEx.create_from_string("\\{([a-z_]+)\\}")
	for m: RegExMatch in re.search_all(t):
		var chip: String = HudStyle.chip_text(StringName(m.get_string(1)), device)
		out = out.replace(m.get_string(0), chip if chip != "" else m.get_string(1))
	return out


## Settings > Gameplay "Show hints again" (ticket 52): every hint can show once more.
static func reset_all() -> void:
	for id: StringName in IDS:
		Settings.set_value(SECTION, String(id), false)


## Queues hint id unless it was ever shown (or is queued or up already). Recorded as seen in
## Settings when its card appears.
func show_hint(id: StringName) -> void:
	if not active() or seen(id) or current == id or queue.has(id) or not TEXT_KEYS.has(id):
		return
	queue.append(id)
	if current == &"":
		_next()


## One simulation tick (World.sim_step).
func tick(dt: float) -> void:
	if not active():
		if current != &"":
			_dismiss()
		queue.clear()
		return
	_game_s += dt
	_watch(dt)
	if current == &"":
		return
	shown_s += dt
	if shown_s >= SHOW_S or _done(dt):
		_dismiss()


func _watch(dt: float) -> void:
	if _game_s >= CHART_DELAY_S:
		show_hint(&"chart")
	var auto: bool = autopilot != null and autopilot.enabled
	if _was_auto and not auto:
		show_hint(&"steer")
	_was_auto = auto
	if physics == null:
		return
	var hand: bool = not auto
	var off: float = _worst_trim_off()
	_trim_bad_s = _trim_bad_s + dt if hand and off > TRIM_OFF_DEG else 0.0
	if _trim_bad_s >= TRIM_OFF_S:
		show_hint(&"trim")
	_beat_s = _beat_s + dt if hand and _beating_to_upwind_destination() else 0.0
	if _beat_s >= TACK_HOLD_S:
		show_hint(&"tack")
	if _call_bool(near_dock):
		show_hint(&"dock")
	if _call_bool(trade_open):
		show_hint(&"trade")


## Is the hinted action done for the card that is up?
func _done(dt: float) -> bool:
	match current:
		&"chart":
			return _call_bool(chart_open)
		&"steer":
			var auto: bool = autopilot != null and autopilot.enabled
			if not auto and absf(_steer()) > STEER_MIN:
				_steer_s += dt
			return _steer_s >= STEER_DONE_S
		&"trim":
			_trim_ok_s = _trim_ok_s + dt if _worst_trim_off() <= TRIM_OK_DEG else 0.0
			return _trim_ok_s >= TRIM_OK_S
		&"tack":
			return _tacked
	return false


func _next() -> void:
	current = queue.pop_front() if not queue.is_empty() else &""
	shown_s = 0.0
	_steer_s = 0.0
	_trim_ok_s = 0.0
	_tacked = false
	if current == &"":
		return
	Settings.set_value(SECTION, String(current), true)
	if card != null:
		card.show_text(fill_text(tr(String(TEXT_KEYS[current]))))


func _dismiss() -> void:
	current = &""
	if card != null:
		card.hide_card()
	_next()


## Degrees the worse-trimmed sail (of those set) is off the middle of its trim band; 0 when no
## sail is set.
func _worst_trim_off() -> float:
	var off: float = 0.0
	var main_up: bool = controls == null or controls.main_state != BoatControls.MainState.DOWN
	if main_up:
		off = maxf(off, absf(rad_to_deg(physics.main_aoa) - BEST_AOA_DEG))
	if physics.jib_furl > 0.05:
		off = maxf(off, absf(rad_to_deg(physics.jib_aoa) - BEST_AOA_DEG))
	return off


## Close-hauled (TWA under TACK_TWA_DEG) with auto-sail's destination upwind.
func _beating_to_upwind_destination() -> bool:
	if autopilot == null or autopilot.destination_kind == &"" or Wind.main == null:
		return false
	if absf(rad_to_deg(physics.twa)) >= TACK_TWA_DEG:
		return false
	var d: Vector2 = autopilot.destination - physics.pos
	if d.length() < 1.0:
		return false
	var bearing: float = atan2(d.x, -d.y)
	var off: float = absf(angle_difference(bearing, Wind.main.base_from))
	return off < deg_to_rad(UPWIND_DEG)


func _steer() -> float:
	if steer_source.is_valid():
		return float(steer_source.call())
	return InputRouter.steer()


func _on_tacked() -> void:
	_tacked = true


static func _call_bool(c: Callable) -> bool:
	return c.is_valid() and bool(c.call())
