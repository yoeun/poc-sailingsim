extends QualityScript
## charts (ticket 20): the Calder Islands region, the boat sailing west-south-west (250 deg) on a
## beam reach and passing 300 m west of Port Calder at STILL_S, for the HUD depth chart stills
## (boat-up and north-up). After the stills the render run saves the baked chart base atlas at
## full resolution (base_atlas.png) and a ChartView of the whole region at 20 m/px
## (chart_full.png), and reports the bake time.
## Ticket 21: the destination is Palm Cay's dock from the start (course line, objective pill);
## from CHART_REGION_S the full chart is open at region fit with wind lines, from CHART_ZOOM_S
## zoomed to 1 m/px on Blue Lagoon with the cursor snapped to its anchorage (the region has no
## marks until ticket 66).
## Markers: start, at_still, chart_region, chart_zoom.

const HEADING_DEG: float = 250.0
const LEAD_M: float = 200.0  # sailed before the stills: some track on the chart
const WEST_OF_M: float = 300.0  # from Port Calder's west shore
const STILL_S: float = 75.0
const FULL_M_PER_PX: float = 20.0
const CHART_REGION_S: float = STILL_S + 6.0
const CHART_ZOOM_S: float = STILL_S + 12.0
const END_S: float = STILL_S + 20.0
const ZOOM_M_PER_PX: float = 1.0


func setup(parent: Node) -> void:
	open_water(parent, HEADING_DEG, true)
	set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
	var h: float = deg_to_rad(HEADING_DEG)
	var dir := Vector2(sin(h), -cos(h))
	var at: Vector2 = Vector2(_west_shore_x() - WEST_OF_M, 0.0)
	teleport(at - dir * LEAD_M, h)
	boat.physics.u = 2.5
	helm_on = true
	var ap: Autopilot = boat.autopilot
	ap.set_destination(
		FullChart.dock_target(&"palm_cay_dock", Vector2.ZERO), &"dock", &"palm_cay_dock"
	)
	mark("start")


## x of Port Calder's west shore along z = 0 (the first water west of the island centre).
func _west_shore_x() -> float:
	var isl: IslandData = Seabed.region.island(&"port_calder") if Seabed.region != null else null
	var x: float = isl.position.x if isl != null else 0.0
	while Seabed.depth(Vector2(x, 0.0)) <= 0.0 and x > -4000.0:
		x -= 5.0
	return x


func tick(t: float) -> void:
	if t >= STILL_S and not has_mark("at_still"):
		mark("at_still")
	if t >= CHART_REGION_S:
		_chart_view(t)
	if t >= END_S:
		finish()
	drive()


## The full chart: region fit with wind lines, then 1 m/px on Blue Lagoon's anchorage.
func _chart_view(t: float) -> void:
	var fc: FullChart = world.get("full_chart") as FullChart
	if fc == null:
		return
	fc.open()
	if t < CHART_ZOOM_S:
		mark("chart_region")
		fc.chart.m_per_px = fc.region_fit_m_per_px()
		fc.chart.center = Seabed.rect().get_center()
		fc.hovered = {}
		fc.set_cursor_px(fc.chart.world_to_view(old_layout(Vector2(1500.0, 1200.0))))
		return
	mark("chart_zoom")
	var a: AnchorageData = Seabed.region.anchorage(&"blue_lagoon_inside")
	fc.chart.m_per_px = ZOOM_M_PER_PX
	fc.chart.center = a.position + Vector2(60.0, 40.0)
	fc.hovered = {}
	fc.set_cursor_px(fc.chart.world_to_view(a.position) + Vector2(12.0, 8.0))


func render_extras(host: Node, dir: String) -> Array:
	var out: Array = []
	var bake_ms: float = ChartBaseBaker.last_bake_ms
	if ChartBaseBaker.save_png(dir + "base_atlas.png", host) != "":
		out.append(
			{"name": "base_atlas", "camera": "chart", "checks": "chart_atlas", "bake_ms": bake_ms}
		)
	var vp := SubViewport.new()
	var px: int = roundi(Seabed.rect().size.x / FULL_M_PER_PX)
	vp.size = Vector2i(px, px)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var view := ChartView.new()
	view.size = Vector2(px, px)
	view.m_per_px = FULL_M_PER_PX
	view.center = Seabed.rect().get_center()
	view.physics = boat.physics
	view.track = world.get("track") as TrackRecorder
	vp.add_child(view)
	host.add_child(vp)
	for i: int in 3:
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	img.save_png(dir + "chart_full.png")
	host.remove_child(vp)
	vp.queue_free()
	out.append({"name": "chart_full", "camera": "chart"})
	return out
