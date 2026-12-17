class_name Scenario
extends Resource
## One quality scenario (#44 made the triangle ones; #93's quality loop runs them
## all through tests/quality/scenario_runner.tscn and tools/quality.sh).

@export var id: StringName
@export var seed: String = "1234"
## Issue #7: the player's boat type id (data/boats/index.tres); the runs and the polar rules use it.
@export var boat_type: StringName = &"sloop32"
@export var weather: StringName = &"partly_cloudy"  # sets wind speed and gustiness until #45
@export var wind_kn: float = 12.0
@export var wind_from_deg: float = 0.0
@export var time_of_day_h: float = 10.0
## &"triangle" (#44's course, TriangleRun) or &"script" (script_path drives the run).
@export var course: StringName = &"triangle"
@export var laps: int = 3
@export var duration_s: float = 0.0  # 0 = until the laps are done (script: until it says done)
## Triangle runs (#10): a lap must take under lap_time_factor x the polar lap time, and each
## leg's mean speed through the water must be within leg_speed_tol of the polar's. A storm
## (triangle_23) sails a reefed rig the full-sail polar does not describe, so it asks for more.
@export var lap_time_factor: float = 1.5
@export var leg_speed_tol: float = 0.15
## Each still: { name: String, t: float (sim s) or at: String (a marker the telemetry run
## wrote), camera: StringName (&"chase", &"chase_low", &"top_down", &"side", &"bow",
## &"first_person", &"first_person_telltales", &"look" (behind the boat, looking along bearing_deg
## with pitch_deg up), &"scene" (the scene's own camera, #76)), game_time_h: float
## (optional), settle_s: float
## (optional, default 3), hud: bool (optional, default true; false hides the HUD), yaw_deg: float
## (optional, chase cameras: orbit the camera this many degrees from behind the boat), north_up:
## bool (optional, chase cameras: the rig in north-up view), zoom: float (optional, chase
## cameras: CameraRig.zoom_scale, < 1 closer), fov_deg: float (optional, any camera: a narrower
## field of view, a telephoto still; #61), back_m: float (optional, look camera: metres
## behind the boat along the bearing, default 16; < 0 puts it ahead, the boat out of view),
## clearance_m: float (optional, look camera: the least height above the water, default 1.5; #18),
## lines: Array (optional, #6: the rubric lines the judge scores from this still; default all) }.
@export var stills: Array[Dictionary] = []
## Non-empty: a known shortfall (#44 notes). Its failures are printed but do not fail
## the --ci run; clear it once the tuning makes the scenario pass.
@export var known_issue: String = ""
## GitHub issue number (0 = none): the scenario is skipped (reported "not yet") until that issue
## is closed or labelled `in progress` (tools/quality/run.py reads the issue states with gh).
@export var requires_issue: int = 0
@export_file("*.gd") var script_path: String = ""  # scripted inputs; empty = auto-sail course
@export var clip_start_s: float = -1.0  # -1 = no clip; the clip is clip_s at 30 fps
@export var clip_at: String = ""  # instead of clip_start_s: a marker from the telemetry run
@export var clip_offset_s: float = 0.0  # added to the clip_at marker
@export var clip_s: float = 20.0
@export var clip_camera: StringName = &"chase"
## Issue #27: camera fields for the clip, as in a still (bearing_deg, pitch_deg, fov_deg, ...).
@export var clip_shot: Dictionary = {}
## Issue #49: > 0 = a squall forms upwind of the boat every this many sim seconds (the weather is
## locked, so none form by themselves); the triangle course (TriangleRun) places them.
@export var squall_every_s: float = 0.0
@export var issues: Array[int] = []  # GitHub issues whose targets and rubric lines this measures
## Rubric headings to score; empty = every line whose `(#N)` issues meet `issues`, plus Overall.
@export var rubric: Array[String] = []
## Extra text for the judge (what the stills show, classification tasks).
@export_multiline var judge_notes: String = ""
## Stills the judge must classify without seeing their labels: still name -> right label
## (first_person: the three jib trims). Every one must be right for the gate.
@export var classify: Dictionary = {}
## Labels offered for the classification (#88: the 8 knots for one sheet); empty = the
## values of `classify`, each used once.
@export var classify_labels: Array[String] = []
## Environment variables for both runs, e.g. SAILSIM_WAVES=fft (#5's ocean_fft).
@export var env: Dictionary = {}
## Issue #58: > 0 = the audio check records the Master bus for this many real seconds, from
## audio_start_s of sim time, and measures loudness and true peak (tools/quality/audio_check.py).
@export var audio_s: float = 0.0
@export var audio_start_s: float = 240.0
## Issue #120: the wind varies across the map (World.varied_wind), as in the player's Cruise game.
## QualityScript.open_water copies it to the World before it enters the tree.
@export var varied_wind: bool = false
