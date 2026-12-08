class_name WindowTimer
extends RefCounted
## "Held for X s with at least 80% good" (ticket 57): fed every tick with whether the condition
## holds; done once a full window of window_s has been seen whose good time is at least
## fraction x window_s. The window slides: only the last window_s seconds count. Stays done until
## reset().

const EPS: float = 1e-6

var window_s: float
var fraction: float

var _segs: Array[Vector2] = []  # (seconds, 1 ok / 0 not), oldest first
var _total: float = 0.0
var _ok: float = 0.0
var _done: bool = false


func _init(window: float, frac: float = 0.8) -> void:
	window_s = window
	fraction = frac


func feed(ok: bool, dt: float) -> void:
	if _done or dt <= 0.0:
		return
	var o: float = 1.0 if ok else 0.0
	if not _segs.is_empty() and _segs[-1].y == o:
		_segs[-1].x += dt
	else:
		_segs.append(Vector2(dt, o))
	_total += dt
	_ok += dt * o
	while _total > window_s + EPS and not _segs.is_empty():
		var excess: float = _total - window_s
		var s: Vector2 = _segs[0]
		var cut: float = minf(excess, s.x)
		_total -= cut
		_ok -= cut * s.y
		if cut >= s.x - EPS:
			_segs.remove_at(0)
		else:
			_segs[0].x -= cut
	if _total >= window_s - EPS and _ok >= fraction * window_s - EPS:
		_done = true


func done() -> bool:
	return _done


## Good seconds in the current window (the checklist's progress).
func ok_seconds() -> float:
	return _ok


func reset() -> void:
	_segs.clear()
	_total = 0.0
	_ok = 0.0
	_done = false
