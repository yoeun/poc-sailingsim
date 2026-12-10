extends EmergBot
## C13_engine (ticket 64): motoring to Palm Cay's anchorage; when the engine dies, unroll the jib
## and reach on to the anchorage, roll the jib away and round up head to wind, let go once
## stopped and fall back until the anchor sets at 5:1. Fault "drift": no sail (time).

var spot: Vector2  # the lesson's anchorage


func faults() -> Dictionary:
	return {&"drift": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 120.0 if fault == &"drift" else 0.0


func _drive() -> void:
	if spot == Vector2.ZERO:
		spot = runner.lesson.checker_params.get("anchorage", Vector2.ZERO)
	log_every(
		5.0,
		(
			"anchor %d scope %.1f sog %.2f d %.0f furl %.2f"
			% [anchor.state, anchor.scope(), p.sog, dist(spot), p.jib_furl]
		)
	)
	var at: float = float(cval(&"started_at"))
	if at < 0.0 or fault == &"drift":
		helm_to(spot)
		return
	match phase:
		0:  # sail up: unroll the jib
			if queue_empty():
				cmd("furl_tap")
			go(1)
		1:  # reach on to the anchorage
			helm_to(spot)
			trim()
			if dist(spot) < 45.0:
				cmd("furl_tap")
				go(2)
		2:  # round up head to wind and stop
			helm(wind_from())
			jib_to(1.0)
			if p.sog < 0.8 and anchor.state == Anchor.State.UP and queue_empty():
				cmd("anchor_tap")
				go(3)
		3:  # fall back until it sets
			rudder(0.0)
