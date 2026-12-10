extends QualityScript
## chart_plot (ticket 38), render scenario: the Calder Islands region, the boat on a reach south
## of Mount Ashby. Through the full chart's tools (as the player would: the tool wheel's Fix,
## cursor on a landmark, A to take each bearing, A to draw its line) it takes a two-bearing fix
## on Mount Ashby's summit and Isla Verde's red nun, starts a DR track from it (DR tool, A), then
## sails on (a broad reach south-south-west) for DR_RUN_S so the track has two 5-minute
## ticks. The still is the full chart at 5 m/px over the plot with the DR tool's panel at the
## bottom. Markers: fix, chart_plot.

const ISLAND: StringName = &"mount_ashby"
const SECOND: StringName = &"isla_verde_red_nun_1"
## The two landmarks' lines cross at about 60 deg here (layout 1; old_layout() maps it: a free
## point scales with both landmarks, so the angle is kept).
const START := Vector2(-1150.0, -2000.0)
const COURSE_DEG: float = 200.0  # true: a broad reach south-south-west, clear of Turtle Reef
const GOAL_M: float = 2200.0  # ticket 100: short of Coral Bay, now 1.4 km closer
const START_SPEED_MPS: float = 2.5
const FIX_AT_S: float = 20.0
const DR_RUN_S: float = 670.0  # two DR ticks and a bit
const CHART_M_PER_PX: float = 5.0
const CHART_HOLD_S: float = 6.0
const MIN_DEPTH_M: float = 4.0

var _step: int = 0
var _t0: float = 0.0
var _fc: FullChart


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var start: Vector2 = old_layout(START)
	var goal: Vector2 = start + PlotLayer.dir_true(COURSE_DEG) * GOAL_M
	if min_depth(start, goal) < MIN_DEPTH_M:
		push_warning("chart_plot: the reach is only %.1f m deep" % min_depth(start, goal))
	teleport(start, deg_to_rad(COURSE_DEG))
	boat.physics.u = START_SPEED_MPS
	boat.autopilot.toggle()
	boat.autopilot.set_destination(goal, &"point", &"chart_plot")
	_fc = world.get("full_chart") as FullChart


func tick(t: float) -> void:
	InputRouter.hide_help()
	match _step:
		0:
			if t >= FIX_AT_S:
				_take_fix()
				_t0 = t
				_step = 1
		1:
			if t - _t0 >= DR_RUN_S:
				_t0 = t
				_step = 2
		2:
			_chart_view()
			if t - _t0 >= CHART_HOLD_S:
				finish()


## The fix and the DR track, through the chart's tool wheel and tools.
func _take_fix() -> void:
	_fc.open()
	_choose(&"fix")
	_on_landmark(_summit())
	_fc.press_a()  # take
	_fc.press_a()  # draw the line of position
	_on_landmark(MarkInfo.find(SECOND).position)
	_fc.press_a()
	_fc.press_a()
	if _fc.plot.fixes.is_empty():
		push_warning("chart_plot: no fix (%s)" % _fc.tool.status)
	else:
		mark("fix")
	_choose(&"wind_lines")  # off: the pencil work reads on a clean chart
	_choose(&"dr")
	_fc.press_a()  # the DR tool stays active: its panel shows in the still


func _choose(id: StringName) -> void:
	_fc.open_wheel()
	_fc.wheel.selected = ToolWheel.ENTRIES.find(id)
	_fc.press_a()


func _summit() -> Vector2:
	for e: Dictionary in FullChart.peaks():
		if StringName(e["id"]) == ISLAND:
			return e["p"]
	return Seabed.region.island(ISLAND).position


func _on_landmark(p: Vector2) -> void:
	_fc.chart.m_per_px = 8.0
	_fc.chart.center = (p + boat.physics.pos) * 0.5
	_fc.chart.refresh()
	_fc.hovered = {}
	_fc.set_cursor_px(_fc.chart.world_to_view(p))
	if _fc.landmark().is_empty():
		push_warning("chart_plot: no landmark at %s" % p)


func _chart_view() -> void:
	if not _fc.is_open:
		_fc.open()
	if _fc.tool == null:
		_fc.set_tool(DrTool.new())
	mark("chart_plot")
	_fc.chart.m_per_px = CHART_M_PER_PX
	var f: Vector2 = _fc.plot.fixes[0]["p"] if not _fc.plot.fixes.is_empty() else boat.physics.pos
	# the fix right of centre (990, 330 px): the summit above it, Isla Verde's nun to its left,
	# the DR track down between the tool panel and the tide table
	_fc.chart.center = f + Vector2(-350.0, 70.0) * CHART_M_PER_PX
	_fc.hovered = {}
	_fc.set_cursor_px(_fc.chart.world_to_view(f + Vector2(-1000.0, 500.0)))
