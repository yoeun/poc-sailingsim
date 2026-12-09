extends MarinaBot
## K8 Leaving and returning (ticket 64): start in neutral, cast off, back out of the slip, motor
## out of the entrance, hoist the main and unfurl the jib, round the two practice marks under
## power and sail, come back, furl and drop, then motor into visitor slip 3 and secure. Faults:
## "touch" casts off and drives hard ahead into the finger; "slow" waits out a short limit.

const BERTH := "port_calder_visitor#2"


func faults() -> Dictionary:
	return {&"touch": "LEARN_FAIL_HARD_TOUCH", &"slow": "LEARN_FAIL_TIME"}


func test_limit_s() -> float:
	return 60.0 if fault == &"slow" else 0.0


func mark(i: int) -> Vector2:
	return checker.params.get("mark%d" % i, Vector2.ZERO) as Vector2


## Trim what is set; the boom is kept in while the main is down (a loose boom swinging
## across is a crash jibe too).
func sails() -> void:
	if controls.main_state == BoatControls.MainState.UP:
		trim()
	else:
		main_to(0.2)
		jib_to(jib_target())


func _drive() -> void:
	if fault == &"slow":
		return
	match phase:
		0:
			if start_engine():
				go(1)
		1:
			cast_off()
			if docking().state == ManualDocking.State.FREE:
				mem["start"] = p.pos
				go(2)
		2:
			if fault == &"touch":
				throttle_to(5)
				rudder(1.0)
				return
			throttle_to(1)
			helm_astern(berth_heading("port_calder_visitor#0") + PI)
			if dist(mem["start"]) > 17.0:
				go(3)
		3:
			throttle_to(3)
			if absf(p.u) < 0.2 or phase_t > 4.0:
				reset_route()
				go(4)
		4:  # out of the marina; hoist and unfurl outside
			follow(
				[FAIRWAY + Vector2(-30, 0), ENTRANCE_GAP, ENTRANCE_POINT, OUT_GATE], 4, 12.0, 15.0
			)
			if _wp == 3 and dist(OUT_GATE) < 15.0:
				reset_route()
				go(5)
		5:  # round both marks to port, passing 15 m off
			var m1: Vector2 = mark(1)
			var m2: Vector2 = mark(2)
			var side := Vector2(-1.0, -0.35).normalized() * 15.0
			sails()
			# Sails up once she points for the first mark (a beam reach): never on the run out.
			var on_course: bool = absf(angle_difference(p.heading, bearing_to(m1))) < 0.3
			if on_course and not mem.has("hoist"):
				mem["hoist"] = true
				cmd("main_hoist_drop")
			if controls.main_state == BoatControls.MainState.UP and not mem.has("unfurl"):
				mem["unfurl"] = true
				cmd("furl_tap")
			if follow(
				[
					m1 + side,
					m1 + side + Vector2(-60, -120),
					m2 + side,
					m2 + Vector2(40, -30),
					m2 + Vector2(60, 20)
				],
				4,
				15.0,
				15.0
			):
				reset_route()
				go(6)
		6:  # home: furl and drop near the entrance, motor in, secure in slip 3
			sails()
			var home: bool = follow([OUT_GATE, ENTRANCE_POINT], 4, 15.0, 20.0)
			if dist(ENTRANCE_POINT) < 300.0 and not mem.has("furl"):
				mem["furl"] = true
				cmd("furl_tap")
			if p.jib_furl <= 0.05:
				drop_main()
			if home:
				go(7)
		7:
			log_every(
				2.0,
				(
					"dock st %s s %.1f lat %.2f u %.2f hd %.0f pos %s"
					% [
						mem.get("dock_stage", 0),
						mem.get("s", 0.0),
						mem.get("lat", 0.0),
						p.u,
						rad_to_deg(p.heading),
						p.pos
					]
				)
			)
			if dock_in(BERTH, 15.0, -1.0):
				go(8)
		8:
			throttle_to(2)
			if queue_empty() and not mem.has("secure"):
				mem["secure"] = true
				cmd("secure")
	log_every(
		10.0,
		(
			"pos %s hd %.0f u %.2f step %d wp %d done %d"
			% [p.pos.round(), rad_to_deg(p.heading), p.u, motor.step_index, _wp, steps_done()]
		)
	)
