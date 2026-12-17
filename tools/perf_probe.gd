extends Node
## Frame-time probe (#102). Windowed, not part of check.sh:
##   godot --path . res://tools/perf_probe.tscn -- --kind=rain --off=rings,streaks --hour=11
## Loads world.tscn, forces a weather kind and game time, switches the named subsystems off
## (streaks, rings, clouds3d, msaa, shadows, ocean, boat, sky, hud ...: see toggle()), warms up 3 s,
## then prints one line of JSON over 10 s: {"kind", "off", "avg_ms", "p95_ms", "worst_ms",
## "fps"}. V-sync off, no frame cap. Options: --hour=H (game hour, default 11),
## --warm=S, --secs=S, --preset=low|medium|high|deck, --wind=KN, --res=WxH (window size),
## --shot=path.png (one screenshot at the end), --fs (fullscreen at the Mac's native size).
## #117: --region=<id>, --pos=X,Z, --heading=DEG (where the boat lies; it is put back there every
## frame with --hold), --sea=SCALE (Waves.sea_scale, held), --view=first|north|boat, --no-traffic,
## --big-seas (#118: the weather sets the wave height, as in Cruise); the wind always varies
## across the map (#120, as in Cruise),
## --ab=a,b,.. (interleaved A/B: each toggle off and on again AB_ROUNDS times in this one
## process, one "AB" line each with the medians and the saving), --gpu=a,b,.. (each toggle held
## AB_GPU_S with "MARK <name>" lines, for tools/perf_gpu.py and Metal's HUD log). With --preset
## the settings are a scratch file, deleted at the end. The weather is locked.

const WARMUP_S: float = 3.0
const MEASURE_S: float = 10.0
const AB_ROUNDS: int = 3
const AB_S: float = 1.2
const AB_SETTLE_S: float = 0.4
const AB_GPU_S: float = 4.0
const SCRATCH_SETTINGS: String = "user://perf_probe_settings.cfg"
const VIEWS: Dictionary = {
	"boat": CameraRig.ViewMode.BOAT_UP,
	"north": CameraRig.ViewMode.NORTH_UP,
	"first": CameraRig.ViewMode.FIRST_PERSON,
}

var _args: Dictionary = {}
var _world: Node
var _t_start_ms: int = 0
var _last_us: int = 0
var _frames: PackedFloat64Array = PackedFloat64Array()
var _phase: int = 0
var _warm: float = WARMUP_S
var _secs: float = MEASURE_S
var _begin_us: int = 0
var _sea: float = NAN
var _hold: bool = false
var _pos: Vector2 = Vector2.INF
var _heading: float = NAN
var _saved: Dictionary = {}  # toggle -> what _apply_off() changed, to put it back


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_warm = float(_args.get("warm", WARMUP_S))
	_secs = float(_args.get("secs", MEASURE_S))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	FpsCounter.clean_render = true
	if _args.has("fs"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif _args.has("res"):
		var wh: PackedStringArray = String(_args["res"]).split("x")
		DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	if _args.has("preset"):  # in a scratch file, so the player's settings stay as they were
		Settings.path = SCRATCH_SETTINGS
		Settings.apply_preset(StringName(String(_args["preset"])))
		GraphicsApplier.apply_viewport(get_tree().root, Settings)
	_world = (load("res://world/world.tscn") as PackedScene).instantiate()
	_world.set("ai_traffic", not _args.has("no-traffic"))  # as in a Cruise game
	_world.set("big_seas", _args.has("big-seas"))
	_world.set("varied_wind", true)  # #120: the wind varies across the map, as in Cruise
	add_child(_world)
	await get_tree().process_frame
	await get_tree().process_frame
	_world.pause_menu().pause_on_focus_out = false  # the probe window is often in the background
	Clock.game_time = float(_args.get("hour", "11")) * 3600.0
	var w: Weather = Weather.main
	w.locked = true
	w.set_kind_now(StringName(_args.get("kind", "sunny")))
	if _args.has("wind"):
		Wind.main.set_now(Wind.main.base_from, float(_args["wind"]) * 0.514444, 1.0)
	_place()
	if _args.has("view"):
		(_world.get_node(^"CameraRig") as CameraRig).set_view_mode(VIEWS[String(_args["view"])])
	_world.sky.update_now()
	_apply_off(String(_args.get("off", "")).split(",", false))
	if _args.has("ab") or _args.has("gpu"):
		await _wait(_warm)
		_print_state()
		if _args.has("ab"):
			await _run_ab(String(_args["ab"]).split(",", false))
		if _args.has("gpu"):
			await _run_gpu(String(_args["gpu"]).split(",", false))
		_quit()
		return
	_last_us = Time.get_ticks_usec()
	_begin_us = _last_us
	_phase = 1


## --pos, --heading and --sea.
func _place() -> void:
	var p: BoatPhysics = _world.boat().physics
	if _args.has("pos"):
		var xz: PackedStringArray = String(_args["pos"]).split(",")
		_pos = Vector2(float(xz[0]), float(xz[1]))
		p.pos = _pos
	else:
		_pos = p.pos
	if _args.has("heading"):
		p.heading = deg_to_rad(float(_args["heading"]))
	_heading = p.heading
	_world.boat().snap_visual()
	_hold = _args.has("hold")
	if _args.has("sea"):
		_sea = float(_args["sea"])
		Waves.sea_scale = _sea


func _apply_off(off: PackedStringArray) -> void:
	for o: String in off:
		toggle(o, true)


## Switches a subsystem off (off = true) or back on.
func toggle(o: String, off: bool) -> void:
	var env: Environment = (_world.get_node(^"WorldEnvironment") as WorldEnvironment).environment
	var vp: Viewport = get_tree().root
	match o:
		"none":
			pass
		"streaks":
			_set_keep(o, _world.rain, &"max_drops", 0, off)
		"rings":
			_world.rain.rings.visible = not off
		"lightning":
			_set_keep(o, _world.lightning, &"rate_override", 0.0, off)
		"clouds3d":
			_world.sky.clouds.visible = not off
		"skyclouds":
			_world.sky.set_process(not off)
			if off:
				_world.sky.get("_mat").set_shader_parameter("cover", 0.0)
		"msaa":
			_set_keep(o, vp, &"msaa_3d", Viewport.MSAA_DISABLED, off)
		"msaa2":
			_set_keep(o, vp, &"msaa_3d", Viewport.MSAA_2X, off)
		"shadows":
			_world.celestial.set("shadows_allowed", not off)
			for n: Node in _world.find_children("*", "DirectionalLight3D", true, false):
				_set_keep(o + str(n.get_path()), n, &"shadow_enabled", false, off)
		"soft_low", "soft_medium":
			var q: int = RenderingServer.SHADOW_QUALITY_SOFT_LOW
			if o == "soft_medium":
				q = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
			if not off:
				q = int(
					ProjectSettings.get_setting(
						"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
					)
				)
			RenderingServer.directional_soft_shadow_filter_set_quality(q)
		"ocean_shadow":
			var near := _world.find_child("Near", true, false) as GeometryInstance3D
			_set_keep(o, near, &"cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, off)
		"ssao":
			_set_keep(o, env, &"ssao_enabled", false, off)
		"haze":
			_world.find_child("HorizonHaze", true, false).visible = not off
		"fog":
			_set_keep(o, env, &"fog_enabled", false, off)
		"ocean":
			_world.get_node(^"Ocean").visible = not off
		"seabed":
			_world.seabed_mesh.visible = not off
		"islands":
			_world.get("_islands_root").visible = not off
		"boat":
			_world.get_node(^"PlayerBoat").visible = not off
		"sky":
			_world.sky.visible = not off
			_set_keep(o, env, &"background_mode", Environment.BG_COLOR, off)
		"rain":
			_world.rain.visible = not off
		"half_res":  # half the pixels
			_set_keep(o, vp, &"scaling_3d_scale", vp.scaling_3d_scale * 0.707, off)
		"all3d":
			vp.disable_3d = off
		"marks":
			_world.marks_layer.visible = not off
		"marks_cpu":
			_world.marks_layer.set_process(not off)
		"hud":
			var h: CanvasLayer = _world.hud()
			h.visible = not off
			h.process_mode = Node.PROCESS_MODE_DISABLED if off else Node.PROCESS_MODE_INHERIT
		"physics_cpu":
			_world.set_physics_process(not off)
		"paused":
			Clock.paused = off
		_:
			push_warning("perf_probe: no toggle named " + o)


## Sets a property for the "off" side and puts the value it had back for the "on" side.
func _set_keep(key: String, obj: Object, prop: StringName, off_value: Variant, off: bool) -> void:
	if off:
		_saved[key] = obj.get(prop)
		obj.set(prop, off_value)
	elif _saved.has(key):
		obj.set(prop, _saved[key])
		_saved.erase(key)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _grab(out: PackedFloat64Array) -> void:
	await _wait(AB_SETTLE_S)
	var t0: int = Time.get_ticks_usec()
	var last: int = t0
	while float(last - t0) < AB_S * 1.0e6:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		out.append(float(now - last) / 1000.0)
		last = now


static func _median(x: PackedFloat64Array) -> float:
	var s: PackedFloat64Array = x.duplicate()
	s.sort()
	return s[s.size() / 2] if not s.is_empty() else 0.0


## Interleaved on / off medians of the frame time for each toggle.
func _run_ab(names: PackedStringArray) -> void:
	for n: String in names:
		var on := PackedFloat64Array()
		var off := PackedFloat64Array()
		for i: int in AB_ROUNDS:
			await _grab(on)
			toggle(n, true)
			await _grab(off)
			toggle(n, false)
		var a: float = _median(on)
		var b: float = _median(off)
		print("AB %-13s on %6.2f  off %6.2f  saves %6.2f ms" % [n, a, b, a - b])


## Each toggle held off for AB_GPU_S between MARK lines (the GPU times are in Metal's HUD log).
func _run_gpu(names: PackedStringArray) -> void:
	for n: String in names:
		print("MARK skip")
		toggle(n, true)
		await _wait(1.0)
		print("MARK ", n)
		await _wait(AB_GPU_S)
		print("MARK skip")
		toggle(n, false)
		await _wait(0.5)


func _print_state() -> void:
	var rid: RID = get_tree().root.get_viewport_rid()
	var tris: Array[int] = []
	for t: int in [
		RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
		RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW
	]:
		tris.append(
			RenderingServer.viewport_get_render_info(
				rid, t, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME
			)
		)
	print(
		(
			"STATE pos %s sea %.2f hs %.2f rain %.2f 3d scale %.3f triangles %d shadow triangles %d"
			% [
				_world.boat().physics.pos,
				Waves.sea_scale,
				Waves.significant_height(),
				Weather.main.rain,
				get_tree().root.scaling_3d_scale,
				tris[0],
				tris[1]
			]
		)
	)


func _quit() -> void:
	if Settings.path == SCRATCH_SETTINGS:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_SETTINGS))
	get_tree().quit()


func _process(_d: float) -> void:
	if not is_nan(_sea):
		Waves.sea_scale = _sea
	if _hold and _world != null and _pos != Vector2.INF:
		_world.boat().physics.pos = _pos
		_world.boat().physics.heading = _heading
	if _phase == 0:
		return
	var now: int = Time.get_ticks_usec()
	var dt_ms: float = float(now - _last_us) / 1000.0
	_last_us = now
	var t: float = float(now - _begin_us) / 1.0e6
	if t < _warm:
		return
	if _frames.is_empty():
		_print_state()
		print("MARK run")
	_frames.append(dt_ms)
	if t >= _warm + _secs:
		_report()


func _report() -> void:
	var sorted: PackedFloat64Array = _frames.duplicate()
	sorted.sort()
	var sum: float = 0.0
	for f in _frames:
		sum += f
	var avg: float = sum / float(_frames.size())
	var out: Dictionary = {
		"kind": String(_args.get("kind", "sunny")),
		"off": String(_args.get("off", "")).split(",", false),
		"avg_ms": snappedf(avg, 0.01),
		"p95_ms": snappedf(sorted[int(float(sorted.size()) * 0.95)], 0.01),
		"worst_ms": snappedf(sorted[sorted.size() - 1], 0.01),
		"fps": snappedf(1000.0 / avg, 0.1),
		"frames": _frames.size(),
		"px": str(get_viewport().get_texture().get_image().get_size()),
		"scale3d": snappedf(get_tree().root.scaling_3d_scale, 0.001),
		"win": str(DisplayServer.window_get_size()),
	}
	print("MARK skip")
	if _args.has("shot"):
		get_viewport().get_texture().get_image().save_png(String(_args["shot"]))
	print("PERF ", JSON.stringify(out))
	_phase = 0
	_quit()
