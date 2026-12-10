extends NavBot
## C11 Weather and lee shores (ticket 64): both forecast questions right, the reef 1 / jib 75%
## plan; then beam reaches north and south across the squall's track (so its front finds the
## boat), sheets eased when she heels; after the front a long beam reach north, away from the
## lee shore. Faults: "forecast" answers a forecast question wrong; "no_reef" picks a plan with
## no reef and never reefs; "lee" tacks and bears away for the shore until inside 100 m.

const HEEL_EASE_DEG: float = 20.0

var side: float = 1.0  # +1: heading north (345), -1: south (165)
var cc: Object  # the lesson checker (c11_checker.gd)


func faults() -> Dictionary:
	return {
		&"forecast": "LESSON_FAIL_QUIZ",
		&"no_reef": "LESSON_C11_FAIL_NO_REEF",
		&"lee": "LESSON_C11_FAIL_LEE_SHORE",
	}


func quiz_answers() -> Array[bool]:
	match fault:
		&"forecast":
			return [true, false]
		&"no_reef":
			return [true, true, false]
	return [true, true, true]


func _drive() -> void:
	cc = checker
	var cell: SquallCell = cc.get(&"cell") as SquallCell
	if cell == null:
		return  # still at the dock (the quizzes run with the clock stopped)
	var heading: float = deg_to_rad(345.0 if side > 0.0 else 165.0)
	if not step_done(2):
		# Across the squall's track: turn back when more than 150 m off it.
		var dir: Vector2 = cell.velocity.normalized()
		var off: float = (p.pos - cell.center).cross(dir)
		var north_rate: float = Vector2(0.0, -1.0).cross(dir)  # d(off)/dm sailing north
		if absf(off) > 150.0 and phase_t > 30.0:
			var want: float = -signf(off * north_rate)
			if want != side:
				side = want
				go(phase + 1)
	elif fault == &"lee":
		# Tack onto port (165), then bear away for the shore without jibing: a broad reach on 240
		# (165 off the 75 wind) meets the lee_shore_line from where the front leaves her.
		if not mem.has("on_port") and absf(angle_difference(p.heading, deg_to_rad(165.0))) < 0.3:
			mem["on_port"] = true
		heading = deg_to_rad(240.0 if mem.has("on_port") else 165.0)
	else:
		side = 1.0
		heading = deg_to_rad(345.0)
	_sail(heading)
	log_every(
		10.0,
		(
			"pos %s hd %.0f stw %.1f heel %.0f tws %.1f reef %d shore %.0f step %d"
			% [
				p.pos.round(),
				rad_to_deg(p.heading),
				stw_kn(),
				rad_to_deg(p.heel),
				tws_kn(),
				controls.reef,
				float(cc.call(&"shore_distance")),
				steps_done()
			]
		)
	)


## Steer for heading; a tack (main in) when the turn goes through the wind; ease in the gusts.
func _sail(heading: float) -> void:
	var turning: bool = absf(angle_difference(p.heading, heading)) > deg_to_rad(30.0)
	helm(heading)
	trim()
	if turning:
		main_to(0.25)
	elif absf(rad_to_deg(p.heel)) > HEEL_EASE_DEG:
		main_to(minf(1.0, main_target() + 0.35))
