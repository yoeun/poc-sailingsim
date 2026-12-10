extends GutTest
## Ticket 21: the full chart's context, snapping, destinations, land refusal and zoom limits;
## the clock keeps running while it is open; the objective pill's text.

const W: int = 80
const PX: float = 25.0  # a 2 x 2 km synthetic region
const LAND := Rect2i(30, 30, 10, 10)  # land pixels: world (-250..0, -250..0)
const FULL_CHART := preload("res://ui/chart/full_chart.tscn")

var _r: RegionData
var _chart: FullChart
var _ap: Autopilot
var _p: BoatPhysics


func before_each() -> void:
	ChartData.clear_cache()
	InputRouter.reset()
	_r = RegionData.new()
	_r.size_m = Vector2(W, W) * PX
	_r.px_m = PX
	var isl := IslandData.new()
	isl.id = &"test_isle"
	isl.display_name = "Test Isle"
	isl.position = Vector2(-125, -125)
	_r.islands = [isl] as Array[IslandData]
	var dock := DockData.new()
	dock.id = &"test_dock"
	dock.island_id = &"test_isle"
	dock.position = Vector2(300, 300)
	dock.heading_deg = 90.0
	_r.docks = [dock] as Array[DockData]
	var nun := MarkData.new()  # ticket 37: the info panel's mark text
	nun.id = &"test_isle_red_nun_1"
	nun.kind = MarkData.Kind.RED_NUN
	nun.position = Vector2(-600, 600)
	nun.label = "4"
	nun.light = "Fl R 4s"
	_r.marks = [nun] as Array[MarkData]
	var depth := PackedByteArray()
	var bottom := PackedByteArray()
	for y: int in W:
		for x: int in W:
			var land: bool = LAND.has_point(Vector2i(x, y))
			var cm: int = roundi((10.0 + Seabed.DEPTH_OFFSET_M) * 100.0)
			depth.append_array(PackedByteArray([cm >> 8, cm & 0xff]))
			bottom.append(Seabed.CODE_LAND if land else Seabed.CODE_SAND)
	Seabed.set_maps(_r, W, W, depth, bottom, 1, 1, PackedByteArray([255]))
	_p = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_p.pos = Vector2(500, 500)
	_ap = Autopilot.new()
	_ap.physics = _p
	add_child_autofree(_ap)
	_chart = FULL_CHART.instantiate() as FullChart
	_chart.physics = _p
	_chart.autopilot = _ap
	add_child_autofree(_chart)
	_chart.open()


func after_each() -> void:
	if is_instance_valid(_chart):
		_chart.close()
	InputRouter.reset()


func after_all() -> void:
	Seabed.unload()
	ChartData.clear_cache()


func _dock_px() -> Vector2:
	return _chart.chart.world_to_view(Vector2(300, 300))


func test_context() -> void:
	assert_eq(InputRouter.context(), InputRouter.Context.CHART)
	assert_false(InputRouter.boat_input_active())
	_chart.close()
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)
	assert_true(InputRouter.boat_input_active())


func test_open_view() -> void:
	assert_almost_eq(_chart.chart.m_per_px, 4.0, 1e-6)
	assert_almost_eq(_chart.chart.center.distance_to(_p.pos), 0.0, 1e-3)


func test_snap_within_25_px() -> void:
	_chart.set_cursor_px(_dock_px() + Vector2(25, 0))
	assert_eq(StringName(_chart.hovered.get("id", &"")), &"test_dock")
	assert_almost_eq(_chart.cursor_world.distance_to(Vector2(300, 300)), 0.0, 1e-3)
	assert_eq(_chart.hover_name(), "Test Isle dock")


## Ticket 37: snapped to a mark, the info panel says what it is and what it means.
func test_mark_info_lines() -> void:
	_chart.set_cursor_px(_chart.chart.world_to_view(Vector2(-600, 600)))
	assert_eq(_chart.hover_name(), "Red nun 4")
	assert_eq(_chart.info_lines()[0], "Red nun 4")
	assert_eq(
		" ".join(_chart.mark_lines()),
		"Fl R 4s: flashes red every 4 seconds Keep to starboard when returning from sea"
	)
	_chart.set_cursor_px(_dock_px())
	assert_eq(_chart.mark_lines().size(), 0, "a dock has no mark text")


func test_no_snap_at_40_px() -> void:
	_chart.set_cursor_px(_dock_px() + Vector2(40, 0))
	assert_true(_chart.hovered.is_empty())


func test_stick_releases_snap() -> void:
	_chart.set_cursor_px(_dock_px() + Vector2(10, 0))
	assert_false(_chart.hovered.is_empty())
	_chart.stick_move(Vector2(1, 0), 20.0 / FullChart.CURSOR_SPEED)  # 20 px: 30 from the dock
	assert_false(_chart.hovered.is_empty(), "still snapped within 36 px")
	_chart.stick_move(Vector2(1, 0), 10.0 / FullChart.CURSOR_SPEED)  # 40 px
	assert_true(_chart.hovered.is_empty(), "released past 36 px")


func test_select_dock_and_clear() -> void:
	_chart.set_cursor_px(_dock_px() + Vector2(5, 5))
	_chart.select()
	assert_eq(_ap.destination_kind, &"dock")
	assert_eq(_ap.destination_id, &"test_dock")
	assert_almost_eq(_ap.destination.distance_to(Vector2(330, 300)), 0.0, 1e-3, "approach point")
	_chart.select()
	assert_eq(_ap.destination_kind, &"", "A on the current destination clears it")


func test_select_free_point() -> void:
	var q: Vector2 = _chart.chart.world_to_view(Vector2(600, 450))
	_chart.set_cursor_px(q)
	_chart.select()
	assert_eq(_ap.destination_kind, &"point")
	assert_almost_eq(_ap.destination.distance_to(Vector2(600, 450)), 0.0, 1e-3)


func test_land_refused() -> void:
	_chart.chart.center = Vector2(-125, -125)
	var q: Vector2 = _chart.chart.world_to_view(Vector2(-125, -125))
	_chart.set_cursor_px(q)
	_chart.hovered = {}
	_chart.select()
	assert_eq(_ap.destination_kind, &"")
	assert_true(_chart.shaking())


func test_zoom_clamps() -> void:
	for i: int in 40:
		_chart.zoom_at(_chart.cursor_px(), 0.5)
	assert_almost_eq(_chart.chart.m_per_px, 0.375, 1e-6)
	for i: int in 40:
		_chart.zoom_at(_chart.cursor_px(), 2.0)
	var fit: float = maxf(2000.0 / _chart.chart.size.x, 2000.0 / _chart.chart.size.y)
	assert_almost_eq(_chart.chart.m_per_px, fit, 1e-6)
	assert_almost_eq(_chart.region_fit_m_per_px(), fit, 1e-6)


func test_zoom_keeps_cursor_point() -> void:
	var q := Vector2(500, 400)
	_chart.set_cursor_px(q)
	var w: Vector2 = _chart.chart.view_to_world(q)
	_chart.zoom_at(q, 0.5)
	assert_almost_eq(_chart.chart.world_to_view(w).distance_to(q), 0.0, 1e-3)


func test_clock_runs_while_open() -> void:
	assert_true(_chart.is_open)
	assert_false(Clock.paused)
	assert_false(get_tree().paused)
	var t0: float = Clock.game_time
	await wait_frames(3)
	Clock.advance(1.0)
	assert_gt(Clock.game_time, t0)
	assert_true(_chart.is_open)


func test_wind_lines() -> void:
	var saved: Wind = Wind.main
	Wind.main = Wind.new(1, deg_to_rad(90.0), 12.5 * 0.514444, 0.0)
	var a: PackedVector2Array = _chart.wind_lines.arrows(_chart.chart)
	assert_gt(a.size(), 0)
	var len_px: float = a[0].distance_to(a[1])
	assert_almost_eq(len_px, 20.0, 1.5, "12.5 kn -> 20 px")
	assert_lt(a[1].x, a[0].x, "wind from the east blows west")
	Wind.main = saved


func test_objective_pill_text() -> void:
	assert_eq(ObjectivePill.distance_text(3334.0), "1.8 nm")
	assert_eq(ObjectivePill.distance_text(300.0), "300 m")


func test_wheel_forecast_toggles_the_forecast_board() -> void:
	assert_false(_chart.forecast.visible)
	_wheel_choose(&"forecast")
	assert_true(_chart.forecast.visible, "ticket 38: the wheel's Forecast shows the board")
	assert_eq(_chart.forecast.layout, ForecastBoard.Layout.LIST)
	_wheel_choose(&"forecast")
	assert_false(_chart.forecast.visible)


## Ticket 38: Y opens the wheel, A chooses the picked entry.
func _wheel_choose(id: StringName) -> void:
	InputRouter.command.emit(&"chart_tools")
	assert_true(_chart.wheel.visible, "Y opens the tool wheel")
	_chart.wheel.selected = ToolWheel.ENTRIES.find(id)
	InputRouter.command.emit(&"chart_select")
	assert_false(_chart.wheel.visible, "choosing closes the wheel")


func test_wheel_wind_lines_toggle_and_b_backs_out() -> void:
	assert_true(_chart.wind_lines.enabled)
	_wheel_choose(&"wind_lines")
	assert_false(_chart.wind_lines.enabled)
	assert_false(_chart.current_arrows.enabled)
	_wheel_choose(&"dividers")
	assert_true(_chart.tool is DividersTool, "the chosen tool is active")
	InputRouter.command.emit(&"chart_back")
	assert_null(_chart.tool, "B ends the tool")
	assert_true(_chart.is_open, "... and keeps the chart open")
	InputRouter.command.emit(&"chart_tools")
	InputRouter.command.emit(&"chart_back")
	assert_false(_chart.wheel.visible, "B closes the wheel")
	assert_true(_chart.is_open)
	InputRouter.command.emit(&"chart_back")
	assert_false(_chart.is_open, "B with nothing active closes the chart")


func test_wheel_sectors_follow_the_stick() -> void:
	assert_eq(ToolWheel.index_for(Vector2(0, -1)), 0, "up: the first entry")
	assert_eq(ToolWheel.index_for(Vector2(1, 0)), 2, "right: 90 deg (40 deg sectors)")
	assert_eq(ToolWheel.index_for(Vector2(0.2, 0.1)), -1, "a small push picks nothing")
