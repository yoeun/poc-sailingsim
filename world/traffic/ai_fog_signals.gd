class_name AiFogSignals
extends Node
## AI boats in Learn's thick fog (ticket 62, COLREGs Rules 35 and 19): every AI boat under way
## within RANGE_M of the player sounds its own fog signal every INTERVAL_S (the first at a random
## 0..INTERVAL_S offset from the seeded RNG): power-driven boats (motorboats, the freighter, a
## sloop under engine) one prolonged blast, sloops under sail one prolonged and two short. The
## blasts are positional one-shot cues (Cues, audio/cue_table.tres: inverse distance, unit size
## 50 m, silent beyond 3,700 m): the freighter's horn at 90 Hz, the others' at 180 Hz. While
## the fog is in, Traffic caps every AI boat at SAFE_KN (safe speed). FogOverlay owns and ticks
## it (sim seconds).

signal sounded(boat_id: StringName, kind: StringName)

const INTERVAL_S: float = 120.0
const RANGE_M: float = 3704.0  # 2 nm
const SAFE_KN: float = 5.0
const KN: float = 0.514444
const HORN_Y_M: float = 3.0
const PROLONGED_CUE: StringName = &"fog_horn_prolonged"
const SHORT_CUE: StringName = &"fog_horn_short"
const SHIP_CUE: StringName = &"ship_horn_prolonged"
const RNG_OFFSET: int = 62

var traffic: Traffic
var play_sounds: bool = true  # tests turn the audio off
var active: bool = false

var _t: float = 0.0  # sim seconds ticked
var _next: Dictionary = {}  # boat id -> _t of its next signal
var _blasts: Array[Dictionary] = []  # { "at": _t, "cue": StringName, "boat": AiBoat }
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = Game.rng_seed(Game.RNG_TRAFFIC) + RNG_OFFSET


## One sim step; on = the fog is in (FogOverlay at half density or more).
func tick(dt: float, on: bool) -> void:
	_t += dt
	active = on
	set_cap(on)
	if not on or traffic == null:
		_next.clear()
		_blasts.clear()
		return
	var pp: Vector2 = _player_pos()
	for b: AiBoat in traffic.boats():
		if not b.is_moving() or b.pos.distance_to(pp) > RANGE_M:
			_next.erase(b.id)
			continue
		if not _next.has(b.id):
			_next[b.id] = _t + _rng.randf_range(0.0, INTERVAL_S)
		elif _t >= float(_next[b.id]) - 1e-6:
			_sound(b)
			_next[b.id] = float(_next[b.id]) + INTERVAL_S
	_play_due()


## Safe speed (Rule 19): Traffic caps every AI boat at SAFE_KN while on.
func set_cap(on: bool) -> void:
	if traffic != null and is_instance_valid(traffic):
		traffic.speed_cap_mps = SAFE_KN * KN if on else INF


## The Rule 35 signal this AI boat gives: one prolonged and two short under sail, else one
## prolonged (power-driven and making way).
static func kind_for(b: AiBoat) -> StringName:
	if int(b.vessel()["kind"]) == Colregs.Kind.SAIL:
		return &"one_prolonged_two_short"
	return &"prolonged"


## Seconds until this boat's next signal (INF when it gives none now; tests).
func next_in(id: StringName) -> float:
	return float(_next[id]) - _t if _next.has(id) else INF


func _sound(b: AiBoat) -> void:
	var kind: StringName = kind_for(b)
	var ship: bool = b.type == AiBoat.Type.FREIGHTER
	var at: float = _t
	for long: Variant in CrewCommands.PATTERNS.get(kind, []):
		var cue: StringName = SHORT_CUE
		if bool(long):
			cue = SHIP_CUE if ship else PROLONGED_CUE
		_blasts.append({"at": at, "cue": cue, "boat": b})
		at += (
			(CrewCommands.PROLONGED_S if bool(long) else CrewCommands.SHORT_S) + CrewCommands.GAP_S
		)
	sounded.emit(b.id, kind)


func _play_due() -> void:
	var i: int = 0
	while i < _blasts.size():
		var bl: Dictionary = _blasts[i]
		if float(bl["at"]) > _t + 1e-6:
			i += 1
			continue
		_blasts.remove_at(i)
		var o: Variant = bl["boat"]
		if not play_sounds or not is_instance_valid(o):
			continue
		var b: AiBoat = o as AiBoat
		if b.is_inside_tree():
			Cues.play(bl["cue"], Vector3(b.pos.x, HORN_Y_M, b.pos.y))


func _player_pos() -> Vector2:
	var v: Dictionary = traffic.player_vessel()
	if not v.is_empty():
		return v["pos"]
	if traffic.player != null and traffic.player.physics != null:
		return traffic.player.physics.pos
	return Vector2.ZERO
