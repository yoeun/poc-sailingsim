class_name WavesState
extends RefCounted
## The save view of the Waves sea state (#57): Waves is all static, so SaveGame registers
## this stand-in. The wave clock follows Clock.sim_time and the tide follows the clock (#69).


func to_dict() -> Dictionary:
	return {
		"time": Waves.time,
		"sea_dir": [Waves.sea_dir.x, Waves.sea_dir.y],
		"sea_scale": Waves.sea_scale,
		"wave_phase": Array(Waves.wave_phase),
		"phase_anchor": [Waves.phase_anchor.x, Waves.phase_anchor.y],
		"tide_m": Waves.tide_m,
		"swell": Waves.swell.to_dict() if Waves.swell != null else {},  # #118
	}


func from_dict(d: Dictionary) -> void:
	Waves.time = float(d.get("time", Clock.sim_time))
	Waves.sea_dir = _vec(d.get("sea_dir", []), Waves.sea_dir)
	Waves.sea_scale = float(d.get("sea_scale", Waves.sea_scale))
	Waves.wave_phase = PackedFloat64Array(d.get("wave_phase", []))
	Waves.phase_anchor = _vec(d.get("phase_anchor", []), Waves.phase_anchor)
	Waves.tide_m = float(d.get("tide_m", Waves.tide_m))
	if Waves.swell != null:  # #118: a save without it starts at the weather's full height
		Waves.swell.from_dict(d.get("swell", {}) as Dictionary)


static func _vec(v: Variant, fallback: Vector2) -> Vector2:
	var a: Array = v as Array
	if a == null or a.size() < 2:
		return fallback
	return Vector2(float(a[0]), float(a[1]))
