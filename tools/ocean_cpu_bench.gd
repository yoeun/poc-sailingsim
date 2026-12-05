extends Node
## CPU cost of the wave backends' physics queries (ticket 45 criterion: 32 queries a frame in
## at most 0.5 ms). Headless:
##   godot --headless --path . res://tools/ocean_cpu_bench.tscn -- --components=96,128
## For each backend and sea state, times 200 frames of 32 height() queries around a boat.

const KN: float = 0.514444
const FRAMES: int = 200
const QUERIES: int = 32
const WINDS_KN: Array[float] = [6.0, 12.0, 23.0, 40.0]


func _ready() -> void:
	var counts: PackedStringArray = ["96"]
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--components="):
			counts = a.trim_prefix("--components=").split(",")
	_run(&"gerstner", 0)
	for n: String in counts:
		_run(&"fft", int(n))
	get_tree().quit()


func _run(backend: StringName, components: int) -> void:
	var c: WaterConfig = Waves.cfg()
	if components > 0:
		c.fft_cpu_components = components
	Waves.set_backend(backend)
	Waves.sea_dir = Vector2(0.6, 0.8)
	for kn: float in WINDS_KN:
		Waves.sea_scale = clampf(
			pow(kn * KN / c.ref_wind_mps, c.wind_exponent), c.sea_scale_min, c.sea_scale_max
		)
		Waves.height(Vector2.ZERO)  # builds the spectrum outside the timing
		var t0: int = Time.get_ticks_usec()
		for f in FRAMES:
			Waves.time = 100.0 + f / 60.0
			for q in QUERIES:
				Waves.height(Vector2(float(q % 8) * 1.3, float(q / 8) * 2.1))
		var ms: float = (Time.get_ticks_usec() - t0) / 1000.0 / FRAMES
		var extra: String = ""
		if backend == &"fft":
			extra = (
				" (%d components, CPU share %.2f)"
				% [components, (Waves.backend() as FftBackend).cpu_fraction]
			)
		print("%s %4.0f kn: %.3f ms per %d heights%s" % [backend, kn, ms, QUERIES, extra])
