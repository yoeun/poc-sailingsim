extends LessonBot
## K2 Points of sail (ticket 64): sails each point on starboard tack (beam, broad, run, close
## reach, close-hauled) with the sails trimmed until its step ticks. Faults: "names" answers 2
## of the 5 names wrong; "short" holds each point only 20 s before moving on, so no hold ever
## completes and the time runs out.

const ORDER: Array[float] = [90.0, 125.0, 160.0, 67.0, 47.0]
const ORDER_STEP: Array[int] = [2, 3, 4, 1, 0]


func faults() -> Dictionary:
	return {&"names": "LESSON_K2_FAIL_NAMES", &"short": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 150.0 if fault == &"short" else 0.0


func quiz_answers() -> Array[bool]:
	if fault == &"names":
		return [true, false, true, false, true]
	return [true, true, true, true, true]


func _drive() -> void:
	var k: int = 0
	if fault == &"short":
		k = int(t / 20.0) % ORDER.size()
	else:
		while k < ORDER.size() - 1 and step_done(ORDER_STEP[k]):
			k += 1
	helm_twa(ORDER[k])
	trim()
	log_every(
		2.0,
		(
			"twa %.0f stw %.1f boom %.0f awa %.0f sheet %.2f m %s j %s"
			% [
				twa_deg(),
				stw_kn(),
				rad_to_deg(p.boom),
				rad_to_deg(p.awa),
				p.main_sheet,
				LearnMath.trim_ok(p, &"main"),
				LearnMath.trim_ok(p, &"jib")
			]
		)
	)
