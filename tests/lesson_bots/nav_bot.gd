class_name NavBot
extends LessonBot
## Tests only (ticket 64, lessons K6, C8, C9, C11): LessonBot plus route following (a line with
## cross-track correction, so tidal currents in a pass do not set the boat onto a mark), sailing
## a heading with trimmed sails, and the engine and anchor by their buttons.

const LOOKAHEAD_M: float = 25.0


## Steer along the line a -> b (the point lookahead metres past the boat's projection on it).
func follow(a: Vector2, b: Vector2, lookahead: float = LOOKAHEAD_M, gain: float = 1.0) -> void:
	helm(line_heading(a, b, lookahead), gain)


func line_heading(a: Vector2, b: Vector2, lookahead: float = LOOKAHEAD_M) -> float:
	var ab: Vector2 = b - a
	var len: float = ab.length()
	if len < 1e-3:
		return bearing_to(b)
	var u: Vector2 = ab / len
	var s: float = clampf((p.pos - a).dot(u) + lookahead, 0.0, len + lookahead)
	return bearing_to(a + u * s)


## Metres the boat has gone past b along a -> b (negative before it).
func past(a: Vector2, b: Vector2) -> float:
	var u: Vector2 = (b - a).normalized()
	return (p.pos - b).dot(u)


## Sails trimmed for the wind, the jib out.
func sail_trim() -> void:
	trim()


## The engine: start it when off (lever to neutral first).
func engine_on() -> void:
	if motor.state == Motor.State.OFF and queue_empty():
		if motor.step_index != 2:
			throttle_to(2)
		else:
			cmd("engine_toggle")


func engine_off() -> void:
	if motor.state == Motor.State.RUNNING and queue_empty():
		if motor.step_index != 2:
			throttle_to(2)
		else:
			cmd("engine_toggle")


func running() -> bool:
	return motor.state == Motor.State.RUNNING


## Lever to step index i, one press per tick.
func lever(i: int) -> void:
	throttle_to(i)


## A one-shot action: true the first time key is asked for (mem flag).
func once(key: String) -> bool:
	if mem.has(key):
		return false
	mem[key] = true
	return true


func gate_centre(channel: StringName, order: int) -> Vector2:
	for g: Dictionary in Channels.gates(channel):
		if int(g["order"]) == order:
			return g["centre"]
	return Vector2.ZERO
