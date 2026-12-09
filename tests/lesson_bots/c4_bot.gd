extends LessonBot
## C4 Compass course (ticket 64): motors onto the lesson's magnetic course and holds it.
## Fault "weave": swings 8 degrees either side of the course, so the window keeps restarting
## and the time runs out.


func faults() -> Dictionary:
	return {&"weave": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 150.0 if fault == &"weave" else 0.0


func _drive() -> void:
	var ck: Object = checker
	var course: float = ck.call(&"course_true")
	if fault == &"weave":
		course += deg_to_rad(8.0) * (1.0 if int(t / 12.0) % 2 == 0 else -1.0)
	helm(course)
	log_every(
		5.0, "hd %.1f stw %.1f depth %.1f" % [rad_to_deg(p.heading), stw_kn(), Seabed.depth(p.pos)]
	)
