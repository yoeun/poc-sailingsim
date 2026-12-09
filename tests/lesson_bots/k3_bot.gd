extends LessonBot
## K3 Tacking and jibing (ticket 64): four called tacks from close-hauled to close-hauled, then
## four called jibes from broad reach to broad reach with the main sheeted in first. Faults:
## "nocall" tacks without calls; "stall" stops the turn at 40 degrees with the sails let go;
## "crash" jibes with the main out (0.7); "loose" jibes with the main at 0.4; "nojibecall" jibes
## without calls; "irons" stops head to wind; "timeout" never tacks.

const CLOSE: float = 45.0
const BROAD: float = 150.0

var side: float = 1.0  # +1 = wind over starboard now
var target: float = CLOSE


func faults() -> Dictionary:
	return {
		&"nocall": "LESSON_K3_FAIL_TACK_CALLS",
		&"stall": "LESSON_K3_FAIL_SPEED",
		&"crash": "LEARN_FAIL_CRASH_JIBE",
		&"loose": "LESSON_K3_FAIL_JIBE_SHEET",
		&"nojibecall": "LESSON_K3_FAIL_JIBE_CALLS",
		&"irons": "LEARN_FAIL_IRONS",
		&"timeout": "LEARN_FAIL_TIME",
	}


func test_limit_s() -> float:
	return 90.0 if fault == &"timeout" else 0.0


func _jibing_faults() -> bool:
	return fault in [&"crash", &"loose", &"nojibecall"]


func _drive() -> void:
	var main_aoa: float = MAIN_AOA_DEG
	match phase:
		0:  # sail close-hauled (or, before jibes, a broad reach) and build speed
			if fault == &"timeout":
				helm_twa(side * CLOSE)
				trim()
				return
			var jibes: bool = steps_done() >= 4 or _jibing_faults()
			target = BROAD if jibes else CLOSE
			helm_twa(side * target)
			trim()
			if phase_t > (14.0 if jibes else 10.0) and stw_kn() > 4.0:
				go(3 if jibes else 1)
		1:  # tack: ready about, hard alee, turn through the wind
			var wait: float = 2.0
			helm_twa(side * CLOSE)
			trim()
			if fault == &"stall":  # pinch with the sails let go until she has lost her way
				wait = 16.0
				helm_twa(side * 25.0)
				main_to(0.5)
				jib_to(1.0)
			if phase_t >= wait - 2.0 and phase_t < wait - 2.0 + DT * 1.5 and fault != &"nocall":
				call_crew(&"ready_about")
			if phase_t >= wait:
				if fault != &"nocall":
					call_crew(&"hard_alee")
				side = -side
				go(2)
		2:  # turning onto the new tack
			if fault == &"irons":  # stop head to wind on the old side
				helm_twa(-side * 10.0)
				main_to(0.4)
				jib_to(0.6)
				return
			if fault == &"stall":
				helm_twa(side * 40.0)
				main_to(0.5)
				jib_to(1.0)
				log_every(2.0, "twa %.0f stw %.1f" % [twa_deg(), stw_kn()])
				return
			helm_twa(side * CLOSE)
			trim()
			if twa_deg() * side > 35.0 and phase_t > 6.0:
				go(0)
		3:  # jibe: sheet the main in, call, turn the stern through the wind
			helm_twa(side * BROAD)
			var sheet: float = 0.15
			if fault == &"crash":
				sheet = 0.7
			elif fault == &"loose":
				sheet = 0.4
			main_to(sheet)
			jib_to(jib_target())
			if absf(p.main_sheet - sheet) < 0.02 and phase_t > 3.0:
				if fault != &"nojibecall":
					call_crew(&"ready_to_jibe")
				go(4)
		4:
			helm_twa(side * BROAD)
			main_to(p.main_sheet)
			jib_to(jib_target())
			if phase_t >= 2.0:
				if fault != &"nojibecall":
					call_crew(&"jibe_ho")
				side = -side
				go(5)
		5:  # turning; keep the main in until the boom has crossed, then ease
			helm_twa(side * BROAD)
			jib_to(jib_target())
			if phase_t < 6.0:
				main_to(p.main_sheet)
			else:
				trim(main_aoa)
				if phase_t > 10.0:
					go(0)
	log_every(
		2.0,
		"twa %.0f stw %.1f main %.2f steps %d" % [twa_deg(), stw_kn(), p.main_sheet, steps_done()]
	)
