extends Node
## Autoload Cues (ticket 26): plays one-shot cues by name from audio/cue_table.tres on their bus,
## 2D or at a world point, with at most MAX_VOICES at once (when full, the quietest one-shot is
## dropped: the new one when it is the quietest, else the quietest playing). A cue with a caption
## key sends its caption ("[Thunder]") to the HUD caption line unless captions are off
## (Settings accessibility/captions, on by default; the switch is ticket 52's).

signal played(name: StringName)  # tests listen to this
signal caption_shown(text: String)  # ui/hud/captions.gd shows it

const MAX_VOICES := 32
const TABLE_PATH := "res://audio/cue_table.tres"

var table: CueTable
var captions_enabled: bool = true

var _voices: Array[Dictionary] = []  # {player: Node, db: float, bus: StringName}
var _rng := RandomNumberGenerator.new()
var _warned: Dictionary = {}  # cue names already reported missing


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	table = load(TABLE_PATH) as CueTable
	if table == null:
		table = CueTable.new()
	captions_enabled = bool(Settings.get_value("accessibility", "captions", true))
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)


## Ticket 52: the Accessibility > Captions toggle applies at once.
func _on_settings_changed(section: String, key: String, _value: Variant) -> void:
	if section == "accessibility" and (key == "captions" or key == ""):
		set_caption_enabled(bool(Settings.get_or_default("accessibility", "captions")))


## Plays cue `name` once: at the world point `at` when the cue is positional (Vector3.INF = 2D),
## volume_offset_db added to the table's level (thunder by distance), variant picks one of its
## streams (-1 = random).
func play(
	name: StringName, at: Vector3 = Vector3.INF, volume_offset_db: float = 0.0, variant: int = -1
) -> void:
	var cue: CueDef = table.get_cue(name)
	if cue == null or cue.streams.is_empty():
		if not _warned.has(name):
			_warned[name] = true
			push_warning("Cues: no cue %s" % name)
		return
	_prune()
	var db: float = cue.volume_db + volume_offset_db
	if _voices.size() >= MAX_VOICES:
		var q: int = _quietest()
		if float(_voices[q]["db"]) > db:
			return  # the new one is the quietest: dropped
		_stop_voice(q)
	var i: int = variant if variant >= 0 else _rng.randi_range(0, cue.streams.size() - 1)
	var stream: AudioStream = cue.streams[clampi(i, 0, cue.streams.size() - 1)]
	var player: Node = _make_player(cue, at)
	player.set(&"stream", stream)
	player.set(&"bus", cue.bus)
	player.set(&"volume_db", db)
	player.set(&"pitch_scale", _rng.randf_range(cue.pitch_min, cue.pitch_max))
	add_child(player)
	if player is AudioStreamPlayer3D:
		(player as AudioStreamPlayer3D).global_position = at
	player.connect(&"finished", _on_finished.bind(player))
	player.call(&"play")
	_voices.append({"player": player, "db": db, "bus": cue.bus})
	played.emit(name)
	if cue.caption_key != "" and captions_enabled:
		caption_shown.emit(tr(cue.caption_key))


func set_caption_enabled(on: bool) -> void:
	captions_enabled = on


## One-shots playing now.
func voice_count() -> int:
	_prune()
	return _voices.size()


## Is any cue on the Alarms bus playing (AudioDirector ducks Music and Ambience)?
func alarm_playing() -> bool:
	_prune()
	for v: Dictionary in _voices:
		if v["bus"] == &"Alarms":
			return true
	return false


## Stops every one-shot (tests, scene changes).
func stop_all() -> void:
	while not _voices.is_empty():
		_stop_voice(_voices.size() - 1)


func _make_player(cue: CueDef, at: Vector3) -> Node:
	if cue.positional and at != Vector3.INF:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = cue.unit_size
		p3.max_distance = cue.max_distance if cue.max_distance > 0.0 else cue.unit_size * 60.0
		return p3
	return AudioStreamPlayer.new()


func _quietest() -> int:
	var best: int = 0
	for i in _voices.size():
		if float(_voices[i]["db"]) < float(_voices[best]["db"]):
			best = i
	return best


func _stop_voice(i: int) -> void:
	var p: Node = _voices[i]["player"]
	_voices.remove_at(i)
	if is_instance_valid(p):
		p.call(&"stop")
		p.queue_free()


func _prune() -> void:
	var i: int = 0
	while i < _voices.size():
		var p: Node = _voices[i]["player"]
		if not is_instance_valid(p) or p.is_queued_for_deletion():
			_voices.remove_at(i)
		else:
			i += 1


func _on_finished(player: Node) -> void:
	for i in _voices.size():
		if _voices[i]["player"] == player:
			_voices.remove_at(i)
			break
	player.queue_free()
