class_name AutoTuning
extends RefCounted
## Issue #110: points an Autopilot at its boat type's polar table and auto-sail tuning (the
## type's auto_overrides over data/auto_config.tres). Kept out of autopilot.gd (file size).


static func apply(ap: Autopilot, type: BoatType) -> void:
	if type == null:
		return
	ap.cfg = type.auto_config(ap.cfg)
	if type.polar != null:
		ap.polar = type.polar
