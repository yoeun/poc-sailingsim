class_name Polars
extends RefCounted
## Target boat speeds of the Sloop 32 (kn) by true wind speed and angle. Never used by the
## physics; used by auto-sail, the HUD and tests.

const TWS_KN: Array[float] = [6.0, 8.0, 10.0, 12.0, 16.0, 20.0]
## Best beat angle per TWS row (ticket 71: about 45 deg at 12 kn, wider in light air, 43 in
## 16-20 kn, as a 32 ft cruiser points; a tack then turns about 90 deg).
const BEAT_TWA: Array[float] = [50.0, 48.0, 46.0, 45.0, 43.0, 43.0]
const BEAT_KN: Array[float] = [4.4, 5.1, 5.5, 5.6, 5.7, 5.8]
const TWA_COLS: Array[float] = [60.0, 90.0, 120.0, 150.0, 180.0]
const SPEED_KN: Array[Array] = [
	[5.2, 5.5, 4.8, 3.2, 2.5],
	[5.9, 6.1, 5.8, 4.0, 3.3],
	[6.2, 6.4, 6.3, 4.8, 4.0],
	[6.3, 6.7, 6.6, 5.4, 4.6],
	[6.5, 7.2, 7.3, 6.0, 5.6],
	[6.6, 7.4, 7.6, 6.7, 6.2],
]
const NO_GO_DEG: float = 30.0

# last answers of the best-angle searches (auto-sail asks every tick with the same tws)
static var _up_tws: float = NAN
static var _up_twa: float = 0.0
static var _down_tws: float = NAN
static var _down_twa: float = 0.0


static func speed_kn(tws_kn: float, twa_deg: float) -> float:
	var twa: float = absf(wrapf(twa_deg, -180.0, 180.0))
	var tws: float = maxf(tws_kn, 0.0)
	if tws <= TWS_KN[0]:
		return _row_speed(0, twa) * tws / TWS_KN[0]
	var last: int = TWS_KN.size() - 1
	if tws >= TWS_KN[last]:
		return _row_speed(last, twa)
	var i: int = 0
	while TWS_KN[i + 1] < tws:
		i += 1
	var t: float = (tws - TWS_KN[i]) / (TWS_KN[i + 1] - TWS_KN[i])
	return lerpf(_row_speed(i, twa), _row_speed(i + 1, twa), t)


## Degrees; the angle of best speed x cos(twa) over 30..90 in 1 degree steps.
static func best_upwind_twa(tws_kn: float) -> float:
	if tws_kn == _up_tws:
		return _up_twa
	var best: float = NO_GO_DEG
	var best_vmg: float = -INF
	for a in range(30, 91):
		var vmg: float = speed_kn(tws_kn, a) * cos(deg_to_rad(a))
		if vmg > best_vmg:
			best_vmg = vmg
			best = a
	_up_tws = tws_kn
	_up_twa = best
	return best


## Degrees; the angle of best -speed x cos(twa) over 90..180 in 1 degree steps.
static func best_downwind_twa(tws_kn: float) -> float:
	if tws_kn == _down_tws:
		return _down_twa
	var best: float = 180.0
	var best_vmg: float = -INF
	for a in range(90, 181):
		var vmg: float = -speed_kn(tws_kn, a) * cos(deg_to_rad(a))
		if vmg > best_vmg:
			best_vmg = vmg
			best = a
	_down_tws = tws_kn
	_down_twa = best
	return best


static func _row_speed(row: int, twa: float) -> float:
	var beat: float = BEAT_TWA[row]
	var cols: Array = SPEED_KN[row]
	if twa <= NO_GO_DEG:
		return 0.0
	if twa < beat:
		return BEAT_KN[row] * (twa - NO_GO_DEG) / (beat - NO_GO_DEG)
	var a0: float = beat
	var s0: float = BEAT_KN[row]
	for j in TWA_COLS.size():
		var a1: float = TWA_COLS[j]
		var s1: float = cols[j]
		if twa <= a1:
			return lerpf(s0, s1, (twa - a0) / (a1 - a0))
		a0 = a1
		s0 = s1
	return s0
