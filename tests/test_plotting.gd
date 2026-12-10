extends GutTest
## Ticket 38: chart plotting. Lines of position and fixes (with and without the hand-bearing
## compass error), dead reckoning, dividers, the 30 degree rule, save and load of the plot, the
## tool wheel driving the tools in the full chart, and the logbook rule (FixChecker).

const W: int = 80
const PX: float = 25.0  # a 2 x 2 km synthetic region centred on the origin
const FULL_CHART := preload("res://ui/chart/full_chart.tscn")
const TEST_PROGRESS := "user://test_learn/plotting_learn.json"
const NM: float = 1852.0
const KN: float = 0.514444

var _chart: FullChart
var _p: BoatPhysics
var _ap: Autopilot
var _err_saved: float
var _progress_saved: String
var _mode_saved: StringName


func before_all() -> void:
	_err_saved = BearingTool.error_max_deg
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS


func before_each() -> void:
	BearingTool.error_max_deg = _err_saved
	_mode_saved = Game.mode
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	InputRouter.reset()


func after_each() -> void:
	BearingTool.error_max_deg = _err_saved
	Game.mode = _mode_saved
	if is_instance_valid(_chart):
		_chart.close()
	InputRouter.reset()
	Seabed.unload()
	ChartData.clear_cache()


func after_all() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()


## Two bearings from boat on landmarks a and b, crossed.
func _fix(boat: Vector2, a: Vector2, b: Vector2, pl: PlotLayer) -> Vector2:
	var ba: Dictionary = BearingTool.take(boat, a, pl)
	var bb: Dictionary = BearingTool.take(boat, b, pl)
	return FixTool.crossing(ba, bb)


func test_lops_without_error_cross_at_the_boat() -> void:
	Seabed.unload()
	BearingTool.error_max_deg = 0.0
	var pl := PlotLayer.new()
	var boat := Vector2(120.0, -40.0)
	var p: Vector2 = _fix(boat, boat + Vector2(0, -NM), boat + Vector2(NM, 0), pl)
	assert_lt(p.distance_to(boat), 1.0, "two exact LOPs cross at the boat")
	var lop: PackedVector2Array = PlotLayer.lop_points(boat + Vector2(0, -NM), 12.0)
	assert_almost_eq(lop[0].distance_to(lop[1]), 3.0 * NM, 0.01, "an LOP is 3 nm long")
	assert_lt(
		(
			PlotLayer
			. intersect(lop[0], (lop[1] - lop[0]).normalized(), boat, Vector2.RIGHT)
			. distance_to(boat)
		),
		0.01
	)


func test_compass_error_fix_within_100_m() -> void:
	var pl := PlotLayer.new()
	var boat := Vector2.ZERO
	var worst: float = 0.0
	var readings: Dictionary = {}
	for i: int in 60:
		var p: Vector2 = _fix(boat, Vector2(0, -NM), Vector2(NM, 0), pl)
		worst = maxf(worst, p.distance_to(boat))
		readings[BearingTool.take(boat, Vector2(0, -NM), pl)["bearing_m"]] = true
	assert_lt(worst, 100.0, "±2 deg on marks 1 nm away, 90 deg apart: worst about 91 m")
	assert_gt(worst, 5.0, "the compass error shows")
	assert_gt(readings.size(), 2, "the error varies from bearing to bearing")
	for r: Variant in readings:
		assert_lte(
			absf(angle_difference(deg_to_rad(float(r)), deg_to_rad(12.0))), deg_to_rad(2.0001)
		)


func test_dr_six_knots_for_ten_minutes() -> void:
	var pl := PlotLayer.new()
	var t0: float = 1000.0
	var f: Dictionary = pl.add_fix(Vector2(50, 50), t0, 12.0 * 3600.0, Vector2(50, 50))
	pl.start_dr(f, 90.0, 6.0)
	var truth: Vector2 = (
		Vector2(50, 50) + PlotLayer.dir_true(90.0 + NavUtil.variation_deg()) * 6.0 * KN * 600.0
	)
	var dr: Vector2 = pl.dr_position(t0 + 600.0)
	var run: float = 6.0 * KN * 600.0
	assert_lt(dr.distance_to(truth), run * 0.01, "within 1% of the run")
	assert_eq(pl.dr_ticks(t0 + 600.0).size(), 2, "a tick every 5 minutes")
	assert_eq(pl.dr_ticks(t0 + 299.0).size(), 0)


func test_dr_tool_reads_heading_and_stw_rounded() -> void:
	var fc: FullChart = _open_chart()
	_p.heading = deg_to_rad(PlotLayer.true_from_magnetic(90.2))
	_p.stw = 6.04 * KN
	fc.set_tool(DrTool.new())
	_press()
	assert_true(fc.plot.dr_track.is_empty(), "no fix: no DR")
	assert_ne(fc.tool.status, "", "the tool asks for a fix")
	fc.plot.add_fix(Vector2.ZERO, Clock.sim_time, Clock.game_time, Vector2.ZERO)
	_press()
	assert_eq(float(fc.plot.dr_track["course_deg_m"]), 90.0)
	assert_almost_eq(float(fc.plot.dr_track["speed_kn"]), 6.0, 1e-6)


func test_dividers_one_nautical_mile() -> void:
	assert_eq(PlotLayer.nm_text(1852.0), "1.00 nm")
	assert_true(DividersTool.measure(Vector2.ZERO, Vector2(1852.0, 0.0)).begins_with("1.00 nm"))
	var fc: FullChart = _open_chart()
	fc.set_tool(DividersTool.new())
	var d: DividersTool = fc.tool as DividersTool
	fc.set_cursor_px(fc.chart.world_to_view(Vector2(-700, 300)))
	_press()
	fc.set_cursor_px(fc.chart.world_to_view(Vector2(-700, 300) + Vector2(0, -463.0)))
	_press()
	assert_true(d.lines()[0].begins_with("0.25 nm"), d.lines()[0])
	_press()
	assert_eq(d.p2, Vector2.INF, "the third A starts again")


func test_plotter_turns_and_draws_a_course() -> void:
	var fc: FullChart = _open_chart()
	fc.set_tool(PlotterTool.new())
	var t: PlotterTool = fc.tool as PlotterTool
	_press()
	t.bearing_m = 10.0
	t.turn(1.0, 1.0)
	assert_eq(t.shown_deg(), 40, "30 deg a second at full stick")
	t.fine(1)
	t.fine(-1)
	t.fine(-1)
	assert_eq(t.shown_deg(), 39, "bumpers: 1 deg a press")
	_press()
	assert_eq(fc.plot.lines.size(), 1)
	assert_eq(fc.plot.lines[0]["kind"], &"course")
	assert_eq(String(fc.plot.lines[0]["label"]), "039°M")


func test_fix_in_the_chart_ticks_the_logbook() -> void:
	Game.mode = &"cruise"
	BearingTool.error_max_deg = 0.0
	var fc: FullChart = _open_chart()
	var chk := FixChecker.new()
	chk.setup(null, {}, &"logbook")
	var forward := func(fp: Vector2, tp: Vector2) -> void:
		chk.on_event(&"fix_plotted", {"fix_p": fp, "true_p": tp})
	Events.fix_plotted.connect(forward)
	InputRouter.command.emit(&"chart_tools")
	fc.wheel.selected = ToolWheel.ENTRIES.find(&"fix")
	InputRouter.command.emit(&"chart_select")
	assert_true(fc.tool is FixTool)
	_on_mark(Vector2(0, -800))
	_press()  # take
	_press()  # draw the LOP
	_on_mark(Vector2(800, 0))
	_press()
	_press()
	Events.fix_plotted.disconnect(forward)
	assert_eq(fc.plot.lines.size(), 2, "two lines of position")
	assert_eq(fc.plot.fixes.size(), 1, "a fix")
	assert_lt((fc.plot.fixes[0]["p"] as Vector2).distance_to(_p.pos), 1.0)
	assert_true(String(fc.plot.fixes[0]["label"]).begins_with("Fix "))
	assert_eq(chk.result, SkillChecker.Result.PASSED)
	assert_true(LearnProgress.is_ticked(&"fix"), "logbook: chart plotting")


func test_landmarks_too_close_in_bearing_warn_and_give_no_fix() -> void:
	var fc: FullChart = _open_chart()
	fc.set_tool(FixTool.new())
	_on_mark(Vector2(0, -800))
	_press()
	_press()
	_on_mark(Vector2(250, -800))  # 17 deg from the first
	_press()
	assert_eq(fc.tool.status, tr("PLOT_FURTHER_APART"))
	assert_true((fc.tool as FixTool).pending.is_empty(), "the bearing is dropped")
	_press()
	assert_eq(fc.plot.fixes.size(), 0, "no fix")


func test_checker_needs_the_fix_within_100_m() -> void:
	var chk := FixChecker.new()
	chk.setup(null, {}, &"logbook")
	chk.on_fix(Vector2(150, 0), Vector2.ZERO)
	assert_eq(chk.result, SkillChecker.Result.RUNNING)
	assert_false(LearnProgress.is_ticked(&"fix"))
	chk.on_fix(Vector2(90, 0), Vector2.ZERO)
	assert_eq(chk.result, SkillChecker.Result.PASSED)
	assert_true(LearnProgress.is_ticked(&"fix"))


func test_plot_survives_save_and_load() -> void:
	var pl := PlotLayer.new()
	pl.add_lop(Vector2(10, -900), 47.0, 14.0 * 3600.0 + 20.0 * 60.0)
	pl.add_course(Vector2(5, 5), 90.0)
	var f: Dictionary = pl.add_fix(Vector2(3, 4), 77.0, 15.0 * 3600.0, Vector2(3, 4))
	pl.start_dr(f, 270.0, 5.5)
	pl.bearings_taken = 7
	var text: String = JSON.stringify(pl.to_dict())
	var back := PlotLayer.new()
	back.from_dict(JSON.parse_string(text) as Dictionary)
	assert_eq(back.lines.size(), 2)
	assert_eq(back.lines[0]["kind"], &"lop")
	assert_eq(String(back.lines[0]["label"]), "047°M 14:20")
	assert_almost_eq((back.lines[1]["b"] as Vector2).distance_to(pl.lines[1]["b"]), 0.0, 1e-3)
	assert_eq(back.fixes.size(), 1)
	assert_eq(back.fixes[0]["p"], Vector2(3, 4))
	assert_eq(String(back.fixes[0]["label"]), "Fix 15:00")
	assert_eq(back.dr_position(200.0), pl.dr_position(200.0))
	assert_eq(back.bearings_taken, 7)
	back.clear()
	assert_true(back.is_empty())


func test_peaks_are_landmarks() -> void:
	var r := RegionData.new()
	var isl := IslandData.new()
	isl.id = &"mount_test"
	isl.display_name = "Mount Test"
	isl.type = IslandData.Type.HIGH
	isl.position = Vector2(400, -300)
	isl.radius_m = 300.0
	isl.peak_height_m = 90.0
	r.islands = [isl] as Array[IslandData]
	Seabed.region = r
	var pk: Array[Dictionary] = FullChart.peaks()
	Seabed.region = null
	assert_eq(pk.size(), 1)
	assert_lt(
		(pk[0]["p"] as Vector2).distance_to(isl.position), 300.0, "the summit is on the island"
	)
	assert_almost_eq(float(pk[0]["height"]), 90.0, 0.01)


# --- the full chart over a synthetic region ---


func _open_chart() -> FullChart:
	ChartData.clear_cache()
	var r := RegionData.new()
	r.size_m = Vector2(W, W) * PX
	r.px_m = PX
	var marks: Array[MarkData] = []
	for e: Array in [
		[&"n1", Vector2(0, -800)], [&"e1", Vector2(800, 0)], [&"n2", Vector2(250, -800)]
	]:
		var m := MarkData.new()
		m.id = e[0]
		m.kind = MarkData.Kind.SAFE_WATER
		m.position = e[1]
		marks.append(m)
	r.marks = marks
	var depth := PackedByteArray()
	var bottom := PackedByteArray()
	for y: int in W:
		for x: int in W:
			var cm: int = roundi((10.0 + Seabed.DEPTH_OFFSET_M) * 100.0)
			depth.append_array(PackedByteArray([cm >> 8, cm & 0xff]))
			bottom.append(Seabed.CODE_SAND)
	Seabed.set_maps(r, W, W, depth, bottom, 1, 1, PackedByteArray([255]))
	_p = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_p.pos = Vector2.ZERO
	_ap = Autopilot.new()
	_ap.physics = _p
	add_child_autofree(_ap)
	_chart = FULL_CHART.instantiate() as FullChart
	_chart.physics = _p
	_chart.autopilot = _ap
	add_child_autofree(_chart)
	_chart.open()
	return _chart


func _on_mark(p: Vector2) -> void:
	_chart.hovered = {}
	_chart.set_cursor_px(_chart.chart.world_to_view(p))
	assert_false(_chart.landmark().is_empty(), "snapped to the mark at %s" % p)


func _press() -> void:
	InputRouter.command.emit(&"chart_select")
