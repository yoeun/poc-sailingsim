extends GutTest
## Issue #76: first-time hints show once each at their trigger, one at a time, never again after
## a restart (Settings persisted), and not at all with hints off or in Learn mode.

const DT: float = 0.1

var _cfg_text: String
var _hints: Hints
var _ap: Autopilot
var _p: BoatPhysics
var _chart: bool = false
var _trade: bool = false
var _near: bool = false
var _steer: float = 0.0
var _wind: Wind


func before_all() -> void:
	_cfg_text = Settings.cfg.encode_to_text()


func after_all() -> void:
	Settings.cfg.clear()
	Settings.cfg.parse(_cfg_text)
	Settings.cfg.save(Settings.PATH)


func before_each() -> void:
	_wind = Wind.main
	Game.mode = &"cruise"
	Settings.cfg.set_value(Hints.SETTINGS_SECTION, Hints.SETTINGS_KEY, true)
	for id: StringName in Hints.IDS:
		Settings.cfg.set_value(Hints.SECTION, String(id), false)
	_chart = false
	_trade = false
	_near = false
	_steer = 0.0
	_hints = _make()


func after_each() -> void:
	Game.mode = &"cruise"
	Wind.main = _wind


func _make() -> Hints:
	_ap = Autopilot.new()
	add_child_autofree(_ap)
	_p = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	# A well-trimmed boat on a reach by default: nothing triggers by itself.
	_p.main_aoa = deg_to_rad(Hints.BEST_AOA_DEG)
	_p.jib_aoa = deg_to_rad(Hints.BEST_AOA_DEG)
	_p.twa = deg_to_rad(90.0)
	_p.jib_furl = 1.0
	_ap.physics = _p
	_ap.enabled = true
	var h := Hints.new()
	h.physics = _p
	h.autopilot = _ap
	h.chart_open = func() -> bool: return _chart
	h.trade_open = func() -> bool: return _trade
	h.near_dock = func() -> bool: return _near
	h.steer_source = func() -> float: return _steer
	add_child_autofree(h)
	return h


func _run(s: float) -> void:
	var n: int = roundi(s / DT)
	for i: int in n:
		_hints.tick(DT)


## Reads the settings file back as a restarted game would.
func _seen_on_disk(id: StringName) -> bool:
	var c := ConfigFile.new()
	c.load(Settings.PATH)
	return bool(c.get_value(Hints.SECTION, String(id), false))


func test_chart_hint_after_30_s_once_and_done_when_the_chart_opens() -> void:
	_run(29.0)
	assert_eq(_hints.current, &"")
	_run(1.5)
	assert_eq(_hints.current, &"chart")
	assert_true(Hints.seen(&"chart"))
	assert_true(_seen_on_disk(&"chart"), "persisted")
	_chart = true
	_run(DT)
	assert_eq(_hints.current, &"", "done when the chart opens")
	# A restart: a new Hints never shows it again.
	_hints.free()
	_hints = _make()
	_run(40.0)
	assert_eq(_hints.current, &"")
	assert_true(_hints.queue.is_empty())


func test_card_stays_12_s() -> void:
	_trade = true
	_run(DT)
	assert_eq(_hints.current, &"trade")
	_trade = false
	_run(Hints.SHOW_S - 1.0)
	assert_eq(_hints.current, &"trade")
	_run(1.5)
	assert_eq(_hints.current, &"")


func test_queue_shows_one_at_a_time() -> void:
	_near = true
	_trade = true
	_run(DT)
	assert_eq(_hints.current, &"dock")
	assert_eq(_hints.queue, [&"trade"] as Array[StringName])
	assert_false(Hints.seen(&"trade"), "recorded when its card appears")
	_near = false
	_trade = false
	_run(Hints.SHOW_S + DT)
	assert_eq(_hints.current, &"trade")
	assert_true(Hints.seen(&"trade"))
	_run(Hints.SHOW_S + DT)
	assert_eq(_hints.current, &"")


func test_steer_hint_when_auto_sail_goes_off_and_done_after_10_s_steering() -> void:
	_run(1.0)
	_ap.enabled = false
	_run(DT)
	assert_eq(_hints.current, &"steer")
	_steer = 0.5
	_run(9.0)
	assert_eq(_hints.current, &"steer")
	_run(1.2)
	assert_eq(_hints.current, &"", "done after 10 s of steering")


func test_trim_hint_after_5_s_off_trim_by_hand() -> void:
	_ap.enabled = false
	_run(DT)
	_hints.current = &""  # the steer card that came with it
	_hints.queue.clear()
	_p.main_aoa = deg_to_rad(Hints.BEST_AOA_DEG + 20.0)
	_run(4.8)
	assert_ne(_hints.current, &"trim")
	_run(0.4)
	assert_eq(_hints.current, &"trim")
	_p.main_aoa = deg_to_rad(Hints.BEST_AOA_DEG + 2.0)
	_run(5.2)
	assert_eq(_hints.current, &"", "done when both sails are within 5 degrees for 5 s")


func test_tack_hint_close_hauled_30_s_with_an_upwind_destination() -> void:
	Wind.main = Wind.new(1, 0.0, 6.0, 0.0)  # from north
	Settings.cfg.set_value(Hints.SECTION, "chart", true)  # its 30 s card would come first
	_ap.enabled = false
	_run(DT)
	_hints.current = &""
	_hints.queue.clear()
	_p.pos = Vector2.ZERO
	_p.twa = deg_to_rad(45.0)
	_ap.destination_kind = &"point"
	_ap.destination = Vector2(0.0, -2000.0)  # due north: upwind
	_run(29.0)
	assert_ne(_hints.current, &"tack")
	_run(1.5)
	assert_eq(_hints.current, &"tack")
	Events.tacked.emit()
	_run(DT)
	assert_eq(_hints.current, &"", "done on the first tack")


func test_hints_off_in_settings_show_nothing() -> void:
	Settings.cfg.set_value(Hints.SETTINGS_SECTION, Hints.SETTINGS_KEY, false)
	_trade = true
	_near = true
	_run(40.0)
	assert_eq(_hints.current, &"")
	assert_false(Hints.seen(&"chart"))


func test_learn_mode_shows_nothing() -> void:
	Game.mode = &"learn"
	_trade = true
	_run(40.0)
	assert_eq(_hints.current, &"")
	assert_false(Hints.seen(&"trade"))


func test_reset_all_shows_them_again() -> void:
	_trade = true
	_run(DT)
	assert_true(Hints.seen(&"trade"))
	Hints.reset_all()
	for id: StringName in Hints.IDS:
		assert_false(Hints.seen(id))


func test_card_draws_in_the_hud_slot() -> void:
	var card := (load("res://ui/hud/hint_card.tscn") as PackedScene).instantiate() as HintCard
	add_child_autofree(card)
	_hints.card = card
	_trade = true
	_run(DT)
	assert_true(card.visible)
	assert_eq(card.text, Hints.fill_text(tr("HINT_TRADE")))
	assert_eq(card.size.x, HintCard.W)
