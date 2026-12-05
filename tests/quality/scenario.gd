class_name Scenario
extends Resource
## One headless test scenario (ticket 12; ticket 68's quality loop reads the same files).

@export var id: StringName
@export var seed: String = "1234"
@export var weather: StringName = &"partly_cloudy"  # sets wind speed and gustiness until ticket 13
@export var wind_kn: float = 12.0
@export var wind_from_deg: float = 0.0
@export var time_of_day_h: float = 10.0
@export var course: StringName = &"triangle"
@export var laps: int = 3
@export var duration_s: float = 0.0  # 0 = until the laps are done
@export var stills: Array[Dictionary] = []  # ticket 68
## Non-empty: a known shortfall (ticket 12 notes). Its failures are printed but do not fail
## the --ci run; clear it once the tuning makes the scenario pass.
@export var known_issue: String = ""
