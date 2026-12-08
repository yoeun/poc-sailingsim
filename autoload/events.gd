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
