extends Node3D
## Ocean backend bench and GPU check (ticket 45). Needs a GPU window, so not part of check.sh:
##   godot --path . res://tools/ocean_bench.tscn -- --backend=fft --scale=7 --shot=/tmp/a.png
## V-sync off: prints the mean frame time over 300 frames, the viewport GPU time and the FFT
## compute timestamps where the driver has timestamps (Metal on the Mac reports 0), and, for
## the FFT backend, compares GPU displacement texels with the CPU copy of the spectrum
## (FftBackend.full_cascade). --no-compute skips the FFT compute pass; --repeat=N runs it N
## times a frame (cost per pass by difference); --map=N sets the FFT map size; --cam_y and
## --pitch place the camera. Results: plans/issues/ref/ocean_upgrade_report.md.

const WARMUP_FRAMES: int = 60
const FRAMES: int = 300
const CHECK_TEXELS: int = 24

var _args: Dictionary = {}
var _frame: int = 0
var _gpu_ms: Array[float] = []
var _frame_ms: Array[float] = []
var _ocean: Node3D
var _cam: Camera3D
var _frozen: bool = false  # the wave clock stops for the texel check


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	Waves.set_backend(StringName(_args.get("backend", "gerstner")))
	Waves.sea_scale = float(_args.get("scale", "1"))
	if _args.has("map"):
		Waves.cfg().fft_map_size = int(_args["map"])
	Waves.sea_dir = Vector2(0.6, 0.8)
	Waves.time = 100.0
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35.0, 30.0, 0.0)
	add_child(sun)
	_cam = Camera3D.new()
	_cam.position = Vector3(0.0, float(_args.get("cam_y", "6")), 0.0)
	_cam.rotation_degrees = Vector3(float(_args.get("pitch", "-12")), 20.0, 0.0)
	_cam.far = 20000.0
	add_child(_cam)
	var ocean: Node3D = load("res://world/ocean.tscn").instantiate()
	ocean.set("follow_target", _cam)
	add_child(ocean)
	_ocean = ocean
	if _args.has("no-compute"):
		ocean.get_node(^"View").set_process(false)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	print(
		(
			"backend %s scale %.2f Hs %.2f m"
			% [Waves.backend_name(), Waves.sea_scale, Waves.significant_height()]
		)
	)


func _process(delta: float) -> void:
	if _frozen:
		return
	Waves.time += delta
	_frame += 1
	var view := _ocean.get_node(^"View") as FftOcean
	if view != null and not _args.has("no-compute"):
		for i in int(_args.get("repeat", "1")) - 1:
			view.update_gpu(delta)  # extra compute passes: their cost shows up by difference
	if _frame > WARMUP_FRAMES:
		var vp: RID = get_viewport().get_viewport_rid()
		_gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		_frame_ms.append(delta * 1000.0)
	if _frame == WARMUP_FRAMES + FRAMES:
		_finish()


func _finish() -> void:
	var s: float = 0.0
	for v: float in _gpu_ms:
		s += v
	var f: float = 0.0
	for v: float in _frame_ms:
		f += v
	print(
		(
			"frames %d mean frame %.3f ms, viewport GPU %.3f ms"
			% [_frame_ms.size(), f / _frame_ms.size(), s / _gpu_ms.size()]
		)
	)
	_frozen = true
	await _time_compute()
	if Waves.backend_name() == &"fft":
		await _check_texels()
	if _args.has("shot"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(String(_args["shot"]))
		print("shot ", _args["shot"])
	get_tree().quit()


## GPU time of the FFT compute pass alone (RenderingDevice timestamps around update_gpu).
func _time_compute() -> void:
	var view: Node = _ocean.get_node_or_null(^"View")
	if not view is FftOcean:
		return
	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	var total: float = 0.0
	var n: int = 0
	for i in 20:
		rd.capture_timestamp("ocean_fft_begin")
		(view as FftOcean).update_gpu(1.0 / 60.0)
		rd.capture_timestamp("ocean_fft_end")
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var b: int = -1
		var e: int = -1
		for j in rd.get_captured_timestamps_count():
			if rd.get_captured_timestamp_name(j) == "ocean_fft_begin":
				b = j
			elif rd.get_captured_timestamp_name(j) == "ocean_fft_end":
				e = j
		if b >= 0 and e > b:
			total += (
				(rd.get_captured_timestamp_gpu_time(e) - rd.get_captured_timestamp_gpu_time(b))
				/ 1e6
			)
			n += 1
	if n > 0:
		print("FFT compute GPU %.3f ms (%d samples)" % [total / n, n])
	else:
		print("FFT compute GPU: no timestamps")


## Reads back each cascade's displacement map and compares texels with the CPU spectrum copy.
func _check_texels() -> void:
	var view := _ocean.get_node(^"View") as FftOcean
	var b := Waves.backend() as FftBackend
	view.update_gpu(0.0)
	await RenderingServer.frame_post_draw
	var c: WaterConfig = Waves.cfg()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for ci in b.cascades.size():
		var img: Image = view.read_displacement_layer(ci)
		var m: int = c.fft_map_size
		var tile: float = b.cascades[ci].tile_m
		var worst: float = 0.0
		var rms: float = 0.0
		var sig: float = 0.0
		for i in CHECK_TEXELS:
			var u: int = rng.randi_range(0, m - 1)
			var v: int = rng.randi_range(0, m - 1)
			var px: Color = img.get_pixel(u, v)
			var gpu := Vector3(px.r, px.g, px.b)
			var cpu: Vector3 = b.full_cascade(ci, Vector2(u, v) * tile / m, Waves.time) * b.norm()
			worst = maxf(worst, (gpu - cpu).length())
			rms += (gpu - cpu).length_squared()
			sig += cpu.length_squared()
		print(
			(
				"cascade %d texel check: rms diff %.4f m, worst %.4f m, rms signal %.4f m"
				% [ci, sqrt(rms / CHECK_TEXELS), worst, sqrt(sig / CHECK_TEXELS)]
			)
		)
