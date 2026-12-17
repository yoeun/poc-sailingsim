class_name Tide
extends RefCounted
## Tides (#69): the loaded region's harmonic tide, in game time. Height above mean sea
## level h(t) = Σ amp_i × cos(2π × t_h / period_i − phase_i), t_h in game hours since day 1
## 00:00. RegionLoader sets the harmonics (RegionData.tide_harmonics) and hooks Seabed.tide_fn,
## so Seabed.depth carries the tide everywhere; Waves.tide_m lifts the visible and physical sea.
## Chart datum (LAT) is Σ amps below MSL, so the height above datum is h + datum().

const SCAN_S: float = 900.0  # extremes are bracketed on a 15 game-minute scan, then bisected
const BISECT_STEPS: int = 24
const EDGE_S: float = 1.0

static var _amp := PackedFloat64Array()
static var _omega := PackedFloat64Array()  # rad per game hour
static var _phase := PackedFloat64Array()  # rad
static var _max_rate: float = 0.0  # m per game hour, Σ amp × ω
static var _datum: float = 0.0
## Counts every change of the harmonics, so a cache of norm_rate knows when it is stale.
static var revision: int = 0


## Installs a region's harmonics: [{ "name", "period_h", "amp_m", "phase_deg" }]. Empty = no tide.
static func set_harmonics(harmonics: Array[Dictionary]) -> void:
	revision += 1
	_amp = PackedFloat64Array()
	_omega = PackedFloat64Array()
	_phase = PackedFloat64Array()
	_max_rate = 0.0
	_datum = 0.0
	for hd: Dictionary in harmonics:
		var period: float = float(hd.get("period_h", 0.0))
		var amp: float = float(hd.get("amp_m", 0.0))
		if period <= 0.0 or amp == 0.0:
			continue
		_amp.append(amp)
		_omega.append(TAU / period)
		_phase.append(deg_to_rad(float(hd.get("phase_deg", 0.0))))
		_max_rate += absf(amp) * TAU / period
		_datum += amp


static func clear() -> void:
	set_harmonics([] as Array[Dictionary])


static func has_tide() -> bool:
	return not _amp.is_empty()


## Σ amplitudes: chart datum (LAT) is this far below MSL.
static func datum() -> float:
	return _datum


## Metres above mean sea level at game_time (seconds).
static func height(game_time: float) -> float:
	var th: float = game_time / 3600.0
	var h: float = 0.0
	for i: int in _amp.size():
		h += _amp[i] * cos(_omega[i] * th - _phase[i])
	return h


## Metres above chart datum (LAT): what tide tables and the HUD show.
static func height_above_datum(game_time: float) -> float:
	return height(game_time) + _datum


## Metres per game hour, + rising (flood).
static func rate(game_time: float) -> float:
	var th: float = game_time / 3600.0
	var r: float = 0.0
	for i: int in _amp.size():
		r -= _amp[i] * _omega[i] * sin(_omega[i] * th - _phase[i])
	return r


## −1 (max ebb) .. +1 (max flood): rate / the largest rate the harmonics can reach.
static func norm_rate(game_time: float) -> float:
	if _max_rate <= 0.0:
		return 0.0
	return clampf(rate(game_time) / _max_rate, -1.0, 1.0)


## The lowest tide height (above MSL) between game times t0 and t1.
static func lowest_between(t0: float, t1: float) -> float:
	if not has_tide():
		return 0.0
	var lo: float = minf(height(t0), height(t1))
	for e: Dictionary in _extremes_between(t0, t1):
		if e["kind"] == &"low":
			lo = minf(lo, float(e["height"]))
	return lo


## Highs and lows on game day `day` (1 = the first day), in time order:
## [{ "kind": &"high"|&"low", "game_time": float, "height": float (m above MSL) }].
static func extremes(day: int) -> Array[Dictionary]:
	var t0: float = (day - 1) * 86400.0
	return _extremes_between(t0, t0 + 86400.0)


static func _extremes_between(t0: float, t1: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not has_tide() or t1 <= t0:
		return out
	var a: float = t0 - EDGE_S  # an extreme exactly at t0 (day 1 00:00) is still bracketed
	var ra: float = rate(a)
	while a < t1:
		var b: float = minf(a + SCAN_S, t1)
		var rb: float = rate(b)
		if (ra > 0.0 and rb <= 0.0) or (ra < 0.0 and rb >= 0.0):
			var t: float = _bisect(a, b, ra)
			if t >= t0 - EDGE_S * 0.5 and t < t1:
				t = maxf(t, t0)
				var kind: StringName = &"high" if ra > 0.0 else &"low"
				out.append({"kind": kind, "game_time": t, "height": height(t)})
		a = b
		ra = rb
	return out


## The zero of rate() in [a, b] (rate(a) has the sign of ra, rate(b) the other).
static func _bisect(a: float, b: float, ra: float) -> float:
	var lo: float = a
	var hi: float = b
	for i: int in BISECT_STEPS:
		var m: float = (lo + hi) * 0.5
		var rm: float = rate(m)
		if (rm > 0.0) == (ra > 0.0):
			lo = m
		else:
			hi = m
	return (lo + hi) * 0.5
