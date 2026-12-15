extends QualityScript
## boatyard (#9), render scenario: docked at Port Calder's visitor slips with the trade screen open
## on the Boatyard tab. The first still shows the boat list (the Day sailer 26 row focused, its
## turntable preview and particulars), the second the Repaint mode with a new hull and sail
## colour chosen (live preview, the price on the button). Markers: boats, repaint.

const DOCK: StringName = &"port_calder_visitor"

var _seq: DockingSequence
var _ts: TradeScreen
var _tab: BoatyardTab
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
	Economy.main.money = 56300.0
	boat.apply_livery(LiveryPalette.main().preset(1, "Calder Wind"))
	_seq.dock_now(d, 0)


func tick(t: float) -> void:
	InputRouter.hide_help()
	match _step:
		0:
			if t >= 4.0:
				var titles: Array[String] = _ts.tab_titles()
				_ts.select_tab(titles.find(tr("TRADE_TAB_BOATYARD")))
				_tab = _ts.find_child("BoatyardTab", true, false) as BoatyardTab
				_tab.preview.spin = false
				_tab.preview.yaw = 0.7
				(_tab.type_buttons[&"daysailer26"] as Button).grab_focus()
				mark("boats")
				_t0 = t
				_step = 1
		1:
			if t - _t0 >= 8.0:
				_tab.set_mode(BoatyardTab.Mode.REPAINT)
				_tab.cycle_slot(&"hull", 1)
				_tab.cycle_slot(&"sail_cloth", 1)
				(_tab.slot_buttons[&"hull"] as Button).grab_focus()
				mark("repaint")
				_t0 = t
				_step = 2
		2:
			if t - _t0 >= 8.0:
				finish()
	drive()
