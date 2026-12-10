extends LessonChecker
## Lesson C11 Weather and lee shores (ticket 64). Phase 1 at the dock: the forecast board shows
## (ticket 40, ForecastBoard) and QuizHost asks two forecast questions on its blocks (both right
## to go on), then the sail-plan card (bank sail_plan: one fixed question, any answer goes on).
## Phase 2: the boat moves to the lee_shore_start spot under the chosen plan and a squall cell
## (gust front params "front_kn") forms params "squall_m" upwind; reef 1 or more must be in
## (not still reefing) when its leading edge reaches the boat, else "The gust front hit with
## no reef in". Phase 3: the wind settles at params "phase3_kn" from params "wind_from_deg";
## params "hold_s" (600) with the hull at least params "keep_m" (200) from the lee_shore_line
## (closer restarts it with a hint). Inside params "fail_m" (100) of that line at any time after
## the move fails: "Too close to the lee shore".

## Sail plans by the card's option index: [reef, jib furl, main up].
const PLANS: Array = [[1, 0.75, true], [0, 1.0, true], [0, 0.75, true], [0, 1.0, false]]
const FADE_S: float = 1.0
const CELL_RADIUS_M: float = 600.0

var plan: int = -1
var cell: SquallCell
var _asked: int = -1
var _line_a: Vector2
var _line_b: Vector2
var _hold_t: float = 0.0
var _moved: bool = false
var _layer: CanvasLayer


func _setup() -> void:
	add_step("LESSON_C11_STEP_FORECAST", [int(params.get("forecast_count", 2))])
	add_step("LESSON_C11_STEP_PLAN")
	add_step("LESSON_C11_STEP_REEF")
	add_step(
		"LESSON_C11_STEP_LEE_SHORE",
		[
			roundi(float(params.get("hold_s", 600.0)) / 60.0),
			roundi(float(params.get("phase3_kn", 20.0))),
			roundi(float(params.get("keep_m", 200.0))),
		]
	)
	var line: Dictionary = LessonSpots.get_spot(&"lee_shore_line")
	_line_a = line.get("a", Vector2.ZERO)
	_line_b = line.get("b", Vector2.ZERO)


## Metres from the hull outline to the lee shore line.
func shore_distance() -> float:
	var p: BoatPhysics = physics()
	if p == null:
		return INF
	var best: float = INF
	for q: Vector2 in BoatTypes.of_physics(p).outline:
		var w: Vector2 = p.pos + p.forward() * q.x + p.starboard() * q.y
		best = minf(
			best, w.distance_to(Geometry2D.get_closest_point_to_segment(w, _line_a, _line_b))
		)
	return best


func _tick(dt: float) -> void:
	var s: int = current_step()
	if s == 0 and _asked < 0:
		_asked = 0
		_show_board()
		var blocks: Array[Dictionary] = ForecastBoard.blocks(Weather.main, Clock.game_time)
		var n: int = int(params.get("forecast_count", 2))
		quiz_requested.emit(&"forecast", n, n, {"forecast": blocks})
		return
	if s == 1 and _asked < 1:
		_asked = 1
		quiz_requested.emit(&"sail_plan", 1, 0, {})
		return
	if not _moved:
		return
	var d: float = shore_distance()
	if d < float(params.get("fail_m", 100.0)):
		fail_now("LESSON_C11_FAIL_LEE_SHORE")
		return
	if s == 2:
		_judge_front()
	elif s == 3:
		if d < float(params.get("keep_m", 200.0)):
			if _hold_t > 0.0:
				show_hint("LESSON_C11_HINT_LEE_SHORE")
			_hold_t = 0.0
		else:
			_hold_t += dt
			if _hold_t >= float(params.get("hold_s", 600.0)) - 1e-6:
				complete_step(3)


func _judge_front() -> void:
	var p: BoatPhysics = physics()
	if cell == null or p.pos.distance_to(cell.center) > cell.radius:
		return
	var c: BoatControls = boat().controls
	if c.reef < 1 or c.main_state == BoatControls.MainState.REEFING:
		fail_now("LESSON_C11_FAIL_NO_REEF")
		return
	complete_step(2)
	var from: float = deg_to_rad(float(params.get("wind_from_deg", 75.0)))
	var kn: float = float(params.get("phase3_kn", 20.0))
	Wind.main.set_target(from, kn * KN, float(params.get("gustiness", 0.3)))
	# The cell still carries its front: params "front_kn" over the new wind as well.
	cell.boost = maxf(float(params.get("front_kn", 25.0)) / kn - 1.0, 0.0)


func on_quiz_result(correct: int, total: int) -> void:
	match current_step():
		0:
			_hide_board()
			if correct < total or total == 0:
				fail_now("LESSON_FAIL_QUIZ", [correct, total, total])
				return
			complete_step(0)
		1:
			var chosen: Array = QuizHost.chosen
			plan = int(chosen[0]) if not chosen.is_empty() else 0
			plan = clampi(plan, 0, PLANS.size() - 1)
			complete_step(1)
			_move_to_lee_shore()


## Lines off, the boat to the start spot under the chosen plan, the squall upwind.
func _move_to_lee_shore() -> void:
	var b: PlayerBoat = boat()
	var md: ManualDocking = world.get(&"manual_docking") as ManualDocking
	if md != null and md.state != ManualDocking.State.FREE:
		md.cast_off()
	var p: BoatPhysics = b.physics
	p.pos = LessonSpots.pos(&"lee_shore_start")
	p.heading = deg_to_rad(LessonSpots.heading_deg(&"lee_shore_start"))
	p.u = float(params.get("start_kn", 5.0)) * KN
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	var pl: Array = PLANS[plan]
	var up: bool = bool(pl[2])
	(
		b
		. controls
		. from_dict(
			{
				"main_state": BoatControls.MainState.UP if up else BoatControls.MainState.DOWN,
				"reef": int(pl[0]),
				"main_hoist": 1.0 if up else 0.0,
				"main_sheet": 0.45,
				"jib_sheet": 0.45,
				"jib_furl": float(pl[1]),
				"furl_target": float(pl[1]),
			}
		)
	)
	b.snap_visual()
	var sq: Squalls = world.get(&"squalls") as Squalls
	if sq != null:
		sq.boat_pos = p.pos
		cell = sq.spawn_now(float(params.get("squall_m", 3000.0)))
		cell.radius = CELL_RADIUS_M
		var base_kn: float = Wind.main.base_speed / KN
		cell.boost = maxf(float(params.get("front_kn", 25.0)) / maxf(base_kn, 1.0) - 1.0, 0.0)
	_moved = true
	_fade()


func _show_board() -> void:
	var r: LessonRunner = runner()
	if r == null or not r.show_ui:
		return
	_layer = CanvasLayer.new()
	_layer.layer = LessonRunner.LAYER + 1
	world.add_child(_layer)
	var board := ForecastBoard.new()
	board.layout = ForecastBoard.Layout.LIST
	board.panel = true
	board.position = Vector2(48.0, 96.0)
	_layer.add_child(board)
	board.show_from(Clock.game_time)


func _hide_board() -> void:
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null


## A 1 s fade from black over the move (only with the lesson's UI).
func _fade() -> void:
	var r: LessonRunner = runner()
	if r == null or not r.show_ui:
		return
	var layer := CanvasLayer.new()
	layer.layer = LessonRunner.LAYER + 1
	world.add_child(layer)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(black)
	var tw: Tween = layer.create_tween()
	tw.tween_property(black, "color:a", 0.0, FADE_S)
	tw.tween_callback(layer.queue_free)
