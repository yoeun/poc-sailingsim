extends Node
## Signal bus only, no logic.

signal message(text: String, kind: StringName)  # kind: &"info", &"warning", &"alarm"
signal docked(dock_id: StringName)
signal cast_off
signal grounded(severity: float)  # impact speed / 3 m/s, clamped 0..1
signal anchor_state_changed(state: int)
signal weather_changed(kind: StringName)
signal contract_completed(id: StringName)
signal camera_shake(seconds: float, amplitude: float)  # crash jibe, grounding: 0.3 s, 0.15 m
signal crash_jibe
signal tacked
signal jibed
signal lightning(distance_m: float)  # a flash (ticket 16); sounds and captions: 26, 52
signal thunder(distance_m: float)  # its thunder, distance / 343 s later (real seconds)
## A hull touch (ticket 65 emits it; added early by ticket 26, whose bump sounds listen to it).
signal hull_contact(speed_mps: float, hard: bool, damage_pct: float)
signal payment(amount: float)  # money received (ticket 24 emits it); the coin sound (26)
## Money taken (ticket 56: tows); the economy (ticket 24) takes it and handles debt.
signal charge(amount: float, reason: StringName)
signal towed(dock_id: StringName, cost: float, free: bool)  # ticket 56
## Ticket 57 (Learn): crew calls (ticket 59 emits), sound signals (62), contact with an AI boat
## (36), and a lesson's start and end.
signal crew_command(id: StringName)
signal sound_signal(kind: StringName)  # prolonged, short, five_short, one_prolonged_two_short
signal boat_contact(other_id: StringName, speed_mps: float)
signal lesson_started(id: StringName)
signal lesson_finished(id: StringName, passed: bool, reason_key: String)
## Ticket 38: a two-bearing fix was plotted at fix_p; the boat was really at true_p when the
## second bearing was taken (FixChecker: the logbook's "fix" skill).
signal fix_plotted(fix_p: Vector2, true_p: Vector2)
## Ticket 58 (Learn manual docking): the boat was secured to a dock (berth: index into its
## DockData.berths, −1 = none near) or moored to a ball (its mark id, berth −1), and let go.
signal boat_secured(id: StringName, berth: int)
signal boat_released(id: StringName)
## Ticket 60 (BoatSystems): every switch, breaker and seacock change (forwarded to checkers as
## `systems` { what, value }), a radio check's outcome (`radio_check` { channel, answered }) and
## a refused engine start (`engine_refused` { reason }: &"battery_off", &"fuel_off").
signal systems_changed(what: StringName, value: Variant)
signal radio_check(channel: int, answered: bool)
signal engine_start_refused(reason: StringName)
## Ticket 61: an emergency started, was resolved or failed (phase &"started" / &"resolved" /
## &"failed"; reason: the failure, &"" otherwise). Logbook and LessonRunner forward it.
signal emergency(kind: StringName, phase: StringName, reason: StringName)
