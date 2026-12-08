extends Node
## Frame-time probe (ticket 78). Windowed, not part of check.sh:
##   godot --path . res://tools/perf_probe.tscn -- --kind=rain --off=rings,streaks --hour=11
## Loads world.tscn, forces a weather kind and game time, switches the named subsystems off
## (streaks, rings, lightning, clouds3d, skyclouds, msaa, shadows, haze, fog, ocean, boat, sky), warms up 3 s,
## then prints one line of JSON over 10 s: {"kind", "off", "avg_ms", "p95_ms", "worst_ms",
## "fps"}. V-sync off, no frame cap. Options: --hour=H (game hour, default 11),
## --warm=S, --secs=S, --preset=low|medium|high|deck, --wind=KN, --res=WxH (window size),
## --shot=path.png (one screenshot 1 s in), --fs (fullscreen at the Mac's native size).

const WARMUP_S: float = 3.0
const MEASURE_S: float = 10.0

var _args: Dictionary = {}
var _world: Node
var _t_start_ms: int = 0
var _last_us: int = 0
var _frames: PackedFloat64Array = PackedFloat64Array()
var _phase: int = 0
var _warm: float = WARMUP_S
var _secs: float = MEASURE_S
var _begin_us: int = 0
var _shot_done: bool = false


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
		Settings.path = "user://perf_probe_settings.cfg"
		Settings.apply_preset(StringName(String(_args["preset"])))
		GraphicsApplier.apply_viewport(get_tree().root, Settings)
	_world = (load("res://world/world.tscn") as PackedScene).instantiate()
	add_child(_world)
	await get_tree().process_frame
	await get_tree().process_frame
	_world.pause_menu().pause_on_focus_out = false  # the probe window is often in the background
	Clock.game_time = float(_args.get("hour", "11")) * 3600.0
	var w: Weather = Weather.main
	w.set_kind_now(StringName(_args.get("kind", "sunny")))
	if _args.has("wind"):
		Wind.main.set_now(Wind.main.base_from, float(_args["wind"]) * 0.514444, 1.0)
	_world.sky.update_now()
	_apply_off(String(_args.get("off", "")).split(",", false))
	_last_us = Time.get_ticks_usec()
	_begin_us = _last_us
	_phase = 1


func _apply_off(off: PackedStringArray) -> void:
	for o in off:
		match o:
			"streaks":
				_world.rain.max_drops = 0
			"rings":
				_world.rain.rings.visible = false
			"lightning":
				_world.lightning.rate_override = 0.0
			"clouds3d":
				_world.sky.clouds.visible = false
			"skyclouds":
				_world.sky.set_process(false)
				_world.sky.get("_mat").set_shader_parameter("cover", 0.0)
			"msaa":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			"shadows":
				for n in _world.find_children("*", "DirectionalLight3D", true, false):
					(n as DirectionalLight3D).shadow_enabled = false
			"haze":
				_world.find_child("HorizonHaze", true, false).visible = false
			"fog":
				var we: WorldEnvironment = _world.get_node(^"WorldEnvironment")
				we.environment.fog_enabled = false
			"ocean":
				_world.get_node(^"Ocean").visible = false
			"boat":
				_world.get_node(^"PlayerBoat").visible = false
			"sky":
				_world.sky.visible = false
				_world.get_node(^"WorldEnvironment").environment.background_mode = (
					Environment.BG_COLOR
				)
			"rain":
				_world.rain.visible = false


func _process(_d: float) -> void:
	if _phase == 0:
		return
	var now: int = Time.get_ticks_usec()
	var dt_ms: float = float(now - _last_us) / 1000.0
	_last_us = now
	var t: float = float(now - _begin_us) / 1.0e6
	if t < _warm:
		return
	if _args.has("shot") and not _shot_done and t >= _warm + 1.0:
		_shot_done = true
		get_viewport().get_texture().get_image().save_png(String(_args["shot"]))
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
		"px": str(get_viewport().get_visible_rect().size * get_window().content_scale_factor),
		"win": str(DisplayServer.window_get_size()),
	}
	print("PERF ", JSON.stringify(out))
	get_tree().quit()
