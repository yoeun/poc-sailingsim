extends QualityScript
## forecast_board (ticket 40), render scenario: docked at Port Calder's fuel dock (fuel and
## repair listed, so the Services tab is at its fullest) with the trade screen on the Services
## tab (still forecast_trade; three planned blocks are set to cloudy, rain and stormy so every
## kind of card shows, and a hurricane warning is forced for the plan's last step, 24 game hours
## ahead, so the red line shows too); then the trade screen closes, the game clock moves on one
## 3-hour block so the hurricane is on the board, and once the toasts have faded the full chart
## opens with the forecast board on its right side (still forecast_chart). Markers: trade, chart.

const DOCK: StringName = &"port_calder_fuel"
const SET_KINDS: Array[StringName] = [&"cloudy", &"rain", &"stormy"]  # plan steps 1..3
const WAIT_S: float = 8.0

var _seq: DockingSequence
var _ts: TradeScreen
var _step: int = 0
var _t0: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	_seq = world.get("docking")
	_ts = world.get("trade_screen")
	var d: DockData = _seq.dock_by_id(DOCK)
	teleport(DockPath.approach_point(d), 0.0)
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.controls.cmd_lower_main(50.0)
	boat.controls.cmd_furl_all()
	boat.physics.jib_furl = 0.0
	boat.physics.hull_damage = 12.0
	var plan: WeatherPlan = Weather.main.plan
	for i in SET_KINDS.size():
		plan.steps[i + 1]["kind"] = SET_KINDS[i]
	Weather.main.force_hurricane_warning()  # the red line: the fullest Services tab
	_seq.dock_now(d, 0)


func tick(t: float) -> void:
	InputRouter.hide_help()
	match _step:
		0:
			if t >= 4.0:
				_ack_alarm()  # the warning's alarm toast, under the modal (any input hides it)
				_ts.select_tab(_ts.tab_titles().size() - 1)
				mark("trade")
				_t0 = t
				_step = 1
		1:
			if t - _t0 >= WAIT_S:
				_ts.stay()
				var w: Weather = Weather.main
				Clock.game_time = float(w.plan.steps[0]["at_game_time"])
				w.locked = false
				w.tick(0.0)  # the next block starts: the hurricane is now the board's last
				w.locked = true
				_t0 = t
				_step = 2
		2:
			if t - _t0 >= WAIT_S:
				_ack_alarm()  # the button that opens the chart acknowledges the alarm toast
				var fc: FullChart = world.get("full_chart") as FullChart
				fc.open()
				fc.zoom_at(fc.cursor_px(), 0.5)
				fc.toggle_forecast(true)
				mark("chart")
				_t0 = t
				_step = 3
		3:
			if t - _t0 >= WAIT_S:
				finish()
	drive()


func _ack_alarm() -> void:
	var ack := InputEventKey.new()
	ack.pressed = true
	(world.get_node("Hud") as Hud).event_bar.handle_input(ack)
