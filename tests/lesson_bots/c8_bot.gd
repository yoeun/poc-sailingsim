extends NavBot
## C8 Anchoring (ticket 64): engine on, jib in, main sheeted hard, motor to 60 m downwind of
## spot 1, then head to wind up to it, braking to a stop; "Prepare to anchor" on the way, "Let
## go" when stopped with the bow over the spot; drift back to 5:1, half astern 20 s, raise,
## motor off at 2 kn. Faults: "coral" anchors on spot 2; "short_scope" stops the rode short
## (1.7:1, a tap while it pays out) and backs hard until it drags (3:1 holds against this
## engine); "no_call" drops with the anchor button, no "Let go" (that drop does not count:
## time out).

const APPROACH_M: float = 60.0

var target: Vector2
var spots: Array = []


func faults() -> Dictionary:
	return {
		&"coral": "LESSON_C8_FAIL_CORAL",
		&"short_scope": "LESSON_C8_FAIL_DRAGGED",
		&"no_call": "LEARN_FAIL_TIME",
	}


func test_limit_s() -> float:
	return 620.0 if fault == &"no_call" else 0.0


func _drive() -> void:
	if spots.is_empty():
		spots = checker.params.get("spots", [])
		target = spots[1] if fault == &"coral" else spots[0]
	var down: Vector2 = Vector2(sin(wind_from() + PI), -cos(wind_from() + PI))
	var a: Vector2 = target + down * APPROACH_M
	var bow: Vector2 = anchor.bow()
	main_to(0.0)
	var d: float = bow.distance_to(target)
	match phase:
		0:  # engine on, jib rolled away (the main stays up, sheeted hard in: it luffs head to wind)
			if once("furl"):
				cmd("furl_tap")
			engine_on()
			rudder(0.0)
			if running():
				go(1)
		1:  # to the approach point
			helm_to(a)
			lever(5 if dist(a) > 150.0 else (4 if dist(a) > 40.0 else 3))
			if dist(a) < 12.0:
				go(2)
		2:  # head to wind up to the spot
			follow(a, target - down * 20.0, 15.0)
			var v: float = clampf(0.06 * (d - 2.0), 0.0, 1.4)
			var want: int = 2
			if p.sog > v + 0.15:
				want = 1
			elif p.sog < v - 0.1 and d > 2.0:
				want = 3
			lever(want)
			if d < APPROACH_M and once("prepare"):
				call_crew(&"prepare_to_anchor")
			if d < 3.5 and p.sog < 0.15 and motor.step_index == 2 and queue_empty():
				if fault == &"no_call":
					cmd("anchor_tap")
				else:
					call_crew(&"let_go")
				go(3)
		3:  # drift back while the rode pays out
			lever(2)
			rudder(0.0)
			if fault == &"short_scope" and anchor.state == Anchor.State.DROPPING:
				if not anchor.paused and anchor.rode_out >= 1.7 * anchor.depth_at_anchor():
					if once("pause"):
						cmd("anchor_tap")
			if anchor.state == Anchor.State.SET:
				if fault == &"short_scope":
					go(4)
				elif step_done(4):
					go(4)
				elif phase_t > 20.0 and once("more"):
					cmd("anchor_tap")  # let out 5 m more
		4:  # set it
			lever(0 if fault == &"short_scope" else 1)
			if step_done(5):
				go(5)
		5:  # raise it
			lever(2)
			if once("raise"):
				cmd("anchor_hold")
			if anchor.hint == "MSG_MOTOR_TO_ANCHOR" or anchor.paused:
				helm_to(anchor.anchor_pos)
				lever(3)
			if anchor.state == Anchor.State.UP:
				go(6)
		6:  # under way, away from the shallows
			helm(wind_from() + PI)
			lever(5)
	log_every(
		3.0,
		(
			"d %.1f sog %.2f lever %d anchor %d rode %.1f scope %.2f step %d"
			% [
				d,
				p.sog,
				motor.step_index,
				anchor.state,
				anchor.rode_out,
				anchor.scope(),
				steps_done()
			]
		)
	)
