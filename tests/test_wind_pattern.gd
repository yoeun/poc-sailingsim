extends GutTest
## Issue #120: the wind pattern (drifting curl noise) used as a Wind.extra_fields callable.

const CFG_PATH := "res://data/wind_config.tres"
const GRID_M := 250.0
const SPAN_M := 10000.0
const SUNNY := {
	"bend_deg": Vector2(12.0, 25.0),
	"size_m": Vector2(2000.0, 3000.0),
	"life_s": Vector2(1800.0, 2700.0),
	"along": 1.0
}
const RAIN := {
	"bend_deg": Vector2(15.0, 30.0),
	"size_m": Vector2(1000.0, 2000.0),
	"life_s": Vector2(1200.0, 1800.0),
	"along": 0.8
}
const STORMY := {
	"bend_deg": Vector2(15.0, 25.0),
	"size_m": Vector2(1000.0, 2000.0),
	"life_s": Vector2(900.0, 1200.0),
	"along": 0.5
}
const FROM := 0.7
const SPEED := 8.0
const STEPS_PER_S := 4.0


func _cfg() -> WindConfig:
	return (load(CFG_PATH) as WindConfig).duplicate() as WindConfig


func _points() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	var n: int = int(SPAN_M / GRID_M)
	for i in n:
		for j in n:
			pts.append(Vector2(i, j) * GRID_M)
	return pts


## Direction of field(p, 0, v) relative to v, degrees (positive = turned clockwise).
func _angle_deg(pat: WindPattern, p: Vector2, v: Vector2) -> float:
	return rad_to_deg(v.angle_to(pat.field(p, 0.0, v)))


func _kind_pattern(seed_value := 1) -> WindPattern:
	return WindPattern.new(_cfg(), seed_value)


func _ten_points() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for i in 10:
		pts.append(Vector2(700.0 + i * 800.0, 9000.0 - i * 650.0))
	return pts


## Steps seconds in 1/STEPS_PER_S steps; returns the largest turn of the wind at the ten points,
## deg/s (a jump of half a degree or more reads as 2 deg/s or more).
func _max_turn(pat: WindPattern, seconds: float) -> float:
	var v := Vector2(0.0, 5.0)
	var pts := _ten_points()
	var prev: Array[float] = []
	for p in pts:
		prev.append(_angle_deg(pat, p, v))
	var worst := 0.0
	for i in int(seconds * STEPS_PER_S):
		pat.step(1.0 / STEPS_PER_S, FROM, SPEED)
		for k in pts.size():
			var a: float = _angle_deg(pat, pts[k], v)
			worst = maxf(worst, absf(a - prev[k]) * STEPS_PER_S)
			prev[k] = a
	return worst


func _signature(pat: WindPattern) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for p in _points().slice(0, 40):
		out.append(pat.offset_at(p))
	return out


func _round_trip(d: Dictionary, full_precision: bool) -> Dictionary:
	return JSON.parse_string(JSON.stringify(d, "", false, full_precision))


func test_fade_is_smooth() -> void:
	var pat := _kind_pattern(3)
	pat.change_kind(&"sunny", SUNNY)
	pat.step(100.0, FROM, SPEED)
	pat.change_kind(&"rain", RAIN)
	assert_true(pat.fading())
	var worst := _max_turn(pat, 305.0)
	assert_false(pat.fading())
	assert_lt(worst, 2.0, "turn deg/s through the fade")


func test_save_mid_fade_with_one_waiting() -> void:
	for full_precision in [true, false]:
		var pat := _kind_pattern(11)
		pat.change_kind(&"sunny", SUNNY)
		pat.step(1234.5678, FROM, SPEED)
		pat.change_kind(&"rain", RAIN)
		pat.step(97.31, 1.1, 6.7)
		pat.change_kind(&"stormy", STORMY)
		var d: Dictionary = _round_trip(pat.to_dict(), full_precision)
		var copy := _kind_pattern(99)
		copy.from_dict(d)
		assert_eq(copy.kind(), &"stormy")
		assert_true(copy.fading())
		assert_eq(copy.values(), pat.values())
		assert_eq(_signature(copy), _signature(pat))
		for i in 600:
			pat.step(1.0, 1.1, 6.7)
			copy.step(1.0, 1.1, 6.7)
		assert_eq(_signature(copy), _signature(pat), "precise %s" % full_precision)
		assert_eq(copy.kind(), &"stormy")
		assert_false(copy.fading())
		# the waiting kind started with its own draw, equal on both sides
		assert_eq(copy.values(), pat.values())
