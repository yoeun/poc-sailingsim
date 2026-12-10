extends "res://tests/quality/scripts/dock_smoke.gd"
## Issue #57's quality gate: dock_smoke with a save to a file and a load into a new World right
## after the Palm Cay cast off (see dock_smoke.gd).


func _init() -> void:
	save_load = true
