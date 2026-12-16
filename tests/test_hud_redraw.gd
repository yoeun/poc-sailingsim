extends GutTest
## Issue #117: a HUD box draws itself again only when what it shows changed, and the round depth
## chart at most 20 times a second.

const BOXES: Array[StringName] = [
	&"speed",
	&"heel",
	&"main",
	&"reef",
	&"jib",
	&"rose",
	&"caption",
	&"compass",
	&"mode_chip",
	&"engine",
	&"clock",
]


class FakeBoat:
	extends Node
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var autopilot: Autopilot


var _hud: Hud
var _boat: FakeBoat
var _draws: Dictionary = {}  # box name -> draws since _reset()
var _clock: Dictionary
var _saved: String


func before_each() -> void:
	_clock = Clock.to_dict()
	_saved = Settings.cfg.encode_to_text()
	Settings.path = "user://test_hud_redraw.cfg"
	_boat = FakeBoat.new()
	var p := BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_boat.physics = p
	_boat.controls = BoatControls.new()
	_boat.controls.physics = p
	_boat.motor = Motor.new()
	_boat.motor.physics = p
	_boat.anchor = Anchor.new()
	_boat.anchor.physics = p
	_boat.autopilot = Autopilot.new()
	for n: Node in [_boat.controls, _boat.motor, _boat.anchor, _boat.autopilot]:
		n.process_mode = Node.PROCESS_MODE_DISABLED
		_boat.add_child(n)
	_boat.autopilot.setup(p, _boat.controls, _boat.motor, _boat.anchor)
	_boat.physics.heading = 1.0
	add_child_autofree(_boat)
	_hud = (load("res://ui/hud/hud.tscn") as PackedScene).instantiate() as Hud
	_hud.screen_override = Vector2(1280, 800)
	_hud.boat = _boat
	add_child_autofree(_hud)
	for n: StringName in BOXES:
		_box(n).draw.connect(func() -> void: _draws[n] = int(_draws.get(n, 0)) + 1)
	await wait_process_frames(4)
	_draws.clear()


func after_each() -> void:
	Clock.from_dict(_clock)
	DirAccess.remove_absolute(Settings.path)
	Settings.path = Settings.PATH
	Settings.cfg = ConfigFile.new()
	Settings.cfg.parse(_saved)


func _box(n: StringName) -> HudBox:
	return (_hud.get(&"_boxes") as Dictionary)[n]


func test_an_unchanged_hud_is_not_drawn_again() -> void:
	await wait_process_frames(5)
	assert_eq(_draws, {}, "nothing changed, nothing drawn")


func test_a_change_redraws_the_boxes_that_show_it() -> void:
	_boat.physics.heel = deg_to_rad(12.0)
	await wait_process_frames(3)
	assert_eq(_draws.get(&"heel", 0), 1, "drawn once for one change")
	assert_false(_draws.has(&"speed"))
	_boat.physics.heel = deg_to_rad(12.04)
	await wait_process_frames(3)
	assert_eq(_draws.get(&"heel", 0), 1, "too small to see")
	_boat.physics.heading = 1.2
	await wait_process_frames(3)
	assert_true(_draws.has(&"compass"))
	assert_true(_draws.has(&"rose"))
	assert_false(_draws.has(&"reef"))


func test_each_converted_box_follows_its_values() -> void:
	_boat.physics.sog = 3.0
	_boat.physics.main_sheet = 0.7
	_boat.physics.jib_sheet = 0.2
	_boat.controls.reef = 1
	_boat.motor.throttle = 0.5
	_boat.motor.state = Motor.State.RUNNING
	Clock.game_time += 120.0
	await wait_process_frames(3)
	for n: StringName in [&"speed", &"main", &"jib", &"reef", &"engine", &"clock"]:
		assert_true(_draws.has(n), "%s drawn after its value changed" % n)


func test_text_scale_settings_and_language_redraw_at_once() -> void:
	Settings.changed.emit("accessibility", "colour_blind_marks", true)
	await wait_process_frames(2)
	for n: StringName in BOXES:
		assert_true(_draws.has(n), "%s after a settings change" % n)
	_draws.clear()
	_hud.set_text_scale(1.25)
	await wait_process_frames(2)
	assert_true(_draws.has(&"speed"), "text scale")
	_draws.clear()
	_hud.propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)
	await wait_process_frames(2)
	for n: StringName in [&"speed", &"heel", &"mode_chip"]:
		assert_true(_draws.has(n), "%s after a language change" % n)


func test_the_depth_chart_redraws_20_times_a_second() -> void:
	var v := ChartView.new()
	add_child_autofree(v)
	v.set_process(false)
	v.redraw_hz = 20.0
	var n: Array[int] = [0]
	v.redrawn.connect(func() -> void: n[0] += 1)
	v._process(1.0)
	n[0] = 0
	for i: int in 60:
		v._process(1.0 / 60.0)
	assert_between(n[0], 18, 20, "one second at 60 fps")
	v._process(0.001)
	n[0] = 0
	v.m_per_px *= 1.5
	v._process(0.001)
	assert_eq(n[0], 1, "a new zoom is drawn at once")
	v._process(0.001)
	assert_eq(n[0], 1)
	v.redraw_hz = 0.0
	v._process(0.001)
	v._process(0.001)
	assert_eq(n[0], 3, "the full chart: every frame")


func test_the_depth_chart_shows_an_alarm_at_once() -> void:
	var d: DepthChart = _hud.depth_chart
	assert_eq(d.chart.redraw_hz, 20.0)
	d.set_process(false)
	d.chart.set_process(false)
	d.alarm = ShallowAlarm.new()
	d.chart.refresh()
	var n: Array[int] = [0]
	d.chart.redrawn.connect(func() -> void: n[0] += 1)
	d.update_view(0.001)
	assert_eq(n[0], 0)
	d.alarm.under_keel_active = true
	d.update_view(0.001)
	assert_eq(n[0], 1)
	d.update_view(0.001)
	assert_eq(n[0], 1)
