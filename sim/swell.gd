class_name Swell
extends RefCounted
## Big seas (#118): the long waves, whose height the weather sets (WeatherKind.sea_height_m), not the
## wind at the boat. Waves.swell holds the active one (null = off: the sea of wind waves alone).
##
## One number is the state: height_m, the largest wave (trough to crest with every crest meeting) of
## long and wind waves together at the weather's own wind. It follows the larger of the weather now
## and the plan's next hours, so a storm's sea is there when the storm arrives; the period and the
## wind waves' part come from the kinds' table by height. Two sets of two waves each: a new wind
## direction (16 compass points) takes the idle set, which fades in while the other fades out.
## Long waves are never turned. Waves.update_swell() steps it and keeps the phases continuous.

const CONFIG_PATH: String = "res://data/swell_config.tres"
const SETS: int = 2
const PER_SET: int = 2
const DIRS: int = 16
const KN: float = 0.514444
const HOUR_S: float = 3600.0
const LIMIT_POWER: float = 6.0  # how sharply depth_factor() bends at the limit
const SETTLED_M: float = 1e-4

static var config: SwellConfig  # loaded lazily

var seed_value: int = 0  # Game.rng_seed(Game.RNG_SWELL): the hurricanes' strength
var height_m: float = NAN  # largest wave now; NAN = not started: the next tick takes the target
var dirs: PackedInt32Array = PackedInt32Array([0, 0])  # per set: where it comes FROM, 0 = N, 4 = E
var active: int = 0  # the set of the direction now
var fade: float = 1.0  # its share of the height; the other set has the rest
## SETS x PER_SET waves: direction of travel x, z, amplitude (m), wavelength (m).
var waves: Array[Vector4] = []
var wind_amp: float = 0.0  # the weather's wind waves' amplitude sum (m), for the shallow limit
var version: int = 0  # counts changes of `waves`

var _snap: bool = false
var _heights: PackedFloat64Array = PackedFloat64Array()  # the kinds' table, by height
var _periods: PackedFloat64Array = PackedFloat64Array()
var _wind_amps: PackedFloat64Array = PackedFloat64Array()


## kinds: Weather.kinds (StringName -> WeatherKind).
func _init(kinds: Dictionary, seed_in: int) -> void:
	seed_value = seed_in
	var rows: Array[Vector3] = []
	for id: StringName in kinds:
		var k: WeatherKind = kinds[id]
		var amp: float = wind_amp_sum(k.wind_kn)
		rows.append(Vector3(k.sea_height_m, k.sea_period_s, amp))
		if k.sea_height_max_m > k.sea_height_m:
			rows.append(Vector3(k.sea_height_max_m, k.sea_period_s, amp))
	rows.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x)
	for r: Vector3 in rows:
		_heights.append(r.x)
		_periods.append(r.y)
		_wind_amps.append(r.z)
	_rebuild()


static func cfg() -> SwellConfig:
	if config == null:
		config = load(CONFIG_PATH) as SwellConfig
		if config == null:
			config = SwellConfig.new()
	return config


## The sea scale the wind waves settle at in a steady wind (WaveBackend.update_sea_state).
static func wind_sea_scale(wind_kn: float) -> float:
	var c: WaterConfig = Waves.cfg()
	var s: float = pow(maxf(wind_kn, 0.0) * KN / c.ref_wind_mps, c.wind_exponent)
	return clampf(s, c.sea_scale_min, c.sea_scale_max)


## The wind waves' amplitude sum (m) in a steady wind, in the open.
static func wind_amp_sum(wind_kn: float) -> float:
	var s: float = 0.0
	for comp: Vector3 in Waves.cfg().components:
		s += comp.y
	return s * Waves.cfg().amp_scale * wind_sea_scale(wind_kn)


# --- what the weather asks for (the forecast board reads these too) ---


## The largest wave (m) of kind k that began at game time `start`. A kind with a range (the
## hurricane) rolls it from the seed and its start; started by hand (NAN), it has the maximum.
static func kind_height(k: WeatherKind, start: float, seed_in: int) -> float:
	if k.sea_height_max_m <= k.sea_height_m:
		return k.sea_height_m
	if not is_finite(start):
		return k.sea_height_max_m
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_in, roundi(start)])
	return rng.randf_range(k.sea_height_m, k.sea_height_max_m)


## The weather's plan steps with the sea each brings: { at, height_m }. Steps of one kind in a row are
## one spell of weather, with the start (and so the strength) of its first.
static func planned(w: Weather, seed_in: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if w.locked or w.plan == null:
		return out
	var prev: StringName = w.target.id
	var start: float = w.target_since
	for st: Dictionary in w.plan.steps:
		var id: StringName = st["kind"]
		if id != prev:
			start = float(st["at_game_time"])
		prev = id
		var h: float = kind_height(w.kind(id), start, seed_in)
		out.append({"at": float(st["at_game_time"]), "height_m": h})
	return out


## The sea the weather asks for at game time now: the kind in force, or a higher one that is due
## within lead_h.
func target_height(w: Weather, now: float) -> float:
	var h: float = kind_height(w.target, w.target_since, seed_value)
	for st: Dictionary in planned(w, seed_value):
		if float(st["at"]) - now > cfg().lead_h * HOUR_S + 1e-3:
			break
		h = maxf(h, float(st["height_m"]))
	return h


# --- stepping ---


## The next tick takes the weather's height and direction at once (weather forced by hand).
func snap() -> void:
	_snap = true


## dt: game seconds. target: target_height(). from_deg: the direction the weather comes from.
func tick(dt: float, target: float, from_deg: float) -> void:
	var c: SwellConfig = cfg()
	var dir: int = dir_index(from_deg)
	if _snap or not is_finite(height_m):
		_snap = false
		height_m = target
		dirs[active] = dir
		fade = 1.0
		_rebuild()
		return
	var changed: bool = false
	if height_m != target:
		var tau: float = (c.rise_tau_h if target > height_m else c.fall_tau_h) * HOUR_S
		height_m = target + (height_m - target) * exp(-dt / tau)
		if absf(height_m - target) < SETTLED_M:
			height_m = target
		changed = true
	if fade < 1.0:
		fade = minf(1.0, fade + dt / (c.dir_fade_h * HOUR_S))
		changed = true
	elif dir != dirs[active]:
		active = 1 - active  # the idle set has no height: it may take the new direction
		dirs[active] = dir
		fade = minf(1.0, dt / (c.dir_fade_h * HOUR_S))
		changed = true
	if changed:
		_rebuild()


static func dir_index(from_deg: float) -> int:
	return posmod(roundi(from_deg * DIRS / 360.0), DIRS)


## The long waves' amplitude sum (m) in open water: the table's height less the wind waves' part.
func amplitude() -> float:
	if not is_finite(height_m):
		return 0.0
	return maxf(height_m * 0.5 - _at(_wind_amps, height_m), 0.0)


func period_s() -> float:
	return _at(_periods, height_m if is_finite(height_m) else 0.0)


## The main long wave's length in deep water (m).
func wavelength_m() -> float:
	return Waves.G * period_s() * period_s() / TAU


## Factor on the long waves where their (sheltered) amplitude sum is amp and the water depth_m deep:
## 1 in deep water, smoothly never more than the limit in the shallows (SwellConfig).
func depth_factor(amp: float, depth_m: float) -> float:
	var c: SwellConfig = cfg()
	var lim: float = minf(c.depth_share * depth_m, c.trough_share * depth_m - wind_amp)
	if lim <= 0.0:
		return 0.0
	return pow(1.0 + pow(minf(amp / lim, 1e5), LIMIT_POWER), -1.0 / LIMIT_POWER)


func to_dict() -> Dictionary:
	return {
		"height_m": height_m if is_finite(height_m) else -1.0,
		"dirs": Array(dirs),
		"active": active,
		"fade": fade,
	}


func from_dict(d: Dictionary) -> void:
	var h: float = float(d.get("height_m", -1.0))
	height_m = h if h >= 0.0 else NAN
	var a: Array = d.get("dirs", [])
	for i: int in mini(a.size(), SETS):
		dirs[i] = posmod(int(a[i]), DIRS)
	active = clampi(int(d.get("active", 0)), 0, SETS - 1)
	fade = clampf(float(d.get("fade", 1.0)), 0.0, 1.0)
	_rebuild()


func _rebuild() -> void:
	var c: SwellConfig = cfg()
	var amp: float = amplitude()
	var wl: float = wavelength_m()
	wind_amp = _at(_wind_amps, height_m) if is_finite(height_m) else 0.0
	waves.clear()
	for s: int in SETS:
		var share: float = amp * (fade if s == active else 1.0 - fade)
		var to: float = TAU * dirs[s] / DIRS + PI
		var d := Vector2(sin(to), -cos(to))
		waves.append(Vector4(d.x, d.y, share * c.main_share, wl))
		d = d.rotated(deg_to_rad(c.second_turn_deg))
		var wl2: float = wl * c.second_period * c.second_period
		waves.append(Vector4(d.x, d.y, share * (1.0 - c.main_share), wl2))
	version += 1


## Linear in the kinds' table at largest wave h (clamped at its ends).
func _at(col: PackedFloat64Array, h: float) -> float:
	if col.is_empty():
		return 0.0
	for i: int in range(1, _heights.size()):
		if h <= _heights[i]:
			var span: float = _heights[i] - _heights[i - 1]
			var t: float = (h - _heights[i - 1]) / span if span > 0.0 else 1.0
			return lerpf(col[i - 1], col[i], clampf(t, 0.0, 1.0))
	return col[col.size() - 1]
