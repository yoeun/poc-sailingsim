extends LessonBot
## C6 Sailing skills (ticket 64): out of irons as in K4 (drift back, jib held out, then bear away
## on starboard tack), a run at 168 degrees with the jib poled out to windward for a minute,
## back to a beam reach, reef 1 at speed, then drop the main and roll the jib away. Faults:
## "irons" heads back into the wind and stops after step 1; "reefslow" lets the sails go until
## she is under 2 kn before reefing, so the reef does not count and the time runs out.

const RUN_TWA: float = 168.0


func faults() -> Dictionary:
	return {&"irons": "LEARN_FAIL_IRONS", &"reefslow": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 300.0 if fault == &"reefslow" else 0.0


func _drive() -> void:
	var s: int = checker.current_step()
	match s:
		0:
			_out_of_irons()
		1:
			if fault == &"irons":
				helm_twa(0.0)
				main_to(0.4)
				jib_to(0.6)
				return
			_wing()
		2:
			_reef()
		3:
			helm_twa(90.0)
			if not queue_empty():
				return
			if controls.main_state == BoatControls.MainState.UP:
				# The main comes down from reef 2 (two presses of reef in, then hold it).
				cmd("reef_in" if controls.reef < 2 else "main_hoist_drop")
			if p.jib_furl > 0.5 and not mem.has(&"furl"):
				mem[&"furl"] = true
				cmd("furl_tap")
	log_every(
		3.0,
		(
			"s %d twa %.0f stw %.1f poled %s main %d reef %d furl %.2f"
			% [s, twa_deg(), stw_kn(), p.jib_poled, controls.main_state, controls.reef, p.jib_furl]
		)
	)


func _out_of_irons() -> void:
	var a: float = twa_deg()
	if phase == 0:
		rudder(1.0 if p.u < 0.0 else -1.0)
		main_to(0.4)
		jib_to(0.6)
		hold("jib_trim", t)
		if a >= 60.0:
			go(1)
	else:
		trim()
		if a < 85.0 and stw_kn() < 3.0:
			main_to(0.8)
		if p.u < 0.3:
			rudder(0.0)
		else:
			helm_twa(95.0)
		if a < 45.0 and p.u < 0.0:
			go(0)


func _wing() -> void:
	# Bear away gradually (the main eased first), then pole the jib out once the wind is aft.
	var target: float = minf(RUN_TWA, 95.0 + phase_t * 6.0) if phase == 1 else RUN_TWA
	helm_twa(target, 0.8)
	main_to(main_target())
	if twa_deg() > 160.0:
		if not p.jib_poled:  # ease all the way and keep holding the ease (L1) to pole it out
			out["jib_ease"] = 1.0
			mem[&"ease_t"] = float(mem.get(&"ease_t", 0.0)) + DT
			hold("jib_ease", float(mem[&"ease_t"]))
	else:
		jib_to(jib_target())


func _reef() -> void:
	var slow: bool = fault == &"reefslow"
	helm_twa(90.0)
	if slow and stw_kn() > 1.5 and not mem.has(&"reefed"):
		main_to(1.0)
		jib_to(1.0)
		return
	trim()
	if not queue_empty():
		return
	if not mem.has(&"reefed") and controls.main_state == BoatControls.MainState.UP:
		if slow or (stw_kn() > 4.0 and absf(twa_deg()) < 110.0):
			mem[&"reefed"] = true
			cmd("reef_in")
