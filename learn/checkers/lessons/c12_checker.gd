extends RoadChecker
## Lesson C12 Rules of the road: day, night, fog (ticket 64). Seven encounters under sail
## (RoadChecker, EncounterJudge with K5's rules). Part 1 at noon: crossing power from starboard,
## port tack meets starboard tack, overtaking. Part 2: the clock jumps to 21:00; before each of
## head-on power, windward boat and crossing power from starboard a one-question card asks
## "What vessel is this?" with the matching night_lights picture (tag = the boat's kind and the
## side the player sees). Part 3: fog (FogOverlay) and a 6 kn wind; a FogSignalChecker runs to
## the end (late signal, or over 4 kn for 30 s, fails); one head-on power boat at 5 kn, heard
## before it is seen: the player gives way (Rule 19: in fog nobody stands on). The last step
## completes when that encounter resolves with no fog fail.

const KINDS: Array[StringName] = [
	&"crossing_power_starboard",
	&"sail_port_starboard",
	&"overtaking",
	&"head_on_power",
	&"sail_windward_leeward",
	&"crossing_power_starboard",
	&"head_on_power",
]
const NIGHT_FIRST: int = 3
const FOG_INDEX: int = 6
const NIGHT_H: float = 21.0
const SETTLE_S: float = 20.0
const WINDWARD_NIGHT: int = 4
const FOG_WIND_KN: float = 6.0
const FOG_SPEED_KN: float = 5.0
## Bank pictures (night_lights tags) the encounters can show.
const CONFIGS: Array[String] = [
	"power_ahead",
	"power_starboard",
	"power_port",
	"power_astern",
	"sail_ahead",
	"sail_starboard",
	"sail_astern",
]

var fog_checker: FogSignalChecker
var light_config: String = ""
var _enc_steps: Array[int] = []
var _light_steps: Dictionary = {}  # encounter index -> step index
var _fog_step: int = -1


func _build_steps() -> void:
	for i: int in KINDS.size():
		if i >= NIGHT_FIRST and i < FOG_INDEX:
			_light_steps[i] = add_step("LESSON_C12_STEP_LIGHTS")
		_enc_steps.append(add_step("LESSON_C12_STEP_%d" % (i + 1)))
	_fog_step = add_step("LESSON_C12_STEP_FOG")


func kinds() -> Array[StringName]:
	return KINDS


func step_of(i: int) -> int:
	return _enc_steps[i]


func ready_for(i: int) -> bool:
	if i == 0 and elapsed < SETTLE_S:
		return false  # let her settle on her course and speed first
	if i == FOG_INDEX:
		var fog: FogOverlay = world.get(&"fog") as FogOverlay
		return fog == null or fog.is_full()
	if i == 1 and twa_deg() >= 0.0:
		show_hint("LESSON_C12_HINT_PORT")
		return false
	if i == WINDWARD_NIGHT and twa_deg() <= 0.0:
		# On starboard tack the windward boat shows her green light (the bank's picture).
		show_hint("LESSON_C12_HINT_STARBOARD")
		return false
	return true


func relative_for(i: int) -> Dictionary:
	if i == FOG_INDEX:
		return {"speed_kn": FOG_SPEED_KN}
	if KINDS[i] == &"sail_windward_leeward":
		return {"min_m": 500.0}
	return {}


func _spawned(i: int) -> void:
	if i == FOG_INDEX:
		judge.force_give_way = true
	if _light_steps.has(i):
		light_config = config_of(judge.other, pos())
		quiz_requested.emit(&"night_lights", 1, 1, {"tags": [StringName(light_config)]})


func on_quiz_result(correct: int, _total: int) -> void:
	if correct >= 1:
		complete_step(_light_steps.get(index, -1))
	else:
		fail_now("LESSON_C12_FAIL_LIGHTS_" + light_config.to_upper())


func _passed(i: int) -> void:
	if i == NIGHT_FIRST - 1:
		var now_h: float = fposmod(Clock.game_time / 3600.0, 24.0)
		Clock.skip_game_seconds(fposmod(NIGHT_H - now_h, 24.0) * 3600.0)
	elif i == FOG_INDEX - 1:
		_start_fog()
	elif i == FOG_INDEX:
		complete_step(_fog_step)


func _start_fog() -> void:
	var fog: FogOverlay = world.get(&"fog") as FogOverlay
	if fog != null:
		fog.set_active(true)
	var p: BoatPhysics = physics()
	var from: float = Wind.main.speed_from_at(p.pos).y
	Wind.main.set_target(from, FOG_WIND_KN * KN, Wind.main.gustiness)
	fog_checker = FogSignalChecker.new()
	fog_checker.hint.connect(show_hint)
	fog_checker.setup(world, {"signals": 1000}, mode)


func _tick(dt: float) -> void:
	if fog_checker != null:
		fog_checker.tick(world, dt)
		if fog_checker.result == Result.FAILED:
			fail_now(fog_checker.fail_reason, fog_checker.fail_args)
			return
	super(dt)


func _on_event(name: StringName, data: Dictionary) -> void:
	if fog_checker != null:
		fog_checker.on_event(name, data)
		if fog_checker.result == Result.FAILED:
			fail_now(fog_checker.fail_reason, fog_checker.fail_args)
			return
	super(name, data)


## The night_lights picture of `other` seen from `from`: its kind and the side it shows.
static func config_of(other: AiBoat, from: Vector2) -> String:
	var kind: String = "sail" if other.type == AiBoat.Type.SLOOP else "power"
	var rel: float = Colregs.rel_bearing_deg(other.pos, other.heading, from)
	var side: String = "astern"
	if rel <= 10.0 or rel >= 350.0:
		side = "ahead"
	elif rel < 112.5:
		side = "starboard"
	elif rel > 247.5:
		side = "port"
	var c: String = kind + "_" + side
	if not CONFIGS.has(c):  # the bank has no sail_port picture: the mirror image
		c = kind + "_starboard"
	return c
