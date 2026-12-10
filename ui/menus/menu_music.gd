class_name MenuMusic
extends Node
## The home screen's soundtrack (#29): "Seaside Evening" on the Music bus, faded in over
## FADE_IN_S when the menu opens and looped with an equal-power crossfade: XFADE_S before the
## track ends a second player starts it again from the top while the first fades out. The
## stream itself does not loop (its import has loop=false). #32: leaving the menu calls
## fade_out_and_free(), which moves it to the tree root so it outlives the menu's scene, fades it
## out over FADE_OUT_S and frees it.

const STREAM := preload("res://audio/music/menu_seaside_evening.ogg")
const XFADE_S: float = 4.0
const FADE_IN_S: float = 2.0
const FADE_OUT_S: float = 1.5
const SILENT_DB: float = -80.0

## The menu-open fade-in and the leaving fade-out, 0..1 (tweened).
var fade: float = 0.0
var players: Array[AudioStreamPlayer] = []

var _gain: Array[float] = [1.0, 0.0]  # per player, the crossfade's linear gain
var _cur: int = 0  # the player that carries the track (the incoming one during a crossfade)
var _xfade_t: float = -1.0  # seconds into the crossfade, -1 = none
var _fade_tween: Tween
var _leaving: bool = false


func _ready() -> void:
	for i: int in 2:
		var p := AudioStreamPlayer.new()
		p.name = "Deck%d" % i
		p.stream = STREAM
		p.bus = &"Music"
		p.volume_db = SILENT_DB
		add_child(p)
		players.append(p)
	players[0].play()
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "fade", 1.0, FADE_IN_S)
	_apply()


## #32: fades out over FADE_OUT_S and frees itself, surviving the scene change it is called before.
func fade_out_and_free() -> void:
	if _leaving or not is_inside_tree():
		return
	_leaving = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	reparent(get_tree().root)
	if _fade_tween != null:
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "fade", 0.0, FADE_OUT_S)
	_fade_tween.tween_callback(queue_free)


func leaving() -> bool:
	return _leaving


## True when a player at `pos` (s) into a track `length` s long should hand over.
static func should_crossfade(pos: float, length: float) -> bool:
	return pos >= length - XFADE_S


func crossfading() -> bool:
	return _xfade_t >= 0.0


## The player carrying the track now.
func current() -> AudioStreamPlayer:
	return players[_cur]


## Starts the next pass of the track on the other player and fades this one out.
func crossfade() -> void:
	if crossfading():
		return
	_cur = 1 - _cur
	players[_cur].play()
	_xfade_t = 0.0
	_gain[_cur] = 0.0


func _process(dt: float) -> void:
	if crossfading():
		_xfade_t += maxf(dt, 0.0)
		var x: float = clampf(_xfade_t / XFADE_S, 0.0, 1.0)
		_gain[_cur] = sin(x * PI * 0.5)
		_gain[1 - _cur] = cos(x * PI * 0.5)
		if x >= 1.0:
			players[1 - _cur].stop()
			_gain[1 - _cur] = 0.0
			_xfade_t = -1.0
	elif should_crossfade(current().get_playback_position(), STREAM.get_length()):
		crossfade()
	_apply()


func _apply() -> void:
	for i: int in players.size():
		var g: float = _gain[i] * fade
		players[i].volume_db = linear_to_db(g) if g > 0.0001 else SILENT_DB
