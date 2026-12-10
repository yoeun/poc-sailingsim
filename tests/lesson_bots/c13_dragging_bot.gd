extends EmergBot
## C13_dragging (ticket 64): anchored at 3:1 in 18 kn; when the anchor drags, motor up to it while
## the windlass raises it, motor on up wind over the anchorage's sand, stop, let go, fall back
## until it sets, then let out 5 m at a time to 7:1. Fault "stay": do nothing (time).

## The new spot: this far up wind of the dragged anchor, on the anchorage's flat sand (ticket 100:
## the shelf beyond it, where the first layout's spot was, is now deeper than 55 m of rode
## allows at 7:1).
const SPOT_UPWIND_M: float = 40.0

var spot: Vector2


func faults() -> Dictionary:
	return {&"stay": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 60.0 if fault == &"stay" else 0.0


func _drive() -> void:
	if spot == Vector2.ZERO:
		var from: float = wind_from()
		spot = (
			Vector2(runner.lesson.checker_params.get("anchor", p.pos))
			+ Vector2(sin(from), -cos(from)) * SPOT_UPWIND_M
		)
	var alarm: float = float(cval(&"alarm_at"))
	log_every(
		3.0,
		(
			"T %.0f H %.0f ph %d anchor %d rode %.1f scope %.2f drag %s sog %.2f d %.0f"
			% [
				anchor.tension(),
				anchor.holding_force(),
				phase,
				anchor.state,
				anchor.rode_out,
				anchor.scope(),
				anchor.dragging,
				p.sog,
				dist(spot)
			]
		)
	)
	if fault == &"stay" or alarm < 0.0:
		return
	match phase:
		0:  # raise, motoring gently up to the anchor
			if (
				queue_empty()
				and anchor.state != Anchor.State.RAISING
				and anchor.state != Anchor.State.UP
			):
				cmd("anchor_hold")
			helm_to(anchor.anchor_pos)
			throttle_to(3)
			if anchor.state == Anchor.State.UP:
				go(1)
		1:  # motor to the new spot
			helm_to(spot)
			throttle_to(4 if dist(spot) > 40.0 else 3)
			if dist(spot) < 12.0:
				go(2)
		2:  # stop head to wind, then let go
			helm(wind_from())
			throttle_to(2 if p.sog < 0.8 else 1)
			if p.sog < 0.8 and queue_empty():
				cmd("anchor_tap")
				go(3)
		3:  # fall back on it with the wind until it sets
			rudder(0.0)
			throttle_to(2)
			if anchor.state == Anchor.State.SET:
				go(4)
		4:  # let out to 7:1
			throttle_to(2)
			rudder(0.0)
			var depth: float = anchor.rode_out / maxf(anchor.scope(), 1e-3)
			if anchor.rode_target < 7.2 * depth and queue_empty():
				cmd("anchor_tap")  # 5 m more each tap
