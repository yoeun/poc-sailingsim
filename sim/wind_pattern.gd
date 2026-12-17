class_name WindPattern
extends RefCounted
## Wind varying across the map (#120): the curl of drifting 3D Perlin noise (x, z, phase) added to the
## main wind. The curl of a stream function has no sources or sinks: its sideways part bends the wind
## and its downwind part makes it stronger or lighter. Two layers (a large one and a smaller, faster
## one). Used as a Wind.extra_fields callable. Drift offset and phase are integrated in step(), never
## computed as t × rate, so changing the weather does not make the pattern jump.

## Standard deviation of one curl component for unit noise, in noise units: measured once as the
## root mean square of ∂ψ/∂z and −∂ψ/∂x over 400 000 random points (seed 1, within 200 noise
## units, step 0.03) of one FastNoiseLite TYPE_PERLIN layer (frequency 1, no fractal), taken over both
## components together.
const CURL_RMS := 0.6806
## Half-width of one standard deviation to the 90th percentile of |x| for a normal distribution.
const P90_SIGMA := 1.645
## The pattern turns the wind by atan(y / (1 + x)), and the downwind part x thins the wind where it
## is negative, so the measured 90th percentile of the turn runs above the sideways one: +5% at 20°,
## +17% at 30° with along 1.0. 0.93 centres the error over 12–30° (measured on 20 seeds).
const BEND_FIT := 0.93
const CURL_STEP := 0.03  # central difference step, fraction of the layer size
## Fixed noise coordinate shifts, so the lattice zeros of the two layers never line up.
const LAYER_SHIFT: Array[Vector3] = [Vector3(0.37, 0.61, 0.5), Vector3(0.83, 0.29, 0.5)]

var _cfg: WindConfig
var _seed: int = 0
var _live: Array[Shape] = []  # one pattern, or two (old, new) while crossfading
var _fade_t: float = 0.0  # wind seconds into the crossfade
var _kind: StringName = &""  # kind of the newest live pattern
var _waiting: Dictionary = {}  # {"id", "r"} of a kind that waits for the fade to end, else {}
var _changes: int = 0  # kind changes drawn so far
var _base_from: float = 0.0  # radians, where the wind blows from


## One pattern's whole state: its look (bend, size, life, along) and each layer's noise, drift offset
## and phase. Kept apart so that a second one can be held and crossfaded.
class Shape:
	extends RefCounted
	var bend_deg: float = 0.0
	var bend_scale: float = 0.0  # sideways standard deviation of the whole pattern
	var size_m: float = 2000.0
	var life_s: float = 1800.0
	var along: float = 1.0
	var layers: Array[Layer] = []

	func curl(p: Vector2) -> Vector2:
		var c := Vector2.ZERO
		for l in layers:
			c += l.curl(p, size_m) * bend_scale
		return c

	## Dimensionless offset at p for unit downwind direction d: x along it (times along), y to its right.
	func offset_at(p: Vector2, d: Vector2) -> Vector2:
		var c: Vector2 = curl(p)
		var right := Vector2(-d.y, d.x)  # d turned a quarter turn clockwise on the chart
		return Vector2(c.dot(d) * along, c.dot(right))

	func to_dict() -> Dictionary:
		var ls: Array = []
		for l in layers:
			(
				ls
				. append(
					{
						"seed": str(l.noise_seed),
						"phase": WindPattern._enc(l.phase),
						"offset": [WindPattern._enc(l.offset.x), WindPattern._enc(l.offset.y)],
					}
				)
			)
		return {
			"bend_deg": WindPattern._enc(bend_deg),
			"size_m": WindPattern._enc(size_m),
			"life_s": WindPattern._enc(life_s),
			"along": WindPattern._enc(along),
			"layers": ls,
		}

	func advance(dt: float, dir: Vector2, base_speed: float, cfg: WindConfig) -> void:
		for l in layers:
			l.offset += dir * (cfg.pattern_drift * base_speed * l.drift * dt)
			l.phase += cfg.pattern_phase_per_life * l.evolve * dt / life_s


## One noise layer: weight, size (fraction of the shape's size), speed multipliers, drift offset (m)
## and phase.
class Layer:
	extends RefCounted
	var noise := FastNoiseLite.new()
	var noise_seed: int = 0
	var weight: float = 1.0
	var size_k: float = 1.0
	var drift: float = 1.0
	var evolve: float = 1.0
	var shift := Vector3.ZERO
	var offset := Vector2.ZERO
	var phase: float = 0.0

	func _init(seed_value: int) -> void:
		noise.noise_type = FastNoiseLite.TYPE_PERLIN
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		noise.frequency = 1.0
		noise.seed = seed_value
		noise_seed = seed_value

	## Curl (∂ψ/∂z, −∂ψ/∂x) × size, times weight: dimensionless, in world axes.
	func curl(p: Vector2, shape_size: float) -> Vector2:
		var q: Vector2 = (p - offset) / (shape_size * size_k)
		var h: float = CURL_STEP
		var z: float = phase + shift.z
		var x: float = q.x + shift.x
		var y: float = q.y + shift.y
		var dz: float = noise.get_noise_3d(x, y + h, z) - noise.get_noise_3d(x, y - h, z)
		var dx: float = noise.get_noise_3d(x + h, y, z) - noise.get_noise_3d(x - h, y, z)
		return Vector2(dz, -dx) * (weight / (2.0 * h))


func _init(cfg: WindConfig, seed_value: int) -> void:
	_cfg = cfg
	_seed = seed_value
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var seeds: Array[int] = [seed_value * 2 + 1, seed_value * 2 + 2]
	var phases: Array[float] = [rng.randf_range(0.0, 50.0), rng.randf_range(0.0, 50.0)]
	_live.append(_new_shape(seeds, phases))
	set_now({"bend_deg": 20.0, "size_m": 2000.0, "life_s": 1800.0, "along": 1.0})


## v: {"bend_deg", "size_m", "life_s", "along"}. Replaces the newest pattern's look at once, no fade.
func set_now(v: Dictionary) -> void:
	_apply_look(_live.back(), v)


## The newest pattern's drawn values: {"bend_deg", "size_m", "life_s", "along"}.
func values() -> Dictionary:
	var s: Shape = _live.back()
	return {"bend_deg": s.bend_deg, "size_m": s.size_m, "life_s": s.life_s, "along": s.along}


## How much of the pattern speeds and slows the wind now; moves from the old value to the new one
## during a fade (the squares of the fade's weights).
func along() -> float:
	if _live.size() == 1:
		return _live[0].along
	return lerpf(_live[0].along, _live[1].along, pow(sin(_fade_angle()), 2.0))


## The kind wanted now: the waiting one, else the newest pattern's.
func kind() -> StringName:
	return StringName(_waiting["id"]) if not _waiting.is_empty() else _kind


## True while two patterns are crossfading.
func fading() -> bool:
	return _live.size() > 1


## The weather kind changed. r: {"bend_deg": Vector2, "size_m": Vector2, "life_s": Vector2,
## "along": float} (min, max): a new pattern is drawn within them and fades in over
## WindConfig.pattern_fade_s. The first change ever, and at_once (which also drops a running fade
## and a waiting kind), apply with no fade. During a fade only the latest new kind waits for it.
func change_kind(id: StringName, r: Dictionary, at_once: bool = false) -> void:
	if at_once and id == _kind:
		_waiting = {}
		finish_fade()
		return
	if not at_once and id == kind():
		return
	if not at_once and fading():
		if id == _kind:  # the kind fading in is wanted after all
			_waiting = {}
		else:
			_waiting = {"id": id, "r": r.duplicate()}
		return
	_waiting = {}
	var s: Shape = _draw(r)
	_kind = id
	if at_once or _changes == 1:  # the first draw has nothing to fade from
		_live = [s]
	else:
		_live.append(s)
		_fade_t = 0.0


## Ends a crossfade at once, then applies a waiting kind at once too.
func finish_fade() -> void:
	if fading():
		_live = [_live.back()]
	_fade_t = 0.0
	if not _waiting.is_empty():
		var w: Dictionary = _waiting
		_waiting = {}
		change_kind(StringName(w["id"]), w["r"], true)


## Moves every pattern's phase on by one full life, so the map looks new (skip time).
func skip_ahead() -> void:
	for s in _live:
		for l in s.layers:
			l.phase += _cfg.pattern_phase_per_life * l.evolve


## Moves the drift offsets and phases on by dt wind seconds. base_from: radians, base_speed: m/s.
func step(dt: float, base_from: float, base_speed: float) -> void:
	_base_from = base_from
	var dir: Vector2 = _downwind()
	for s in _live:
		s.advance(dt, dir, base_speed, _cfg)
	if not fading():
		return
	_fade_t += dt
	var fade_s: float = maxf(_cfg.pattern_fade_s, 0.001)
	if _fade_t >= fade_s:
		var left: float = _fade_t - fade_s
		_live = [_live.back()]
		_fade_t = 0.0
		if not _waiting.is_empty():
			var w: Dictionary = _waiting
			_waiting = {}
			change_kind(StringName(w["id"]), w["r"])
			_fade_t = minf(left, fade_s * 0.999)


## Dimensionless velocity added to the unit downwind vector: x = downwind part, y = part to the
## right of it. While fading, the old and new patterns blend with weights cos and sin of the
## progress, so the strength holds.
func offset_at(p: Vector2) -> Vector2:
	var d: Vector2 = _downwind()
	if _live.size() == 1:
		return _live[0].offset_at(p, d)
	var a: float = _fade_angle()
	return _live[0].offset_at(p, d) * cos(a) + _live[1].offset_at(p, d) * sin(a)


## Progress of the crossfade as an angle, 0 to a quarter turn.
func _fade_angle() -> float:
	return clampf(_fade_t / maxf(_cfg.pattern_fade_s, 0.001), 0.0, 1.0) * PI * 0.5


## The Wind.extra_fields callable: v turned and scaled by the pattern at p.
func field(p: Vector2, _t: float, v: Vector2) -> Vector2:
	if v == Vector2.ZERO:
		return v
	var r: Vector2 = Vector2(1.0, 0.0) + offset_at(p)
	var len: float = maxf(r.length(), _cfg.pattern_min_factor)
	var a: float = r.angle() if r.length() > 0.0 else 0.0
	return v.rotated(a) * len


## All state, JSON safe: floats as the text of their 64 bits and ints as text, because JSON turns
## ints into floats and may round both.
func to_dict() -> Dictionary:
	var live: Array = []
	for s in _live:
		live.append(s.to_dict())
	var out := {
		"seed": str(_seed),
		"changes": str(_changes),
		"kind": str(_kind),
		"fade_t": _enc(_fade_t),
		"base_from": _enc(_base_from),
		"live": live,
	}
	if not _waiting.is_empty():
		var r: Dictionary = _waiting["r"]
		var rd := {}
		for key in ["bend_deg", "size_m", "life_s"]:
			var v: Vector2 = r[key]
			rd[key] = [_enc(v.x), _enc(v.y)]
		rd["along"] = _enc(float(r["along"]))
		out["waiting"] = {"id": str(_waiting["id"]), "r": rd}
	return out


## Restores to_dict(). Damaged or missing input changes nothing past what is valid: a bad
## pattern list leaves the current patterns, a bad waiting kind is dropped.
func from_dict(d: Dictionary) -> void:
	var raw: Variant = d.get("live", null)
	if not raw is Array:
		return
	var live: Array[Shape] = []
	for item: Variant in (raw as Array).slice(-2):
		var s: Shape = _shape_from(item)
		if s == null:
			return
		live.append(s)
	if live.is_empty():
		return
	_live = live
	_seed = _dec_int(d.get("seed"), _seed)
	_changes = _dec_int(d.get("changes"), _changes)
	_kind = StringName(str(d.get("kind", _kind)))
	_base_from = _dec(d.get("base_from"), _base_from)
	_fade_t = clampf(_dec(d.get("fade_t"), 0.0), 0.0, maxf(_cfg.pattern_fade_s, 0.001))
	if _live.size() == 1:
		_fade_t = 0.0
	_waiting = _waiting_from(d.get("waiting"))


func _new_shape(seeds: Array[int], phases: Array[float]) -> Shape:
	var s := Shape.new()
	for i in 2:
		var l := Layer.new(seeds[i])
		l.shift = LAYER_SHIFT[i]
		l.weight = _cfg.pattern_weights[i]
		l.size_k = 1.0 if i == 0 else _cfg.pattern_small_size
		l.drift = 1.0 if i == 0 else _cfg.pattern_small_drift
		l.evolve = 1.0 if i == 0 else _cfg.pattern_small_evolve
		l.phase = phases[i]
		s.layers.append(l)
	return s


## A new pattern with values, noise seeds and phases from the draw for the next change count.
func _draw(r: Dictionary) -> Shape:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, _changes])
	_changes += 1
	var v := {}
	for key in ["bend_deg", "size_m", "life_s"]:
		var rg: Vector2 = r[key]
		v[key] = rng.randf_range(rg.x, rg.y)
	v["along"] = float(r["along"])
	var seeds: Array[int] = [rng.randi(), rng.randi()]
	var phases: Array[float] = [rng.randf_range(0.0, 50.0), rng.randf_range(0.0, 50.0)]
	var s: Shape = _new_shape(seeds, phases)
	_apply_look(s, v)
	return s


func _shape_from(item: Variant) -> Shape:
	if not item is Dictionary:
		return null
	var sd: Dictionary = item
	var ld: Variant = sd.get("layers", null)
	if not ld is Array or (ld as Array).size() != 2:
		return null
	var seeds: Array[int] = []
	var phases: Array[float] = []
	var offsets: Array[Vector2] = []
	for l: Variant in ld:
		if not l is Dictionary:
			return null
		var lv: Dictionary = l
		if not lv.has("seed") or not lv.has("phase") or not lv.has("offset"):
			return null
		var o: Variant = lv["offset"]
		if not o is Array or (o as Array).size() != 2:
			return null
		seeds.append(_dec_int(lv["seed"], 0))
		phases.append(_dec(lv["phase"], 0.0))
		offsets.append(Vector2(_dec((o as Array)[0], 0.0), _dec((o as Array)[1], 0.0)))
	var s: Shape = _new_shape(seeds, phases)
	for i in 2:
		s.layers[i].offset = offsets[i]
	var look := {
		"bend_deg": _dec(sd.get("bend_deg"), 20.0),
		"size_m": _dec(sd.get("size_m"), 2000.0),
		"life_s": _dec(sd.get("life_s"), 1800.0),
		"along": _dec(sd.get("along"), 1.0),
	}
	look["bend_deg"] = clampf(look["bend_deg"], 0.0, 80.0)
	look["size_m"] = maxf(look["size_m"], 1.0)
	look["life_s"] = maxf(look["life_s"], 1.0)
	_apply_look(s, look)
	return s


func _waiting_from(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var w: Dictionary = raw
	var rd: Variant = w.get("r")
	if not w.get("id") is String or not rd is Dictionary:
		return {}
	var r := {}
	for key in ["bend_deg", "size_m", "life_s"]:
		var pair: Variant = (rd as Dictionary).get(key)
		if not pair is Array or (pair as Array).size() != 2:
			return {}
		r[key] = Vector2(_dec((pair as Array)[0], 1.0), _dec((pair as Array)[1], 1.0))
	r["along"] = _dec((rd as Dictionary).get("along"), 1.0)
	return {"id": StringName(w["id"]), "r": r}


func _apply_look(s: Shape, v: Dictionary) -> void:
	s.bend_deg = float(v["bend_deg"])
	s.bend_scale = tan(deg_to_rad(s.bend_deg)) / P90_SIGMA / CURL_RMS * BEND_FIT
	s.size_m = float(v["size_m"])
	s.life_s = float(v["life_s"])
	s.along = float(v["along"])


func _downwind() -> Vector2:
	var a: float = _base_from + PI
	return Vector2(sin(a), -cos(a))


static func _enc(f: float) -> String:
	return str(PackedFloat64Array([f]).to_byte_array().decode_s64(0))


## A float from _enc text; a plain finite number is taken as it is; anything else gives fallback.
static func _dec(v: Variant, fallback: float) -> float:
	if v is String and (v as String).is_valid_int():
		var b := PackedByteArray()
		b.resize(8)
		b.encode_s64(0, (v as String).to_int())
		var f: float = b.decode_double(0)
		return f if is_finite(f) else fallback
	if (v is float or v is int) and is_finite(float(v)):
		return float(v)
	return fallback


static func _dec_int(v: Variant, fallback: int) -> int:
	if v is String and (v as String).is_valid_int():
		return (v as String).to_int()
	return fallback
