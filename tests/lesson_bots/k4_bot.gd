extends LessonBot
## K4 Out of irons (ticket 64): drift back with the helm over until the bow falls off to put
## the wind on the named side, then trim and bear away to a beam reach. Faults: "wrong" sails
## off on the other tack; "slow" just sits in irons until the time runs out.

var side: float = 1.0


func faults() -> Dictionary:
	return {&"wrong": "LESSON_K4_FAIL_WRONG_TACK", &"slow": "LEARN_FAIL_TIME"}


func _drive() -> void:
	if fault == &"slow":
		return
	side = -1.0 if fault == &"wrong" else 1.0
	var a: float = twa_deg() * side
	if phase == 0:
		# Going backwards the stern follows the rudder the other way: the bow falls off to
		# `side` while the jib is held out to push it.
		rudder(side if p.u < 0.0 else -side)
		main_to(0.4)
		if fault == &"wrong":
			jib_to(0.0)  # sheeted hard on its own side, not held: she falls off the other way
		else:
			jib_to(0.6)
			hold("jib_trim", t)  # held out: the bow falls off to `side`
		if a >= (40.0 if fault == &"wrong" else 60.0):
			go(1)
	else:
		trim()
		if a < 85.0 and stw_kn() < 3.0:
			main_to(0.8)  # main eased: no weather helm while she is slow and bearing away
		if p.u < 0.3:
			rudder(0.0)
		else:
			helm_twa(95.0 * side)
		if a < 45.0 and p.u < 0.0:
			go(0)
	log_every(1.0, "twa %.0f u %.2f stw %.2f" % [twa_deg(), p.u, stw_kn()])
