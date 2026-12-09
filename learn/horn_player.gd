class_name HornPlayer
extends Node
## The boat's horn (ticket 59, Learn): plays a sound signal pattern from CrewCommands.PATTERNS,
## a prolonged blast (5 s, horn_prolonged.ogg) or a short one (1 s, horn_short.ogg) with 1 s
## gaps, on the Boat bus (the mix has no separate SFX bus). A new pattern stops the last one.
## Real time (the horn is heard, not simulated); advance() steps it, _process calls it.

const PROLONGED: AudioStream = preload("res://audio/sfx/horn_prolonged.ogg")
const SHORT: AudioStream = preload("res://audio/sfx/horn_short.ogg")
const BUS: StringName = &"Boat"
const VOLUME_DB: float = -6.0

var kind: StringName = &""  # the pattern playing, &"" when silent
var total_s: float = 0.0  # its length (one prolonged, two short: 9 s)
var elapsed_s: float = 0.0
var _starts: Array[float] = []  # each blast's start time in the pattern
var _long: Array[bool] = []
var _next: int = 0  # the next blast to start
var _player: AudioStreamPlayer


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "Horn"
	_player.bus = BUS
	_player.volume_db = VOLUME_DB
	add_child(_player)


func play(pattern: StringName) -> void:
	stop()
	var blasts: Array = CrewCommands.PATTERNS.get(pattern, [])
	if blasts.is_empty():
		return
	kind = pattern
	total_s = CrewCommands.pattern_seconds(pattern)
	var t: float = 0.0
	for b: Variant in blasts:
		_starts.append(t)
		_long.append(bool(b))
		t += (CrewCommands.PROLONGED_S if bool(b) else CrewCommands.SHORT_S) + CrewCommands.GAP_S
	advance(0.0)


func stop() -> void:
	kind = &""
	total_s = 0.0
	elapsed_s = 0.0
	_starts.clear()
	_long.clear()
	_next = 0
	if _player != null:
		_player.stop()


func is_playing() -> bool:
	return kind != &""


func _process(delta: float) -> void:
	if is_playing():
		advance(delta)


## Moves the pattern on by dt seconds: starts the blasts that are due, ends it after total_s.
func advance(dt: float) -> void:
	if not is_playing():
		return
	elapsed_s += dt
	while _next < _starts.size() and elapsed_s >= _starts[_next] - 1e-6:
		if _player != null:
			_player.stream = PROLONGED if _long[_next] else SHORT
			_player.play()
		_next += 1
	if elapsed_s >= total_s - 1e-6:
		stop()
