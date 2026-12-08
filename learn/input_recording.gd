class_name InputRecording
extends RefCounted
## The player's input over a lesson, one frame per sim tick (ticket 57, spec section 30), for
## automated lesson tests: InputRouter.recorder records it (F7 in Learn, debug builds), and
## InputRouter.playback replays it into a fresh, seeded World, which then runs exactly the same.
## Frame (delta encoded, only ticks where something happened are stored): { "i": tick index,
## "v": { getter: value, ... only values that changed }, "c": [commands fired since the last
## tick], "p": [[hold command, fraction], ...] (hold_progress firings), "h": { action: held time }
## (every held table action, each tick it is held) }.

const VERSION: int = 1
const GETTERS: Array[StringName] = [
	&"steer",
	&"steer_is_keyboard",
	&"main_trim",
	&"main_ease",
	&"jib_trim",
	&"jib_ease",
	&"look_stick"
]
## Actions whose held time BoatControls reads.
const HELD: Array[StringName] = [&"jib_trim", &"jib_ease", &"jib_furl"]

var lesson_id: StringName
var frames: Array = []  # Dictionaries, by increasing "i"
var ticks: int = 0  # ticks recorded (or played back) so far

var _last: Dictionary = {}  # getter -> last recorded value
var _cmds: Array = []  # commands fired since the last record_tick
var _holds: Array = []  # [name, fraction] since the last record_tick
# playback
var _frame_i: int = 0
var _values: Dictionary = {}
var _held: Dictionary = {}
var _playback_tick: int = 0


## Recorder side: InputRouter connects these to its signals while recording.
func on_command(name: StringName) -> void:
	_cmds.append(String(name))


func on_hold_progress(name: StringName, fraction: float) -> void:
	_holds.append([String(name), fraction])


## Records this tick's getter values (only those that changed), the commands and hold firings
## since the last tick and the held times.
func record_tick(router: Node) -> void:
	var f: Dictionary = {}
	var v: Dictionary = {}
	for g: StringName in GETTERS:
		var val: Variant = _encode(router.call(g))
		if not _last.has(g) or _last[g] != val:
			v[String(g)] = val
			_last[g] = val
	if not v.is_empty():
		f["v"] = v
	if not _cmds.is_empty():
		f["c"] = _cmds.duplicate()
		_cmds.clear()
	if not _holds.is_empty():
		f["p"] = _holds.duplicate()
		_holds.clear()
	var h: Dictionary = {}
	for a: StringName in HELD:
		var t: float = float(router.call(&"held_time", a))
		if t > 0.0:
			h[String(a)] = t
	if not h.is_empty():
		f["h"] = h
	if not f.is_empty():
		f["i"] = ticks
		frames.append(f)
	ticks += 1


static func _encode(val: Variant) -> Variant:
	if val is Vector2:
		return [(val as Vector2).x, (val as Vector2).y]
	return val


func save(path: String) -> void:
	var d: Dictionary = {
		"version": VERSION, "lesson_id": String(lesson_id), "ticks": ticks, "frames": frames
	}
	var dir: String = path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("Recording not written: %s" % path)
		return
	f.store_string(JSON.stringify(d, "", false, true))
	f.close()


## null when the file is missing or unreadable.
static func load_from(path: String) -> InputRecording:
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return null
	var d: Dictionary = parsed
	var r := InputRecording.new()
	r.lesson_id = StringName(str(d.get("lesson_id", "")))
	r.frames = d.get("frames", []) as Array
	r.ticks = int(d.get("ticks", 0))
	return r


# --- playback ---


## Rewinds playback to tick 0 (InputRouter.playback's setter calls it).
func start_playback() -> void:
	_frame_i = 0
	_values.clear()
	_held.clear()
	_playback_tick = 0


## Applies this tick's frame (if any): values, held times; returns the commands and hold
## firings to emit: { "c": Array, "p": Array }.
func playback_step() -> Dictionary:
	var out: Dictionary = {"c": [], "p": []}
	_held.clear()
	while _frame_i < frames.size() and int((frames[_frame_i] as Dictionary)["i"]) < _playback_tick:
		_frame_i += 1
	if _frame_i < frames.size():
		var f: Dictionary = frames[_frame_i]
		if int(f["i"]) == _playback_tick:
			var v: Dictionary = f.get("v", {})
			for k: String in v.keys():
				_values[StringName(k)] = v[k]
			var h: Dictionary = f.get("h", {})
			for k: String in h.keys():
				_held[StringName(k)] = float(h[k])
			out["c"] = f.get("c", [])
			out["p"] = f.get("p", [])
			_frame_i += 1
	_playback_tick += 1
	return out


## The recorded value of getter g at the current tick (the last change before it).
func value(g: StringName) -> Variant:
	var v: Variant = _values.get(g, null)
	if g == &"look_stick":
		if v is Array and (v as Array).size() == 2:
			return Vector2(float(v[0]), float(v[1]))
		return Vector2.ZERO
	if g == &"steer_is_keyboard":
		return bool(v) if v != null else false
	return float(v) if v != null else 0.0


func held(action: StringName) -> float:
	return float(_held.get(action, 0.0))


## Ticks played back so far.
func played() -> int:
	return _playback_tick


func finished() -> bool:
	return _playback_tick >= ticks
