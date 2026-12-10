extends NavBot
## K6 Aids to navigation (ticket 64): sail in along the pass's centreline on a beam reach, on to
## the anchorage marker, tack round and sail out along the centreline, then the marks quiz.
## Faults: "wrong" comes up from the south just west of the pass and leaves the green can 1 to
## starboard; "quiz" answers 7 of 10.

var g1: Vector2
var g2: Vector2
var dir: Vector2
var marker: Vector2


func faults() -> Dictionary:
	return {&"wrong": "SKILL_CHANNEL_FAIL", &"quiz": "LESSON_FAIL_QUIZ"}


func quiz_answers() -> Array[bool]:
	var out: Array[bool] = []
	for i: int in 10:
		out.append(i < (7 if fault == &"quiz" else 10))
	return out


func _drive() -> void:
	if g1 == Vector2.ZERO:
		g1 = gate_centre(&"blue_lagoon_pass", 1)
		g2 = gate_centre(&"blue_lagoon_pass", 2)
		dir = (g2 - g1).normalized()
		marker = mark_pos(StringName(str(runner.lesson.checker_params.get("marker", ""))))
	trim()
	if fault == &"wrong":
		_wrong()
		return
	match phase:
		0:  # in along the centreline
			follow(g1 - dir * 600.0, g2 + dir * 40.0)
			if past(g1, g2) > 30.0:
				go(1)
		1:  # on to the marker
			follow(g2, marker)
			if dist(marker) < 20.0:
				go(2)
		2:  # tack round: main in, through the wind to 200
			main_to(0.2)
			helm_deg(205.0)
			if absf(angle_difference(p.heading, deg_to_rad(205.0))) < deg_to_rad(10.0):
				go(3)
		3:  # out along the centreline
			follow(marker, g2)
			if dist(g2) < 60.0:
				go(4)
		4:
			follow(g2, g1 - dir * 200.0)
	log_every(
		5.0,
		(
			"pos %s hd %.0f stw %.1f step %d"
			% [p.pos.round(), rad_to_deg(p.heading), stw_kn(), steps_done()]
		)
	)


## Up the outside of the reef from the south, green can 1 left to starboard.
func _wrong() -> void:
	var a: Vector2 = old_layout(Vector2(2836.0, 380.0))
	match phase:
		0:
			helm_to(a)
			if dist(a) < 25.0:
				go(1)
		1:
			follow(a, old_layout(Vector2(2836.0, 150.0)))
