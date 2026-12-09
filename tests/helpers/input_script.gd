class_name InputScript
extends InputRecording
## Tests only (ticket 64): an input "recording" computed live by a scripted player. Each sim tick
## InputRouter.playback asks step(world, tick) for that tick's getter values ("steer",
## "main_trim", ...), held times ("h": { action: seconds }) and routed commands ("c": [names]),
## so the boat is driven exactly as by a player. Record it with InputRouter.recorder to get a
## plain recording of the same run.

var world: Node
var _step: Callable


func _init(id: StringName = &"", step: Callable = Callable()) -> void:
	lesson_id = id
	_step = step
	ticks = 1 << 30  # never finished: the lesson ends the run


func playback_step() -> Dictionary:
	var o: Dictionary = {}
	if _step.is_valid():
		o = _step.call(world, _playback_tick)
	_values.clear()
	for g: StringName in GETTERS:
		if o.has(String(g)):
			_values[g] = _encode(o[String(g)])
	_held.clear()
	var h: Dictionary = o.get("h", {})
	for k: Variant in h.keys():
		_held[StringName(str(k))] = float(h[k])
	_playback_tick += 1
	return {"c": o.get("c", []), "p": []}


func finished() -> bool:
	return false
