extends GutTest

const KN: float = 0.514444
const HUD_SCENE := preload("res://ui/hud/hud.tscn")
const SIZE := Vector2(1280.0, 800.0)
const STATES: Array[StringName] = [
	&"sailing", &"main_down", &"jib_furled", &"engine", &"anchor", &"auto", &"everything"
]


class StubBoat:
	extends Node
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var autopilot: Autopilot


var _boat: StubBoat
var _hud: Hud
var _mode_saved: StringName


func before_each() -> void:
	_mode_saved = Game.mode
	Game.mode = &"cruise"
	Seabed.depth_override = func(_p: Vector2) -> float: return 7.0
	_boat = StubBoat.new()
	var p := BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_boat.physics = p
	_boat.controls = BoatControls.new()
	_boat.controls.physics = p
	_boat.motor = Motor.new()
	_boat.motor.physics = p
	_boat.anchor = Anchor.new()
	_boat.anchor.physics = p
	_boat.autopilot = Autopilot.new()
	_boat.add_child(_boat.controls)
	_boat.add_child(_boat.motor)
	_boat.add_child(_boat.anchor)
	_boat.add_child(_boat.autopilot)
	_boat.autopilot.setup(p, _boat.controls, _boat.motor, _boat.anchor)
	add_child_autofree(_boat)
	p.sog = 3.0
	p.tws = 12.6 * KN
	p.aws = 16.9 * KN
	p.twa = deg_to_rad(45.0)
	p.awa = deg_to_rad(30.0)
	p.heel = deg_to_rad(-14.0)
	p.main_sheet = 0.2
	p.jib_sheet = 0.25
	_hud = HUD_SCENE.instantiate() as Hud
	_hud.boat = _boat
	_hud.screen_override = SIZE
	add_child_autofree(_hud)


func after_each() -> void:
	Game.mode = _mode_saved
	Seabed.depth_override = Callable()


func _set_state(s: StringName) -> void:
	var c: BoatControls = _boat.controls
	var p: BoatPhysics = _boat.physics
	if s in [&"main_down", &"engine", &"everything"]:
		c.main_state = BoatControls.MainState.DOWN
		c.main_hoist = 0.0
		p.main_hoist = 0.0
	if s in [&"jib_furled", &"engine", &"everything"]:
		p.jib_furl = 0.0
	if s in [&"engine", &"everything"]:
		_boat.motor.state = Motor.State.RUNNING
		_boat.motor.throttle = 0.66
	if s in [&"anchor", &"everything"]:
		_boat.anchor.state = Anchor.State.SET
		_boat.anchor.rode_out = 32.0
		_boat.anchor.hint = "MSG_MOTOR_ASTERN_SET"
	if s in [&"auto", &"everything"]:
		_boat.autopilot.enabled = true
		_boat.autopilot.status_text = "Beating, starboard tack"
		_boat.autopilot.set_destination(p.pos + Vector2(500.0, -800.0), &"point")


func _check_layout(state: StringName, scale: float) -> void:
	_set_state(state)
	_hud.set_text_scale(scale)
	var names: Array[StringName] = _hud.visible_boxes()
	var tag: String = "%s @ %.2f" % [state, scale]
	var screen := Rect2(Vector2.ZERO, SIZE)
	for i in names.size():
		var a: Rect2 = _hud.box_rect(names[i])
		assert_true(screen.encloses(a), "%s: %s on screen %s" % [tag, names[i], a])
		if not Hud.may_enter_middle(names[i]):
			assert_false(
				a.intersects(HudStyle.MIDDLE),
				"%s: %s clear of the middle third %s" % [tag, names[i], a]
			)
		for j in range(i + 1, names.size()):
			var b: Rect2 = _hud.box_rect(names[j])
			assert_false(
				a.intersects(b), "%s: %s %s overlaps %s %s" % [tag, names[i], a, names[j], b]
			)


func test_layout_all_states_text_100() -> void:
	for s: StringName in STATES:
		before_each_reset()
		_check_layout(s, 1.0)


func test_layout_all_states_text_150() -> void:
	for s: StringName in STATES:
		before_each_reset()
		_check_layout(s, 1.5)


func test_layout_text_125_merges_reef() -> void:
	_check_layout(&"anchor", 1.25)
	assert_false(_hud.box_rect(&"reef").has_area(), "reef merges into main above 100%")


## Back to the sailing state between states inside one test.
func before_each_reset() -> void:
	var c: BoatControls = _boat.controls
	var p: BoatPhysics = _boat.physics
	c.main_state = BoatControls.MainState.UP
	c.main_hoist = 1.0
	p.main_hoist = 1.0
	p.jib_furl = 1.0
	_boat.motor.state = Motor.State.OFF
	_boat.motor.throttle = 0.0
	_boat.anchor.state = Anchor.State.UP
	_boat.anchor.hint = ""
	_boat.autopilot.enabled = false
	_boat.autopilot.clear_destination()


func test_expected_boxes_per_state() -> void:
	_hud.set_text_scale(1.0)
	assert_true(_hud.box_rect(&"reef").has_area())
	assert_false(_hud.box_rect(&"anchor").has_area())
	_set_state(&"main_down")
	_hud.set_text_scale(1.0)
	assert_true(_hud.main_box.collapsed, "main pill")
	assert_false(_hud.box_rect(&"reef").has_area(), "reef hidden with the main down")
	_set_state(&"everything")
	_hud.set_text_scale(1.0)
	assert_true(_hud.jib_box.collapsed, "jib pill")
	assert_true(_hud.box_rect(&"anchor").has_area())
	assert_true(_hud.engine_pill.running)
	assert_eq(_hud.caption.caption, "Motoring · sails down")
	assert_string_starts_with(_hud.mode_chip.plain_text(), "CRUISE · AUTO · ")


func test_format_heel() -> void:
	assert_eq(HeelBox.format_heel(deg_to_rad(-14.0)), "14° P")
	assert_eq(HeelBox.format_heel(deg_to_rad(14.0)), "14° S")
	assert_eq(HeelBox.format_heel(0.0), "0°")


func test_format_sog() -> void:
	assert_eq(SpeedBox.format_kn(3.004), "5.8")
	assert_eq(SpeedBox.format_kn(-0.01), "0.0")


func test_caption() -> void:
	assert_eq(WindRose.caption_text(deg_to_rad(50.0), false), "Close hauled · stbd tack")
	assert_eq(WindRose.caption_text(deg_to_rad(-120.0), false), "Broad reach · port tack")
	assert_eq(WindRose.caption_text(deg_to_rad(170.0), false), "Running · stbd tack")
	assert_eq(WindRose.caption_text(0.3, true), "Motoring · sails down")


func test_vmg_without_destination() -> void:
	assert_eq(SpeedBox.format_vmg(2.0, false), "—")
	_hud.set_text_scale(1.0)
	assert_eq(_hud.speed_box.vmg_text, "—")


func test_trim_band() -> void:
	var b: Vector2 = SailDialBox.trim_band(deg_to_rad(60.0), false)
	assert_almost_eq(b.x, (60.0 - 25.0) / 85.0, 1e-4)
	assert_almost_eq(b.y, (60.0 - 13.0) / 85.0, 1e-4)
	var j: Vector2 = SailDialBox.trim_band(deg_to_rad(-30.0), true)
	assert_almost_eq(j.x, 2.0 / 57.0, 1e-4)
	assert_almost_eq(j.y, 14.0 / 57.0, 1e-4)


func test_engine_labels() -> void:
	assert_eq(EnginePill.throttle_label(0.66), "Ahead 66%")
	assert_eq(EnginePill.throttle_label(0.0), "Neutral")
	assert_eq(EnginePill.throttle_label(-0.5), "Astern 50%")
	assert_eq(EnginePill.info_label(2250.0, 74.2), "2,250 rpm · 74 L")


func test_hold_ring_targets() -> void:
	_hud.set_text_scale(1.0)
	InputRouter.hold_progress.emit(&"main_hoist_drop", 0.5)
	assert_true(_hud.hold_ring.visible)
	assert_true(
		_hud.box_rect(&"main").encloses(Rect2(_hud.hold_ring.position, _hud.hold_ring.size))
	)
	InputRouter.hold_progress.emit(&"anchor_hold", 0.5)
	assert_eq(_hud.hold_ring.target, &"speed", "anchor hold rings the speed box with the anchor up")
	InputRouter.hold_progress.emit(&"anchor_hold", 1.0)
	assert_false(_hud.hold_ring.visible)


func test_learn_hides_trim_bands() -> void:
	Game.mode = &"learn"
	_hud.set_text_scale(1.0)
	assert_true(is_nan(_hud.main_box.band.x))
	assert_string_starts_with(_hud.mode_chip.plain_text(), "LEARN · ")
