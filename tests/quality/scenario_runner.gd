class_name ScenarioRunner
extends Node
## Runs one quality scenario (#93) and quits. Arguments after `--`:
##   --scenario=<id>        tests/quality/scenarios/<id>.tres
##   --mode=telemetry       headless, as fast as the CPU allows: out/<id>.csv (10 Hz Telemetry)
##                          and out/<id>.json (events, markers, the course result)
##   --mode=render          windowed (run with --fixed-fps 30 --resolution 1280x800): for each
##                          still, fast-forwards the simulation inside one frame to settle_s
##                          before its time, runs normally for settle_s with the camera placed,
##                          saves out/<id>/<name>.png, then one more frame with Clock.paused for
##                          the z-fighting check (out/<id>/zfight/<name>.png); the clip saves
##                          clip_s x 30 frames to out/<id>/clip/0001.png ...
##   --mode=audio           headless with --audio-driver Dummy (#58): fast-forwards to
##                          audio_start_s, then runs in real time and records the Master bus for
##                          audio_s seconds to out/<id>/audio.wav (AudioCapture)
##   --mode=describe        writes out/scenarios.json with every scenario's fields
## The render run replays the telemetry run's simulation exactly (same seed, same 1/60 s steps),
## so the markers the telemetry run wrote (tack start, leg 3, ...) place the stills.
## Issue #113: every mode runs on its own settings (a scratch file, every key at its default, the
## graphics preset QUALITY_PRESET), never the player's user://settings.cfg, so a settings default
## or a preset picked in the game cannot change the pictures. QUALITY_PRESET=<low|medium|high|deck>
## in the environment overrides the preset for a manual comparison run.

enum Phase { FORWARD, SETTLE, CAPTURE, CLIP, DONE }

const SCENARIO_DIR: String = "res://tests/quality/scenarios/"
const TARGETS_PATH: String = "res://tests/quality/quality_targets.tres"
const POLAR_TWS_KN: Array[float] = [6.0, 10.0, 12.0, 16.0, 18.0, 20.0, 23.0]
const OUT_DIR: String = "res://tests/quality/out/"
const DT: float = 1.0 / 60.0
const SHOT_SIZE := Vector2i(1280, 800)
const CLIP_FPS: float = 30.0
const DEFAULT_SETTLE_S: float = 3.0
const FF_BUDGET_MS: int = 150  # fast-forward work per rendered frame (keeps the window alive)
const MAX_SCRIPT_S: float = 4.0 * 3600.0
const CHASE_LOW_PITCH: float = 0.1
const LOOK_CAM_UP_M: float = 4.5
const LOOK_CAM_BACK_M: float = 16.0
const TOP_DOWN_PITCH: float = 1.3
const TOP_DOWN_DIST_M: float = 80.0
const SIDE_PITCH: float = 0.15
const SIDE_DIST_M: float = 25.0
const BOW_PITCH: float = 0.2
const BOW_DIST_M: float = 20.0
const LOOK_UP_M: float = 2.0
const CAM_CLEARANCE_M: float = 1.5
const QUIT_DELAY_FRAMES: int = 3
## The graphics preset of every quality run (#113). High: the same render scale (1.0), 4x
## MSAA, ocean grid, clouds and rain as the look before #77, which the stored baselines
## were rendered with (#77 added only SSAO and a 2048 shadow atlas, where Godot's default
## had been 4096).
const QUALITY_PRESET: StringName = &"high"
const SETTINGS_DIR: String = "user://quality/"

var sc: Scenario
var mode: String = "telemetry"
var world: Node
var driver: QualityScript  # the scenario's scripted inputs (course &"script")
var markers: Dictionary = {}
var done: bool = false

var _telemetry: Telemetry
var _tack_t: Array[float] = []
var _jibe_t: Array[float] = []
var _crash_t: Array[float] = []
var _groundings: int = 0
# render
var _shots: Array[Dictionary] = []  # {kind: "still" | "clip", t: start of capture, ...}
var _shot: Dictionary = {}
var _phase: Phase = Phase.DONE
var _cam: Camera3D
var _cam_kind: StringName = &"chase"
var _clip_frame: int = 0
var _clip_frames: int = 0
var _saved: Array[Dictionary] = []
var _skipped: Array[String] = []
var _busy: bool = false
var _course: TriangleRun
var _settings_path: String = ""


func _ready() -> void:
	pin_settings()
	var id: String = ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--scenario="):
			id = a.get_slice("=", 1)
		elif a.begins_with("--mode="):
			mode = a.get_slice("=", 1)
	_make_out_dir()
	if mode == "describe":
		_describe.call_deferred()
		return
	sc = load(SCENARIO_DIR + id + ".tres") as Scenario
	if sc == null:
		push_error("ScenarioRunner: no scenario %s" % id)
		_quit.call_deferred(2)
		return
	if mode == "render":
		_start_render.call_deferred()
	elif mode == "audio":
		_start_audio.call_deferred()
	else:
		_run_telemetry.call_deferred()


## The preset quality runs use: QUALITY_PRESET, or the QUALITY_PRESET environment variable.
static func quality_preset() -> StringName:
	var env: StringName = StringName(OS.get_environment("QUALITY_PRESET").strip_edges().to_lower())
	return env if Settings.PRESET_VALUES.has(env) else QUALITY_PRESET


## Points Settings at a fresh scratch file (one per process: runs in other worktrees share
## user://) holding only the pinned graphics preset and first_launch_done, then applies it.
func pin_settings() -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS_DIR)
	_settings_path = SETTINGS_DIR + "settings_%d.cfg" % OS.get_process_id()
	if FileAccess.file_exists(_settings_path):
		DirAccess.remove_absolute(_settings_path)
	Settings.path = _settings_path
	Settings.load_file()
	Settings.cfg.set_value("progress", "first_launch_done", true)
	Settings.apply_preset(quality_preset())
	Settings.apply_startup()
	print("ScenarioRunner: graphics preset %s" % Settings.current_preset())


static func _make_out_dir() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var ignore: String = OUT_DIR + ".gdignore"  # Godot must not import the CSVs as translations
	if not FileAccess.file_exists(ignore):
		var f := FileAccess.open(ignore, FileAccess.WRITE)
		if f != null:
			f.close()


# --- called by scripts ---


func mark(name: String) -> void:
	if not markers.has(name):
		markers[name] = snappedf(Clock.sim_time, 0.01)


func set_done() -> void:
	done = true


# --- telemetry ---


func _run_telemetry() -> void:
	var t0: int = Time.get_ticks_msec()  # real time, for the report only
	if sc.course == &"triangle":
		_run_triangle(t0)
		return
	_setup()
	_telemetry = Telemetry.new(OUT_DIR + String(sc.id) + ".csv")
	_telemetry.weather = String(sc.weather)
	_connect_events()
	var limit: float = sc.duration_s if sc.duration_s > 0.0 else MAX_SCRIPT_S
	while not done and Clock.sim_time < limit - 1e-6:
		_step()
		_telemetry.sample(world)
	_telemetry.close()
	var result: Dictionary = {
		"scenario": String(sc.id),
		"sim_s": snappedf(Clock.sim_time, 0.1),
		"real_s": snappedf(float(Time.get_ticks_msec() - t0) / 1000.0, 0.1),
		"markers": markers,
		"tack_t": _tack_t,
		"jibe_t": _jibe_t,
		"crash_jibe_t": _crash_t,
		"crash_jibes": _crash_t.size(),
		"grounding_events": _groundings,
		"wind_kn": sc.wind_kn,
		"wind_from_deg": sc.wind_from_deg,
	}
	result.merge(driver.result(), true)
	_write_json(OUT_DIR + String(sc.id) + ".json", result)
	print("SCENARIO %s telemetry: %.0f s sim in %.1f s" % [sc.id, Clock.sim_time, result["real_s"]])
	_quit(0)


## Issue #44's course run (with its fail rules and the save/load check), then markers for the
## stills: the beat at 300 s, mid-reach, mid leg 3 and the first jibe at M3, all in lap 1.
func _run_triangle(t0: int) -> void:
	var run := TriangleRun.new(sc)
	run.run(self)
	var r: Dictionary = run.result
	var t: float = 0.0
	for leg: Dictionary in r.get("legs", []):
		if int(leg["lap"]) != 1:
			break
		var lt: float = float(leg["time_s"])
		markers["leg%d_mid" % int(leg["leg"])] = snappedf(t + lt * 0.5, 0.01)
		t += lt
		markers["leg%d_end" % int(leg["leg"])] = snappedf(t, 0.01)
	markers["beat"] = 300.0
	for e: Dictionary in r.get("jibe_events", []):
		if bool(e.get("at_m3", false)):
			markers["jibe_m3"] = float(e["t"])
			markers["clip_jibe_m3"] = maxf(0.0, float(e["t"]) - 8.0)
			break
	r["markers"] = markers
	r["real_s"] = snappedf(float(Time.get_ticks_msec() - t0) / 1000.0, 0.1)
	_write_json(OUT_DIR + String(sc.id) + ".json", r)
	print(run.summary_line())
	_quit(0)


func _setup() -> void:
	if sc.course == &"triangle":
		_course = TriangleRun.new(sc)
		world = TriangleRun.setup_world(self, sc, _course.marks())
		return
	var gd := load(sc.script_path) as GDScript
	driver = gd.new() as QualityScript
	driver.runner = self
	driver.sc = sc
	driver.setup(self)
	world = driver.world


func _step() -> void:
	# Nothing may pause a scenario (pause menu on focus loss, a lost controller, the help
	# overlay): a paused World.sim_step would never reach the next shot.
	Clock.paused = false
	if driver != null:
		driver.tick(Clock.sim_time)
	world.call("sim_step", DT)


func _connect_events() -> void:
	Events.tacked.connect(func() -> void: _tack_t.append(snappedf(Clock.sim_time, 0.01)))
	Events.jibed.connect(func() -> void: _jibe_t.append(snappedf(Clock.sim_time, 0.01)))
	Events.crash_jibe.connect(func() -> void: _crash_t.append(snappedf(Clock.sim_time, 0.01)))
	Events.grounded.connect(func(_s: float) -> void: _groundings += 1)


# --- render ---


func _start_render() -> void:
	get_window().mode = Window.MODE_WINDOWED  # never a window mode left in the player's file
	get_window().borderless = false
	get_window().size = SHOT_SIZE
	FpsCounter.clean_render = true  # no FPS counter in stills (#101)
	var tele: Dictionary = _read_json(OUT_DIR + String(sc.id) + ".json")
	markers = tele.get("markers", {})
	_plan_shots()
	_build_world()
	_cam = Camera3D.new()
	_cam.fov = CameraRig.CHASE_FOV
	_cam.near = 0.1
	_cam.far = 4000.0
	add_child(_cam)
	process_priority = 20  # after the boat and the camera rig
	DirAccess.make_dir_recursive_absolute(_dir())
	_next_shot()


func _build_world() -> void:
	_setup()
	world.set_physics_process(false)  # the runner steps it (script inputs first)
	var dbg: Variant = world.get("debug_root")
	if dbg != null:
		dbg.call("hide_all")
	var pm: Node = world.call("pause_menu")
	if pm != null:
		pm.set("pause_on_focus_out", false)


## A shot that starts before the current sim time needs the run again from t = 0.
func _restart() -> void:
	remove_child(world)
	world.free()
	world = null
	driver = null
	Seabed.depth_override = Callable()
	_build_world()


func _plan_shots() -> void:
	for s: Dictionary in sc.stills:
		var t: float = _resolve_t(s)
		if is_nan(t):
			_skipped.append(String(s.get("name", "?")))
			continue
		var d: Dictionary = s.duplicate()
		d["kind"] = "still"
		d["t"] = t
		_shots.append(d)
	if sc.clip_start_s >= 0.0 or sc.clip_at != "":
		var ct: float = sc.clip_start_s
		if sc.clip_at != "":
			ct = float(markers.get(sc.clip_at, NAN)) + sc.clip_offset_s
		if is_nan(ct):
			_skipped.append("clip")
		else:
			var clip: Dictionary = sc.clip_shot.duplicate()
			clip.merge({"kind": "clip", "t": ct, "camera": sc.clip_camera, "name": "clip"}, true)
			_shots.append(clip)
	_shots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t"] < b["t"])


func _resolve_t(s: Dictionary) -> float:
	if s.has("at"):
		var m: String = String(s["at"])
		if not markers.has(m):
			push_warning("ScenarioRunner: marker %s not in the telemetry run" % m)
			return NAN
		return float(markers[m]) + float(s.get("offset", 0.0))
	return float(s.get("t", 0.0))


func _next_shot() -> void:
	if _shots.is_empty():
		_finish_render()
		return
	_shot = _shots.pop_front()
	if float(_shot["t"]) - _settle_s() < Clock.sim_time - 1e-6:
		_restart()
	_phase = Phase.FORWARD


func _settle_s() -> float:
	return float(_shot.get("settle_s", DEFAULT_SETTLE_S))


func _process(_delta: float) -> void:
	if _phase == Phase.FORWARD and not _busy:
		var start: float = float(_shot["t"]) - _settle_s()
		var t0: int = Time.get_ticks_msec()  # frame budget only
		while Clock.sim_time < start - 1e-6 and Time.get_ticks_msec() - t0 < FF_BUDGET_MS:
			_step()
		if Clock.sim_time >= start - 1e-6:
			_begin_settle()
	if world != null and _phase != Phase.DONE:
		_place_camera()


func _physics_process(_delta: float) -> void:
	if _phase == Phase.SETTLE or _phase == Phase.CLIP:
		_step()
		if _phase == Phase.SETTLE and Clock.sim_time >= float(_shot["t"]) - 1e-6:
			_phase = Phase.CAPTURE
			if _shot["kind"] == "clip":
				_phase = Phase.CLIP
				_clip_frame = 0
				_clip_frames = roundi(sc.clip_s * CLIP_FPS)
				DirAccess.make_dir_recursive_absolute(_dir() + "clip")
				_capture_clip_frames()
			else:
				_capture_still()


func _begin_settle() -> void:
	# #17: a script may add camera fields to a shot (the clip has none of its own).
	if driver != null and driver.has_method("shot_overrides"):
		_shot.merge(driver.call("shot_overrides", String(_shot.get("name", ""))), true)
	var gt: Variant = _shot.get("game_time_h", null)
	if gt != null:
		Clock.game_time = float(gt) * 3600.0
	_set_camera(StringName(_shot.get("camera", &"chase")))
	(world.call("hud") as CanvasLayer).visible = bool(_shot.get("hud", true))
	_phase = Phase.SETTLE


func _capture_still() -> void:
	_busy = true
	var name: String = String(_shot.get("name", "still"))
	await RenderingServer.frame_post_draw
	_save(_dir() + name + ".png")
	# z-fighting check: one more frame with the simulation paused and the camera held still
	# (the chase rig keeps easing toward its target otherwise).
	Clock.paused = true
	_rig().set_process(false)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_dir() + "zfight")
	_save(_dir() + "zfight/" + name + ".png")
	_rig().set_process(true)
	Clock.paused = false
	(
		_saved
		. append(
			{
				"name": name,
				"t": snappedf(Clock.sim_time, 0.01),
				"camera": String(_shot.get("camera", "chase")),
				"checks": String(_shot.get("checks", "")),  # #91: "light_points"
				"light_min": int(_shot.get("light_min", 4)),  # #12: lamps it needs
			}
		)
	)
	_busy = false
	_release_camera()
	_next_shot()


func _capture_clip_frames() -> void:
	_busy = true
	while _clip_frame < _clip_frames:
		await RenderingServer.frame_post_draw
		_clip_frame += 1
		_save(_dir() + "clip/%04d.png" % _clip_frame)
	_saved.append(
		{"name": "clip", "t": float(_shot["t"]), "frames": _clip_frames, "camera": _cam_kind}
	)
	_phase = Phase.FORWARD
	_busy = false
	_release_camera()
	_next_shot()


func _save(path: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	if img.get_size() != SHOT_SIZE:
		img.resize(SHOT_SIZE.x, SHOT_SIZE.y, Image.INTERPOLATE_LANCZOS)
	img.save_png(path)


func _finish_render() -> void:
	_phase = Phase.DONE
	# Extra images a script renders itself (#52: the chart atlas and the full chart).
	if driver != null:
		var extra: Array = await driver.render_extras(self, _dir())
		for e: Variant in extra:
			_saved.append(e)
	_write_json(
		_dir() + "render.json",
		{"scenario": String(sc.id), "saved": _saved, "skipped": _skipped, "markers": markers}
	)
	print("SCENARIO %s render: %d shots, %d skipped" % [sc.id, _saved.size(), _skipped.size()])
	for i in QUIT_DELAY_FRAMES:
		await get_tree().process_frame
	_quit(0)


# --- audio (#58) ---


## --audio-s=N and --audio-start=T override the scenario's audio_s / audio_start_s (manual checks
## of other scenarios, e.g. a stormy squall).
func _start_audio() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--audio-s="):
			sc.audio_s = float(a.get_slice("=", 1))
		elif a.begins_with("--audio-start="):
			sc.audio_start_s = float(a.get_slice("=", 1))
	if sc.audio_s <= 0.0:
		sc.audio_s = 60.0
	FpsCounter.clean_render = true
	_build_world()
	while Clock.sim_time < sc.audio_start_s - 1e-6:
		_step()
	DirAccess.make_dir_recursive_absolute(_dir())
	var cap := AudioCapture.new()
	cap.runner = self
	cap.seconds = sc.audio_s
	cap.path = ProjectSettings.globalize_path(_dir() + "audio.wav")
	add_child(cap)


func _finish_audio(ok: bool) -> void:
	_write_json(
		_dir() + "audio.json",
		{"scenario": String(sc.id), "ok": ok, "start_s": sc.audio_start_s, "seconds": sc.audio_s}
	)
	for i in QUIT_DELAY_FRAMES:
		await get_tree().process_frame
	_quit(0 if ok else 1)


func _dir() -> String:
	return OUT_DIR + String(sc.id) + "/"


# --- camera presets ---


func _rig() -> CameraRig:
	return world.get_node("CameraRig") as CameraRig


func _set_camera(kind: StringName) -> void:
	_cam_kind = kind
	var rig: CameraRig = _rig()
	match kind:
		&"chase", &"chase_low":
			var north: bool = bool(_shot.get("north_up", false))  # #52's HUD still
			rig.set_view_mode(CameraRig.ViewMode.NORTH_UP if north else CameraRig.ViewMode.BOAT_UP)
			rig.yaw_offset = deg_to_rad(float(_shot.get("yaw_deg", 0.0)))
			rig.zoom_scale = float(_shot.get("zoom", 1.0))
			rig.chase_fov = float(_shot.get("fov_deg", CameraRig.CHASE_FOV))
			rig.pitch = CHASE_LOW_PITCH if kind == &"chase_low" else CameraRig.DEFAULT_PITCH
			rig.camera.current = true
		&"scene":
			pass  # the scene's own camera (#76: the main menu's orbit)
		&"first_person", &"first_person_telltales":
			rig.set_view_mode(CameraRig.ViewMode.FIRST_PERSON)
			rig.camera.current = true
			if kind == &"first_person_telltales":
				rig.first_person.look_at_telltales()
			else:
				rig.first_person.reset_look()
		_:
			_cam.fov = float(_shot.get("fov_deg", CameraRig.CHASE_FOV))
			_cam.current = true


func _release_camera() -> void:
	var rig: CameraRig = _rig()
	rig.chase_fov = CameraRig.CHASE_FOV
	rig.zoom_scale = 1.0
	_cam.fov = CameraRig.CHASE_FOV
	if rig.view_mode == CameraRig.ViewMode.FIRST_PERSON:
		rig.first_person.release_telltales()


func _place_camera() -> void:
	if _cam == null or not _cam.current:
		return
	var boat: PlayerBoat = world.call("boat")
	var bp: Vector3 = boat.global_position
	var h: float = boat.heading
	var fwd := Vector3(sin(h), 0.0, -cos(h))
	var stbd := Vector3(cos(h), 0.0, sin(h))
	var long_y: float = 0.0  # #118: the cameras go up and down with the long waves
	if Waves.swell != null:
		long_y = Waves.swell_height(Vector2(bp.x, bp.z)) - Waves.tide_m
	var look: Vector3 = Vector3(bp.x, LOOK_UP_M + long_y, bp.z)
	var pos: Vector3
	match _cam_kind:
		&"top_down":
			pos = (
				look
				+ (-fwd * cos(TOP_DOWN_PITCH) + Vector3.UP * sin(TOP_DOWN_PITCH)) * TOP_DOWN_DIST_M
			)
		&"look":
			# Near the stern, 4.5 m up (still: up_m), looking along a compass bearing (bearing_deg,
			# pitch_deg) with the boat small in the foreground: the sky and the horizon (#49).
			var br: float = deg_to_rad(float(_shot.get("bearing_deg", 0.0)))
			# #17: a script may aim the look camera at something it placed.
			if driver != null and driver.has_method("look_bearing_deg"):
				var aim: float = float(
					driver.call("look_bearing_deg", String(_shot.get("name", "")))
				)
				if not is_nan(aim):
					br = deg_to_rad(aim)
			var pt: float = deg_to_rad(float(_shot.get("pitch_deg", 8.0)))
			var dir := Vector3(sin(br), 0.0, -cos(br))
			var back: float = float(_shot.get("back_m", LOOK_CAM_BACK_M))  # < 0: ahead of the boat
			var up: float = float(_shot.get("up_m", LOOK_CAM_UP_M))  # #27: lower
			pos = Vector3(bp.x, up, bp.z) - dir * back
			look = pos + (dir * cos(pt) + Vector3.UP * sin(pt)) * 100.0
		&"side":
			# 90 degrees off the bow on the windward side: the deck and the sails' faces show.
			var side: Vector3 = stbd if boat.physics.twa >= 0.0 else -stbd
			pos = look + (side * cos(SIDE_PITCH) + Vector3.UP * sin(SIDE_PITCH)) * SIDE_DIST_M
		_:  # bow: ahead, looking aft
			pos = look + (fwd * cos(BOW_PITCH) + Vector3.UP * sin(BOW_PITCH)) * BOW_DIST_M
	var clearance: float = float(_shot.get("clearance_m", CAM_CLEARANCE_M))  # #18: a low camera
	pos.y = maxf(pos.y, Waves.height(Vector2(pos.x, pos.z)) + clearance)
	_cam.global_position = pos
	_cam.look_at(look, Vector3.UP)


# --- describe ---


func _describe() -> void:
	var out: Dictionary = {}
	var d := DirAccess.open(SCENARIO_DIR)
	if d != null:
		for f: String in d.get_files():
			var name: String = f.trim_suffix(".remap")
			if not name.ends_with(".tres"):
				continue
			var s := load(SCENARIO_DIR + name) as Scenario
			if s == null:
				continue
			var fields: Dictionary = {}
			for p: Dictionary in s.get_property_list():
				if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
					fields[p["name"]] = s.get(p["name"])
			out[String(s.id)] = fields
	_write_json(OUT_DIR + "scenarios.json", out)
	var qt := load(TARGETS_PATH) as QualityTargets
	var tj: Dictionary = {}
	if qt != null:
		for p: Dictionary in qt.get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				tj[p["name"]] = qt.get(p["name"])
	_write_json(OUT_DIR + "targets.json", tj)
	_write_json(OUT_DIR + "polars.json", _polar_table())
	print("SCENARIOS described: %d" % out.size())
	_quit(0)


## Boat speed (kn) for TWA 30..180 every 2 deg at a few wind speeds, for the polar plots.
static func _polar_table() -> Dictionary:
	var out: Dictionary = {}
	for tws: float in POLAR_TWS_KN:
		var twa: Array[float] = []
		var kn: Array[float] = []
		for a in range(30, 181, 2):
			twa.append(float(a))
			kn.append(snappedf(Polars.speed_kn(tws, float(a)), 0.01))
		out[str(int(tws))] = {
			"twa": twa,
			"kn": kn,
			"best_up": Polars.best_upwind_twa(tws),
			"best_down": Polars.best_downwind_twa(tws),
		}
	return out


# --- files ---


static func _write_json(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("ScenarioRunner: cannot write %s" % path)
		return
	f.store_string(JSON.stringify(d, "  "))
	f.close()


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


func _quit(code: int) -> void:
	Seabed.depth_override = Callable()
	if _settings_path != "" and FileAccess.file_exists(_settings_path):
		DirAccess.remove_absolute(_settings_path)
	get_tree().quit(code)
