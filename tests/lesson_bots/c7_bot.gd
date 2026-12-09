extends LessonBot
## C7 Heaving to (ticket 64): close-hauled on starboard, tacks with L2 held (the jib backed),
## eases the main to 0.41, puts the helm 30 degrees to windward and locks it, lies hove to; then
## unlocks, lets the jib cross, lets the main go until the bow is off and sails away on a beam
## reach. Faults: "jibe" unlocks during the hove-to minutes and jibes (main in); "noease" never
## eases the main (the time runs out).

const LOCK_DEG: float = 30.0
const HOVE_MAIN: float = 0.41


func faults() -> Dictionary:
	return {&"jibe": "LESSON_C7_FAIL_JIBE", &"noease": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 120.0 if fault == &"noease" else 0.0


func _drive() -> void:
	var s: int = checker.current_step()
	match phase:
		0:  # close-hauled, trimmed by angle of attack
			helm_twa(45.0)
			trim()
			if phase_t > 8.0:
				go(1)
		1:  # tack with L2 held: full helm to starboard through the wind
			hold("jib_trim", phase_t)
			rudder(1.0)
			main_to(0.08)
			if p.twa < 0.0:
				go(2)
		2:  # ease the main, the helm to windward (port tack: negative), then lock it
			hold("jib_trim", 5.0 + phase_t)
			main_to(0.08 if fault == &"noease" else HOVE_MAIN)
			rudder(-LOCK_DEG / p.cfg.rudder_max_deg)
			if absf(rad_to_deg(p.rudder) + LOCK_DEG) < 1.0 and s >= 2 and queue_empty():
				cmd("helm_lock")
				go(3)
		3:  # hove to: hands off
			rudder(0.0)
			if fault == &"jibe" and phase_t > 30.0:
				cmd("helm_lock")
				go(10)
			elif s == checker.steps.size() - 1 and queue_empty():
				cmd("helm_lock")
				go(4)
		4:  # under way again: let the jib cross, the main go until the bow is off
			jib_to(1.0)
			main_to(1.0)
			helm_twa(-100.0)
			if absf(twa_deg()) > 65.0 and phase_t > 3.0:
				go(5)
		5:
			helm_twa(-90.0)
			trim()
		10:  # fault: bear away onto a run (main let go, jib drawing), sheet in, then jibe
			main_to(1.0)
			jib_to(jib_target())
			helm_twa(-160.0)
			if twa_deg() < -150.0:
				go(12)
		12:
			main_to(0.2)
			jib_to(1.0)
			helm_twa(-165.0)
			if p.main_sheet < 0.22:
				go(11)
		11:
			main_to(0.2)
			jib_to(1.0)
			helm_twa(150.0)
	log_every(
		3.0,
		(
			"s %d twa %.0f stw %.1f rud %.0f lock %s backed %s main %.2f"
			% [
				s,
				twa_deg(),
				stw_kn(),
				rad_to_deg(p.rudder),
				controls.helm_lock.locked,
				controls.is_backed(),
				p.main_sheet
			]
		)
	)
