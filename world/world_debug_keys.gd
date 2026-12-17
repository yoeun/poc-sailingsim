class_name WorldDebugKeys
extends RefCounted
## The World's debug keys (debug builds only): [ and ] change the wind speed, , and . turn it,
## F9 toggles the test seabed and K cycles the weather. Moved out of World to keep it under the
## gdlint file limit (#120).

const SPEED_STEP_MPS: float = 1.0
const DIR_STEP_DEG: float = 10.0


## Acts on a pressed key; true when it was one of these keys (the caller marks it handled).
static func handle(world: Node, event: InputEvent) -> bool:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return false
	var w: Wind = Wind.main
	var speed: float = w.base_speed
	var from: float = w.base_from
	match key.keycode:
		KEY_BRACKETLEFT:
			speed = maxf(0.0, speed - SPEED_STEP_MPS)
		KEY_BRACKETRIGHT:
			speed += SPEED_STEP_MPS
		KEY_COMMA:
			from -= deg_to_rad(DIR_STEP_DEG)
		KEY_PERIOD:
			from += deg_to_rad(DIR_STEP_DEG)
		KEY_F9:
			world.call("set_test_seabed", not Seabed.depth_override.is_valid())
			return true
		KEY_K:
			(world.get("weather") as Weather).cycle_kind()
			return true
		_:
			return false
	w.set_now(from, speed, w.gustiness)
	return true
