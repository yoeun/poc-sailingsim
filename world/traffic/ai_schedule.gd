class_name AiSchedule
extends RefCounted
## Departure times of the AI boats that keep a daily timetable (#11): the Northern Sound's ferry
## (departures every round_h from first_depart_h until day_to_h, none at night) and its fishing
## boats (one trip a day, first_depart_h hours after dawn, home in the afternoon). Pure functions
## of the game time; the other boats' timetables stay in Traffic.

const DAY_S: float = 86400.0
const HOUR_S: float = 3600.0
const JITTER_H: float = 0.25  # a daily boat leaves up to this much later than its slot


## Whether this boat's departures follow a window (a ferry) or the day's dawn (fishing).
static func is_daily(d: AiBoatData) -> bool:
	return d.daily or is_windowed(d)


## A timetable of departures every round_h from first_depart_h to day_to_h (the ferry).
static func is_windowed(d: AiBoatData) -> bool:
	return d.round_h > 0.0 and d.day_to_h > 0.0


## Game time of the first departure at or after `now`.
static func first_departure(d: AiBoatData, now: float, rng: RandomNumberGenerator) -> float:
	if d.daily:
		var slot: float = dawn_slot(d, day_of(now))
		if slot < now:
			slot = dawn_slot(d, day_of(now) + 1)
		return slot + rng.randf_range(0.0, JITTER_H) * HOUR_S
	return window_slot(d, now)


## The next departure of a boat that just left, or came home, at game time `now`.
static func next_departure(d: AiBoatData, now: float, rng: RandomNumberGenerator) -> float:
	if d.daily:
		return first_departure(d, now + 1.0, rng)
	return window_slot(d, now + 1.0)


## Whether a departure that was due at `slot` is past the last departure hour (day_to_h) of the
## day it was due on: a ferry held up by ice does not sail then, it waits for the next slot.
static func past_last_slot(d: AiBoatData, slot: float, now: float) -> bool:
	var day0: float = floorf(slot / DAY_S) * DAY_S
	return is_windowed(d) and now > day0 + d.day_to_h * HOUR_S


## The first slot of a round_h timetable at or after `now`: first_depart_h, then every round_h
## up to day_to_h, each day.
static func window_slot(d: AiBoatData, now: float) -> float:
	var day0: float = floorf(now / DAY_S) * DAY_S
	for k: int in 3:
		var t: float = day0 + float(k) * DAY_S + d.first_depart_h * HOUR_S
		var last: float = day0 + float(k) * DAY_S + d.day_to_h * HOUR_S
		while t <= last + 1.0:
			if t >= now - 1e-3:
				return t
			t += d.round_h * HOUR_S
	return now + DAY_S


## Game time of dawn plus first_depart_h on game day `day` (1 = the first).
static func dawn_slot(d: AiBoatData, day: int) -> float:
	return float(day - 1) * DAY_S + (SunCalc.event_hour(day, &"dawn") + d.first_depart_h) * HOUR_S


## When a stop that began at `now` ends: a clock hour in return_h on the same day (an hour at
## least after `now`), else stop_h_min..stop_h_max hours.
static func stop_end(d: AiBoatData, now: float, rng: RandomNumberGenerator) -> float:
	if d.return_h.x > 0.0:
		var day0: float = floorf(now / DAY_S) * DAY_S
		var t: float = (
			day0 + rng.randf_range(d.return_h.x, maxf(d.return_h.y, d.return_h.x)) * HOUR_S
		)
		if t >= now + HOUR_S:
			return t
		return now + maxf(d.stop_h_min, 1.0) * HOUR_S
	return now + rng.randf_range(d.stop_h_min, d.stop_h_max) * HOUR_S


static func day_of(game_time: float) -> int:
	return int(floorf(game_time / DAY_S)) + 1
