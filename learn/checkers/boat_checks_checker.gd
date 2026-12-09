class_name BoatChecksChecker
extends LogbookChecker
## Logbook rule "boat_checks" (ticket 60, spec section 25): during one stay in harbour (docked, or
## anchored or moored within HARBOUR_M of a dock) the player switches the battery (to 1, 2 or
## Both) and the nav lights, VHF and instruments breakers from off to on by hand, gets an
## answered radio check, and then leaves (more than HARBOUR_M from every dock) between sunset
## and sunrise. Leaving by day, or with a check missing, ends the stay with nothing; the next
## stay starts again. Hears the `systems` and `radio_check` events (BoatSystems through
## Logbook / LessonRunner). Cruise boats keep their switches, so the player shuts down first.

const SKILL_ID: StringName = &"boat_checks"
const HARBOUR_M: float = 500.0
const NIGHT_ELEV_DEG: float = 0.0  # sunset to sunrise (NavLights' rule)
const SWITCHES: Array[StringName] = [&"battery", &"nav_lights", &"vhf", &"instruments"]

var systems: BoatSystems  # the battery's position when a stay starts (Logbook gives it)
var docking: DockingSequence  # default world.docking
var docks: Array[Vector2] = []  # dock positions (default the docking's docks)
var in_stay: bool = false
var done: Dictionary = {}  # &"battery", &"nav_lights", &"vhf", &"instruments", &"radio" → true
var check_step: int = -1

var _battery_off: bool = false  # the battery was Off during this stay (or when it began)


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	check_step = add_step("SKILL_BOAT_CHECKS_STEP")


func _tick(_dt: float) -> void:
	if not resolve():
		return
	_resolve_harbour()
	var dist: float = dock_distance()
	if not in_stay:
		if in_harbour(dist):
			_begin_stay()
		return
	if dist <= HARBOUR_M:
		return
	in_stay = false  # left harbour
	if all_done() and is_night():
		complete_step(check_step)


func _begin_stay() -> void:
	in_stay = true
	done.clear()
	_battery_off = systems != null and not systems.battery_on


func _on_event(name: StringName, data: Dictionary) -> void:
	if not in_stay:
		return
	match name:
		&"systems":
			var what := StringName(str(data.get("what", "")))
			var v: Variant = data.get("value")
			if what == &"battery":
				if int(v) == BoatSystems.Battery.OFF:
					_battery_off = true
				elif _battery_off:
					done[&"battery"] = true
			elif what in SWITCHES and v is bool and bool(v):
				done[what] = true
		&"radio_check":
			if bool(data.get("answered", false)):
				done[&"radio"] = true


func all_done() -> bool:
	for k: StringName in SWITCHES:
		if not done.has(k):
			return false
	return done.has(&"radio")


static func is_night() -> bool:
	return SunCalc.elevation_deg(Clock.game_time) < NIGHT_ELEV_DEG


## Docked, or anchored (set) or moored within HARBOUR_M of a dock.
func in_harbour(dist: float) -> bool:
	if docking != null and docking.state == DockingSequence.State.DOCKED:
		return true
	if dist > HARBOUR_M:
		return false
	var moored: bool = docking != null and docking.state == DockingSequence.State.MOORED
	return moored or (anchor != null and anchor.state == Anchor.State.SET)


## Metres from the boat to the nearest dock (INF without docks).
func dock_distance() -> float:
	var best: float = INF
	for p: Vector2 in docks:
		best = minf(best, physics.pos.distance_to(p))
	return best


func _resolve_harbour() -> void:
	if docking == null and world != null and &"docking" in world:
		docking = world.get(&"docking") as DockingSequence
	if docks.is_empty() and docking != null:
		for d: DockData in docking.docks:
			docks.append(d.position)
	if systems == null:
		var b: Node = _boat()
		if b != null and &"systems" in b:
			systems = b.get(&"systems") as BoatSystems
