class_name AutoChannel
extends RefCounted
## Auto-sail through marked channels (ticket 37): when a leg to the destination would cross a
## channel's gates, Channels.route_via gives waypoints on the channel's centreline (lead-in,
## each gate's centre, lead-out); auto-sail steers at the next one until the boat is past it
## (across the line through it, square to the leg in) or within REACH_M, then at the destination.
## in_channel(): within CLEAR_M of the next waypoint or of the last one passed; there auto-sail
## steers straight down the centreline, motoring when it is too close to the wind to sail
## (Autopilot._channel_steer), instead of tacking or gybing across the channel.

const REACH_M: float = 15.0
const CLEAR_M: float = 100.0

var points: Array[Vector2] = []
var from: Vector2 = Vector2.ZERO  # where the leg to points[0] starts
var used: bool = false  # this leg goes through a channel
var passed: int = 0  # waypoints passed on this leg


## A new leg from boat position `pos` to `dest`.
func plan(pos: Vector2, dest: Vector2) -> void:
	points = Channels.route_via(pos, dest)
	from = pos
	used = not points.is_empty()
	passed = 0


func clear() -> void:
	points.clear()
	used = false


func active() -> bool:
	return not points.is_empty()


## Within CLEAR_M of the next waypoint or of the last one passed.
func in_channel(pos: Vector2) -> bool:
	if not used:
		return false
	if active() and pos.distance_to(points[0]) < CLEAR_M:
		return true
	return passed > 0 and pos.distance_to(from) < CLEAR_M


## Drops the waypoints the boat at pos is past.
func advance(pos: Vector2) -> void:
	while not points.is_empty():
		var leg: Vector2 = points[0] - from
		var past: bool = leg.length_squared() > 1e-6 and (pos - points[0]).dot(leg) >= 0.0
		if not past and pos.distance_to(points[0]) > REACH_M:
			return
		from = points[0]
		points.remove_at(0)
		passed += 1


## The point to steer at: the next waypoint, else dest.
func point(dest: Vector2) -> Vector2:
	return points[0] if not points.is_empty() else dest


func to_dict() -> Dictionary:
	return {
		"points": points.map(func(p: Vector2) -> Array: return [p.x, p.y]),
		"from": [from.x, from.y],
		"used": used,
		"passed": passed,
	}


func from_dict(d: Dictionary) -> void:
	points.clear()
	for p: Variant in d.get("points", []):
		points.append(AutoNav.vec(p))
	from = AutoNav.vec(d.get("from", [0.0, 0.0]))
	used = bool(d.get("used", not points.is_empty()))
	passed = int(d.get("passed", 0))
