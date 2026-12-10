class_name PolarTable
extends Resource
## Target boat speeds of one boat type (kn) by true wind speed and angle (ticket 86; the numbers
## came from ticket 12's Polars). Never used by the physics; used by auto-sail, the HUD and
## tests. A boat type's polar lives in data/boats/<id>_polar.tres.

## True wind speed rows, kn.
@export var tws_kn: Array[float] = []
## Best beat angle per TWS row, degrees.
@export var beat_twa: Array[float] = []
## Boat speed at the best beat angle per TWS row, kn.
@export var beat_kn: Array[float] = []
## True wind angle columns after the beat, degrees.
@export var twa_cols: Array[float] = []
## Boat speed per TWS row and TWA column, kn (one Array[float] per row).
@export var speed_rows: Array = []
## No speed this close to the wind or closer, degrees.
@export var no_go_deg: float = 30.0

# last answers of the best-angle searches (auto-sail asks every tick with the same tws)
var _up_tws: float = NAN
var _up_twa: float = 0.0
var _down_tws: float = NAN
var _down_twa: float = 0.0


func speed_kn(tws: float, twa_deg: float) -> float:
	var twa: float = absf(wrapf(twa_deg, -180.0, 180.0))
	var w: float = maxf(tws, 0.0)
	if w <= tws_kn[0]:
		return _row_speed(0, twa) * w / tws_kn[0]
	var last: int = tws_kn.size() - 1
	if w >= tws_kn[last]:
		return _row_speed(last, twa)
	var i: int = 0
	while tws_kn[i + 1] < w:
		i += 1
	var t: float = (w - tws_kn[i]) / (tws_kn[i + 1] - tws_kn[i])
	return lerpf(_row_speed(i, twa), _row_speed(i + 1, twa), t)


## Degrees; the angle of best speed x cos(twa) over 30..90 in 1 degree steps.
func best_upwind_twa(tws: float) -> float:
	if tws == _up_tws:
		return _up_twa
	var best: float = no_go_deg
	var best_vmg: float = -INF
	for a in range(30, 91):
		var vmg: float = speed_kn(tws, a) * cos(deg_to_rad(a))
		if vmg > best_vmg:
			best_vmg = vmg
			best = a
	_up_tws = tws
	_up_twa = best
	return best


## Degrees; the angle of best -speed x cos(twa) over 90..180 in 1 degree steps.
func best_downwind_twa(tws: float) -> float:
	if tws == _down_tws:
		return _down_twa
	var best: float = 180.0
	var best_vmg: float = -INF
	for a in range(90, 181):
		var vmg: float = -speed_kn(tws, a) * cos(deg_to_rad(a))
		if vmg > best_vmg:
			best_vmg = vmg
			best = a
	_down_tws = tws
	_down_twa = best
	return best


func _row_speed(row: int, twa: float) -> float:
	var beat: float = beat_twa[row]
	var cols: Array = speed_rows[row]
	if twa <= no_go_deg:
		return 0.0
	if twa < beat:
		return beat_kn[row] * (twa - no_go_deg) / (beat - no_go_deg)
	var a0: float = beat
	var s0: float = beat_kn[row]
	for j in twa_cols.size():
		var a1: float = twa_cols[j]
		var s1: float = cols[j]
		if twa <= a1:
			return lerpf(s0, s1, (twa - a0) / (a1 - a0))
		a0 = a1
		s0 = s1
	return s0
