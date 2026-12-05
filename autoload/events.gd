extends Node
## Signal bus only, no logic.

signal message(text: String, kind: StringName)  # kind: &"info", &"warning", &"alarm"
signal docked(dock_id: StringName)
signal cast_off
signal grounded(severity: float)  # impact speed / 3 m/s, clamped 0..1
signal anchor_state_changed(state: int)
signal weather_changed(kind: StringName)
signal contract_completed(id: StringName)
