extends QualityScript
## chart_wind (#120), render scenario: the varied wind's streaks on the full chart. The boat lies
## in open water south-east of Mount Ashby; the chart opens over the whole Calder Islands region in
## Sunny, then at 3 m per pixel over Mount Ashby (still Sunny), then the whole region in Partly
## cloudy and in Stormy. Each view holds VIEW_S, so every still is taken after 5 s of streaks in
## its weather (the stills settle 5 s). Markers: sunny, ashby, partly_cloudy, stormy.

const ISLAND: StringName = &"mount_ashby"
const START := Vector2(1200.0, 1200.0)  # open water south-east of Mount Ashby
const VIEW_S: float = 8.0
const QUIET_S: float = 10.0  # the sails come down first, and their HUD toasts clear
const ASHBY_M_PER_PX: float = 3.0
## [marker, weather kind, over Mount Ashby]
const VIEWS: Array = [
	["sunny", &"sunny", false],
	["ashby", &"sunny", true],
	["partly_cloudy", &"partly_cloudy", false],
	["stormy", &"stormy", false],
]

var _view: int = -1
var _t0: float = 0.0
var _fc: FullChart


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	teleport(START, deg_to_rad(sc.wind_from_deg))
	boat.controls.cmd_lower_main(50.0)  # sails down: she lies still, no luffing pills
	boat.controls.cmd_furl_all()
	_fc = world.get("full_chart") as FullChart


func tick(t: float) -> void:
	InputRouter.hide_help()
	if t < QUIET_S:
		return
	if _view < 0 or t - _t0 >= VIEW_S:
		_view += 1
		_t0 = t
		if _view >= VIEWS.size():
			finish()
			return
		_show(VIEWS[_view])
	_hold_view(VIEWS[_view])


func _show(v: Array) -> void:
	var wx: Weather = world.get("weather") as Weather
	if wx.target == null or wx.target.id != StringName(v[1]):
		wx.set_kind_now(StringName(v[1]), sc.wind_from_deg)
		var flow: IslandFlow = world.get("island_flow")
		if flow != null:
			flow.skip_ahead()
	_fc.open()
	_fc.wind_lines.enabled = true
	mark(String(v[0]))


## The view, set again every step (the chart would otherwise follow the cursor or the boat).
func _hold_view(v: Array) -> void:
	if bool(v[2]):
		var c: Vector2 = Seabed.region.island(ISLAND).position
		_fc.chart.m_per_px = ASHBY_M_PER_PX
		_fc.chart.center = c + Vector2(-300.0, 0.0)  # the upwind side, the island and its lee
	else:
		_fc.chart.m_per_px = _fc.region_fit_m_per_px()
		_fc.chart.center = Seabed.rect().get_center()
	_fc.hovered = {}
	_fc.set_cursor_px(_fc.chart.size * 0.5 + Vector2(0.0, 300.0))
