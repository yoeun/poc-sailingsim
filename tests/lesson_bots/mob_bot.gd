class_name MobBot
extends LessonBot
## Tests only (ticket 64): crew-overboard recoveries for K7 and C10's bots. Under sail a
## figure-8 (as ticket 35's test: reach off, tack, come back below the dummy, a close-reach
## approach easing the sheets, shooting up to brake); under power a turn back to a point
## downwind of the dummy, then slowly into the wind with the gear in neutral for the last metres.
## `rush` (a bad run) keeps the speed on into the dummy.

var rush: bool = false
var no_call: bool = false
var rp: int = 0  # recovery phase
var rp_t: float = 0.0
var side: float = 1.0
var drop_seen: float = -1.0
var _run: int = -1


func mobc() -> MobLessonChecker:
	return checker as MobLessonChecker


func dummy_pos() -> Vector2:
	return mobc().dummy.pos


func dropped() -> bool:
	return mobc() != null and mobc().dummy != null and mobc().dummy.dropped


func bow() -> Vector2:
	return p.pos + p.forward() * MobChecker.BOW_M


## Call within a second of the drop (once per run); resets the recovery when a new run starts.
func watch_drop() -> bool:
	if mobc().run != _run:
		_run = mobc().run
		drop_seen = -1.0
		rp = 0
		rp_t = 0.0
	if not dropped():
		return false
	if drop_seen < 0.0:
		drop_seen = t
	if not no_call and t - drop_seen >= 1.0 and t - drop_seen < 1.0 + DT * 1.5:
		call_crew(&"man_overboard")
	return true


func twa_of(h: float) -> float:
	return rad_to_deg(angle_difference(h, wind_from()))


## A heading no closer to the wind than min_deg.
func clamp_twa(h: float, min_deg: float) -> float:
	var a: float = twa_of(h)
	if absf(a) < min_deg:
		a = min_deg * (1.0 if a >= 0.0 else -1.0)
	return heading_for_twa(a)


func _set_rp(n: int) -> void:
	rp = n
	rp_t = 0.0


func sheets(ease: bool) -> void:
	if ease:
		main_to(0.5)  # luffing, but never over 0.5: a boom crossing then is no crash jibe
		jib_to(1.0)
	else:
		trim()
	if absf(twa_deg()) > 140.0:
		main_to(0.3)  # near dead downwind: the main in, so a jibe is never a crash jibe


## One tick of the figure-8 under sail.
func recover_sail() -> void:
	rp_t += DT
	var d: Vector2 = dummy_pos()
	match rp:
		0:
			side = 1.0 if p.twa >= 0.0 else -1.0
			_set_rp(1)
		1:  # reach off
			helm_twa(90.0 * side)
			sheets(false)
			if t - drop_seen > 14.0:
				side = -side
				_set_rp(2)
		2:  # tack
			helm_twa(70.0 * side)
			sheets(false)
			if twa_deg() * side > 40.0:
				_set_rp(3)
		3:  # back to the point the approach starts from
			var aim: Vector2 = (
				d
				- (
					Vector2(sin(heading_for_twa(60.0 * side)), -cos(heading_for_twa(60.0 * side)))
					* 45.0
				)
			)
			helm(clamp_twa(bearing_to(aim), 50.0))
			sheets(p.sog > 1.6)
			if dist(aim) < 12.0:
				_set_rp(4)
		4:  # the approach
			var bd: float = bow().distance_to(d)
			var h: float = bearing_to(d)
			if rush:
				helm(clamp_twa(h, 38.0))
				sheets(false)
				return
			var want: float = clampf(0.06 * bd, 0.35, 1.4)
			if bd < 10.0 and p.sog > want + 0.15:
				helm_twa(12.0 * side)  # shoot up toward the wind to brake
			else:
				helm(clamp_twa(h, 38.0))
			sheets(p.sog > want)
	log_every(
		2.0, "rp %d bow %.1f sog %.2f twa %.0f" % [rp, bow().distance_to(d), p.sog, twa_deg()]
	)


## One tick of the recovery under power (main down, jib furled).
func recover_power() -> void:
	rp_t += DT
	var d: Vector2 = dummy_pos()
	var down: Vector2 = Vector2(sin(wind_from() + PI), -cos(wind_from() + PI))
	match rp:
		0:  # round to a point 45 m downwind of the dummy
			var aim: Vector2 = d + down * 45.0
			helm_to(aim)
			throttle_to(4)
			if dist(aim) < 10.0:
				_set_rp(1)
		1:  # up into the wind toward it, slowly
			helm_to(d)
			var bd: float = bow().distance_to(d)
			if rush:
				throttle_to(3)
			elif bd > 16.0:
				throttle_to(3 if p.sog < 0.9 else 2)
			elif bd > 5.5:
				var closing: float = p.world_velocity().dot((d - bow()).normalized())
				if closing > 0.6:
					throttle_to(1)  # half astern to take the way off, well clear of the dummy
				elif closing < 0.4:
					throttle_to(3)
				else:
					throttle_to(2)
			else:
				throttle_to(2)  # neutral: coast the last metres
	log_every(
		2.0,
		(
			"power rp %d bow %.1f sog %.2f step %d"
			% [rp, bow().distance_to(d), p.sog, motor.step_index]
		)
	)
