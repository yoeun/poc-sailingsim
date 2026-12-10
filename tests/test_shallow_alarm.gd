extends GutTest
## Issue #52: the shallow-water alarms fire once, re-arm after 3 s clear, and stay silent at
## anchor.

var _p: BoatPhysics
var _a: ShallowAlarm
var _msgs: Array[String] = []
var _had_setting: bool = false
var _saved_setting: Variant


func before_each() -> void:
	_had_setting = Settings.cfg.has_section_key("hud", "shallow_alarm_m")
	_saved_setting = Settings.cfg.get_value("hud", "shallow_alarm_m", 3.0)
	Settings.cfg.set_value("hud", "shallow_alarm_m", 3.0)
	_p = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_p.pos = Vector2.ZERO
	_p.heading = 0.0  # north, -z
	_a = ShallowAlarm.new()
	_msgs.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Seabed.depth_override = Callable()
	if _had_setting:
		Settings.cfg.set_value("hud", "shallow_alarm_m", _saved_setting)
	else:
		Settings.cfg.erase_section_key("hud", "shallow_alarm_m")


func _on_message(text: String, _kind: StringName) -> void:
	_msgs.append(text)


func _ticks(n: int) -> void:
	for i: int in n:
		_a.tick(_p)


## A 3.5 m shelf from 100 m north of the origin, 20 m elsewhere.
func _shelf() -> void:
	Seabed.depth_override = func(p: Vector2) -> float: return 3.5 if p.y < -100.0 else 20.0


func test_ahead_fires_once_and_rearms() -> void:
	_shelf()
	_ticks(1)  # one tick = 0.25 s
	assert_true(_a.ahead_active)
	assert_eq(_msgs, [tr("SHALLOW_AHEAD")] as Array[String], "fires within 0.25 s")
	_ticks(20)
	assert_eq(_msgs.size(), 1, "does not fire again while still true")
	# turn away: 2.75 s clear is not enough to re-arm
	_p.heading = PI
	_ticks(11)
	assert_false(_a.ahead_active)
	_p.heading = 0.0
	_ticks(1)
	assert_eq(_msgs.size(), 1, "not re-armed after 2.75 s")
	_p.heading = PI
	_ticks(12)  # 3 s clear
	_p.heading = 0.0
	_ticks(1)
	assert_eq(_msgs.size(), 2, "re-armed 3 s after turning away")
	assert_false(_a.under_keel_active)


func test_ahead_follows_course_over_ground() -> void:
	_shelf()
	_p.heading = PI  # bow south, but drifting north at 1 m/s
	_p.u = -1.0
	_ticks(1)
	assert_true(_a.ahead_active)


func test_under_keel_threshold() -> void:
	var draft: float = _p.cfg.draft_m
	Seabed.depth_override = func(_q: Vector2) -> float: return 2.9 + draft
	_ticks(1)
	assert_almost_eq(_a.depth_m, 2.9, 1e-4)
	assert_true(_a.under_keel_active)
	assert_eq(_msgs, [tr("SHALLOW_UNDER_KEEL") % 2.9] as Array[String])
	var b := ShallowAlarm.new()
	Seabed.depth_override = func(_q: Vector2) -> float: return 3.1 + draft
	b.tick(_p)
	assert_false(b.under_keel_active)
	assert_eq(_msgs.size(), 1)


func test_silent_at_anchor() -> void:
	var anchor := Anchor.new()
	anchor.physics = _p
	add_child_autofree(anchor)
	anchor.state = Anchor.State.SET
	_a.anchor = anchor
	var draft: float = _p.cfg.draft_m
	Seabed.depth_override = func(_q: Vector2) -> float: return 1.0 + draft
	_ticks(8)
	assert_false(_a.under_keel_active)
	assert_false(_a.ahead_active)
	assert_eq(_msgs.size(), 0)
	_a.docked = true
	anchor.state = Anchor.State.UP
	_ticks(2)
	assert_eq(_msgs.size(), 0, "silent while docked")
	_a.docked = false
	_ticks(1)
	assert_eq(_msgs.size(), 2, "both fire once neither applies")
