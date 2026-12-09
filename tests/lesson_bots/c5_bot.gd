extends LessonBot
## C5 Sails and trim (ticket 64): hoist, unfurl, trim on a close reach; reef and roll the jib to
## 72% at 15 kn, reef 2 at 22 kn, easing the main to keep the heel down; shake both reefs out and
## unroll the jib at 10 kn. Fault "noreef2": never reefs at 22 kn and keeps the sheets in (at
## reef 1 with the jib rolled to 72% she stays under 35 degrees, so it is the time limit).

const TWA: float = 70.0


func faults() -> Dictionary:
	return {&"noreef2": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 300.0 if fault == &"noreef2" else 0.0


func _drive() -> void:
	var s: int = checker.current_step()
	helm_twa(TWA)
	var heel: float = absf(rad_to_deg(p.heel))
	var ease: float = clampf((heel - 18.0) * 0.04, 0.0, 0.5)
	if fault == &"noreef2" and s >= 5:
		ease = 0.0
	main_to(main_target() + ease)
	jib_to(jib_target() + ease * 0.5)
	if s == 3 and p.jib_furl > 0.72:  # hold the furl key until the jib is 72% out
		mem[&"furl_t"] = float(mem.get(&"furl_t", 0.0)) + DT
		hold("jib_furl", float(mem[&"furl_t"]))
	if not queue_empty():
		return
	match s:
		0:
			if controls.main_state == BoatControls.MainState.DOWN:
				cmd("main_hoist_drop")
		1:
			_once(&"unfurl", "furl_tap")
		3:
			if controls.reef == 0 and controls.main_state == BoatControls.MainState.UP:
				_once(&"reef1", "reef_in")
		5:
			if fault != &"noreef2" and controls.main_state == BoatControls.MainState.UP:
				_once(&"reef2", "reef_in")
		7:
			if controls.main_state == BoatControls.MainState.UP and controls.reef > 0:
				cmd("reef_out")
		8:
			_once(&"unfurl2", "furl_tap")
	log_every(
		5.0,
		(
			"step %d tws %.1f heel %.0f reef %d furl %.2f stw %.1f"
			% [s, tws_kn(), heel, controls.reef, p.jib_furl, stw_kn()]
		)
	)


func _once(key: StringName, command: String) -> void:
	if not mem.has(key):
		mem[key] = true
		cmd(command)
