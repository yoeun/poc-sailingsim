extends NavBot
## C9 Mooring (ticket 64): motor slowly head to wind up to the nearest ball's pick-up float, in
## neutral for the last metres, pick it up, lie 30 s, drop it, back away astern clear. Faults:
## "over_ball" motors straight over the ball at speed; "prop" crosses the pennant line at the
## float in gear.

var ball: MarkData
var pennant: MooringPennant
var md: ManualDocking


func faults() -> Dictionary:
	return {&"over_ball": "LESSON_C9_FAIL_OVER_BALL", &"prop": "LESSON_C9_FAIL_PROP"}


func _drive() -> void:
	if md == null:
		md = world.get(&"manual_docking") as ManualDocking
		var best: float = INF
		for m: MarkData in md.balls:
			if m.position.distance_to(p.pos) < best:
				best = m.position.distance_to(p.pos)
				ball = m
		pennant = md.pennants.get(ball.id)
	var bow: Vector2 = LearnMath.bow_point(p)
	var fl: Vector2 = pennant.float_pos
	# Pick up a little inside the pennant's length (the line slack: taking it up with the
	# bow beyond 8 m snaps the boat forward onto the ball).
	var aim: Vector2 = ball.position + (fl - ball.position) * 0.8
	var d: float = bow.distance_to(aim)
	match fault:
		&"over_ball":
			helm_to(ball.position)
			lever(4 if dist(ball.position) > 40.0 else 2)  # then glide over it in neutral
			return
		&"prop":
			_prop(fl)
			return
	match phase:
		0:
			helm_to(aim)
			var v: float = clampf(0.07 * (d - 1.0), 0.12, 1.6)  # wanted SOG (m/s)
			var want: int = 2
			if p.sog > v + 0.2:
				want = 1  # half astern to brake
			elif p.sog < v - 0.1:
				want = 3
			lever(want)
			if d < 1.5 and md.can_moor() == "" and queue_empty():
				cmd("secure")
				go(1)
		1:
			lever(2)
			if step_done(1):
				cmd("secure")
				go(2)
		2:
			rudder(0.0)
			lever(1)
			if dist(ball.position) > 35.0:
				lever(2)
	log_every(
		1.0,
		(
			"d %.1f ball %.1f u %.2f sog %.2f lever %d state %d hd %.0f"
			% [
				d,
				bow.distance_to(ball.position),
				p.u,
				p.sog,
				motor.step_index,
				md.state,
				rad_to_deg(p.heading)
			]
		)
	)


## Across the wind through the float with the engine ahead: the prop crosses the pennant.
func _prop(fl: Vector2) -> void:
	var across: Vector2 = (fl - ball.position).normalized().orthogonal()
	if phase == 0:
		mem["a"] = fl - across * 60.0
		mem["b"] = fl + across * 60.0
		go(1)
	var a: Vector2 = mem["a"]
	var b: Vector2 = mem["b"]
	if phase == 1:
		helm_to(a)
		lever(4)
		if dist(a) < 10.0:
			go(2)
	else:
		follow(a, b, 15.0)
		lever(3)
