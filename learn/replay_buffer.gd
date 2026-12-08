class_name ReplayBuffer
extends RefCounted
## The last 10 s of a lesson (ticket 57): a ring of 100 frames 0.1 s apart, each { "t", "pos",
## "heading", "heel", "boom", "jib", "jib_side", "others": [{ "kind", "id", "pos", "heading" }] }.
## Checkers add their own objects (a dummy, encounter boats, marks) for the next frame through
## LessonRunner.replay_extra. The results card plays it back from above (ReplayView).

const SIZE: int = 100
const EVERY_S: float = 0.1
const EPS: float = 1e-6

var frames: Array[Dictionary] = []  # oldest first, at most SIZE

var _since: float = INF
var _extra: Array[Dictionary] = []


## Adds an object to the next recorded frame.
func add_extra(kind: StringName, id: StringName, pos: Vector2, heading: float) -> void:
	_extra.append({"kind": kind, "id": id, "pos": pos, "heading": heading})


## Called every sim tick; records a frame every EVERY_S of sim time.
func tick(t: float, dt: float, physics: BoatPhysics) -> void:
	_since += dt
	if _since < EVERY_S - EPS or physics == null:
		return
	_since = 0.0
	record(t, physics)


func record(t: float, p: BoatPhysics) -> void:
	(
		frames
		. append(
			{
				"t": t,
				"pos": p.pos,
				"heading": p.heading,
				"heel": p.heel,
				"boom": p.boom,
				"jib": p.jib_angle,
				"jib_side": signf(p.jib_angle),
				"others": _extra.duplicate(),
			}
		)
	)
	_extra.clear()
	while frames.size() > SIZE:
		frames.remove_at(0)


func is_empty() -> bool:
	return frames.is_empty()


## Seconds covered (last frame's t minus the first's).
func span() -> float:
	if frames.size() < 2:
		return 0.0
	return float(frames[-1]["t"]) - float(frames[0]["t"])


## The frame at time offset s from the first one (nearest earlier, no blending of others;
## pose fields interpolated).
func sample(s: float) -> Dictionary:
	if frames.is_empty():
		return {}
	var t0: float = float(frames[0]["t"])
	var t: float = t0 + s
	for i: int in range(frames.size() - 1):
		var a: Dictionary = frames[i]
		var b: Dictionary = frames[i + 1]
		if t <= float(b["t"]):
			var dt: float = maxf(float(b["t"]) - float(a["t"]), EPS)
			var f: float = clampf((t - float(a["t"])) / dt, 0.0, 1.0)
			return {
				"t": t,
				"pos": (a["pos"] as Vector2).lerp(b["pos"], f),
				"heading": lerp_angle(float(a["heading"]), float(b["heading"]), f),
				"heel": lerpf(float(a["heel"]), float(b["heel"]), f),
				"boom": lerpf(float(a["boom"]), float(b["boom"]), f),
				"jib": lerpf(float(a["jib"]), float(b["jib"]), f),
				"others": a["others"],
			}
	return frames[-1]
