class_name BearingTool
extends PlotTool
## Hand-bearing compass (ticket 38). The cursor snaps to marks, lighthouses and island peaks; A
## takes a bearing from the boat's true position to the landmark, read in whole magnetic degrees
## with a seeded random error of up to ±2° (uniform, like a real hand-bearing compass): "Bearing
## 047°M". A again draws its line of position through the landmark along the reciprocal, 3 nm
## long, labelled with the bearing and the game clock time it was taken.

## Test hook: the largest compass error in degrees (0 = the bearing to the nearest degree).
static var error_max_deg: float = 2.0

## The bearing waiting for its line: { landmark: Vector2, name: String, bearing_m: float,
## true_pos: Vector2, sim_time: float, game_time: float }; empty = none.
var pending: Dictionary = {}


func title() -> String:
	return tr_s("PLOT_TOOL_BEARING")


func landmarks_only() -> bool:
	return true


func press() -> void:
	status = ""
	if not pending.is_empty():
		draw_lop()
		return
	var b: Dictionary = take_at_cursor()
	if not b.is_empty():
		pending = b
		Events.message.emit(tr_s("PLOT_BEARING") % PlotLayer.deg_m_text(b["bearing_m"]), &"info")


## Takes a bearing on the landmark under the cursor; {} (with a warning) without one.
func take_at_cursor() -> Dictionary:
	if fc == null or fc.physics == null:
		return {}
	var lm: Dictionary = fc.landmark()
	if lm.is_empty():
		warn("PLOT_PICK_LANDMARK")
		return {}
	var b: Dictionary = take(fc.physics.pos, lm["p"], plot)
	b["name"] = fc.hover_name()
	return b


## A bearing from the boat's true position to landmark (the error seeded by the game seed and
## the plot's bearing count).
static func take(boat_pos: Vector2, landmark: Vector2, pl: PlotLayer) -> Dictionary:
	var true_deg: float = NavUtil.bearing_true_deg(boat_pos, landmark)
	var s: int = Game.rng_seed(Game.RNG_PLOT) * 7919 + pl.bearings_taken
	pl.bearings_taken += 1
	return {
		"landmark": landmark,
		"name": "",
		"bearing_m": float(reading(NavUtil.to_magnetic_deg(true_deg), s)),
		"true_pos": boat_pos,
		"sim_time": Clock.sim_time,
		"game_time": Clock.game_time,
	}


## A compass reading of a magnetic bearing: a whole degree picked uniformly among those within
## error_max_deg of it (the nearest whole degree when the hook is 0).
static func reading(mag_deg: float, rng_seed: int) -> int:
	if error_max_deg <= 0.0:
		return roundi(mag_deg) % 360
	var lo: int = ceili(mag_deg - error_max_deg)
	var hi: int = floori(mag_deg + error_max_deg)
	if hi < lo:
		return roundi(mag_deg) % 360
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	return posmod(rng.randi_range(lo, hi), 360)


## Draws the pending bearing's line of position.
func draw_lop() -> Dictionary:
	if pending.is_empty():
		return {}
	var b: Dictionary = pending
	pending = {}
	plot.add_lop(b["landmark"], b["bearing_m"], b["game_time"])
	return b


func draw(view: ChartView) -> void:
	if pending.is_empty():
		return
	var pts: PackedVector2Array = PlotLayer.lop_points(pending["landmark"], pending["bearing_m"])
	preview(view.canvas(), view.world_to_view(pts[0]), view.world_to_view(pts[1]))


func lines() -> Array[String]:
	if pending.is_empty():
		return [tr_s("PLOT_BEARING_HELP")]
	return [bearing_line(pending)]


static func bearing_line(b: Dictionary) -> String:
	var s: String = tr_s("PLOT_BEARING") % PlotLayer.deg_m_text(b["bearing_m"])
	if String(b.get("name", "")) != "":
		s += " · " + String(b["name"])
	return s


func hints() -> Array:
	var a: String = tr_s("PLOT_HINT_TAKE") if pending.is_empty() else tr_s("PLOT_HINT_LOP")
	return [[&"engine", a], [&"reef_out", tr_s("PLOT_HINT_DONE")]]
