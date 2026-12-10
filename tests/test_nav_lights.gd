extends GutTest
## Ticket 30: the boat's navigation lights, their arcs, modes and on/off rules.

var _saved_game_time: float = 0.0
var _boat: Node3D
var _motor: Motor
var _anchor: Anchor
var _lights: NavLights


func before_each() -> void:
	_saved_game_time = Clock.game_time
	_set_hour(21.0)
	_boat = Node3D.new()  # heading north: forward is -Z, as the boat's own frame
	add_child_autofree(_boat)
	_motor = Motor.new()
	_boat.add_child(_motor)
	_anchor = Anchor.new()
	_boat.add_child(_anchor)
	_lights = NavLights.new()
	_lights.motor = _motor
	_lights.anchor = _anchor
	_boat.add_child(_lights)


func after_each() -> void:
	Clock.game_time = _saved_game_time


func _set_hour(h: float) -> void:
	Clock.game_time = h * 3600.0


## World direction from the boat at this compass bearing (0 north, clockwise).
func _dir(bearing_deg: float) -> Vector3:
	var b: float = deg_to_rad(bearing_deg)
	return Vector3(sin(b), 0.0, -cos(b))


func _weather(kind: StringName) -> void:
	var w := Weather.new()
	add_child_autofree(w)
	w.set_kind_now(kind)


func test_night_at_21() -> void:
	assert_lt(SunCalc.elevation_deg(Clock.game_time), 0.0, "21:00 is after sunset")
	assert_true(_lights.lights_on())
	assert_eq(_lights.current_mode(), NavLights.Mode.SAILING)


func test_sailing_arcs() -> void:
	assert_eq(_lights.visible_from(_dir(180.0)), [&"stern"] as Array[StringName], "astern")
	assert_eq(_lights.visible_from(_dir(0.0)), [&"port", &"starboard"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(270.0)), [&"port"] as Array[StringName], "port beam")
	assert_eq(_lights.visible_from(_dir(90.0)), [&"starboard"] as Array[StringName])
	# 30 deg abaft the port beam: past the sidelight (ends 22.5 abaft), inside the stern arc.
	assert_eq(_lights.visible_from(_dir(270.0 - 30.0)), [&"stern"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(270.0 - 23.0)), [&"stern"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(270.0 - 22.0)), [&"port"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(90.0 + 23.0)), [&"stern"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(90.0 + 22.0)), [&"starboard"] as Array[StringName])


func test_arcs_turn_with_the_boat() -> void:
	_boat.rotation.y = -PI * 0.5  # heading east (Godot yaw is counter-clockwise)
	assert_eq(_lights.visible_from(_dir(270.0)), [&"stern"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(0.0)), [&"port"] as Array[StringName])
	assert_eq(_lights.visible_from(_dir(180.0)), [&"starboard"] as Array[StringName])


func test_motoring_adds_steaming_ahead_and_abeam() -> void:
	_motor.state = Motor.State.RUNNING
	assert_eq(_lights.current_mode(), NavLights.Mode.MOTORING)
	assert_true(&"steaming" in _lights.visible_from(_dir(0.0)), "ahead")
	assert_true(&"steaming" in _lights.visible_from(_dir(90.0)), "starboard beam")
	assert_true(&"steaming" in _lights.visible_from(_dir(270.0)), "port beam")
	assert_eq(_lights.visible_from(_dir(180.0)), [&"stern"] as Array[StringName], "astern")


func test_anchored_only_anchor_light_all_round() -> void:
	_anchor.state = Anchor.State.SET
	_motor.state = Motor.State.RUNNING
	assert_eq(_lights.current_mode(), NavLights.Mode.ANCHORED)
	for b in range(0, 360, 15):
		assert_eq(_lights.visible_from(_dir(float(b))), [&"anchor"] as Array[StringName])


func test_dropping_with_rode_out_is_anchored() -> void:
	_anchor.state = Anchor.State.DROPPING
	assert_eq(_lights.current_mode(), NavLights.Mode.SAILING, "no rode out yet")
	_anchor.rode_out = 3.0
	assert_eq(_lights.current_mode(), NavLights.Mode.ANCHORED)


func test_moored_is_anchored() -> void:
	_lights.moored = true
	assert_eq(_lights.current_mode(), NavLights.Mode.ANCHORED)


func test_noon_sunny_off() -> void:
	_set_hour(12.0)
	_weather(&"sunny")
	assert_false(_lights.lights_on())
	assert_eq(_lights.current_mode(), NavLights.Mode.OFF)
	assert_eq(_lights.visible_from(_dir(0.0)), [] as Array[StringName])


func test_noon_stormy_on() -> void:
	_set_hour(12.0)
	_weather(&"stormy")
	assert_true(_lights.lights_on())
	assert_eq(_lights.visible_from(_dir(180.0)), [&"stern"] as Array[StringName])


func test_docked_off() -> void:
	Events.docked.emit(&"test_dock")
	assert_false(_lights.lights_on())
	Events.cast_off.emit()
	assert_true(_lights.lights_on())


func test_lamps_lit_follow_mode() -> void:
	_lights.refresh()
	assert_true(_lights.lamp(&"port").lit)
	assert_true(_lights.lamp(&"stern").lit)
	assert_false(_lights.lamp(&"steaming").lit)
	assert_false(_lights.lamp(&"anchor").lit)
	_anchor.state = Anchor.State.SET
	_lights.refresh()
	assert_false(_lights.lamp(&"port").lit)
	assert_true(_lights.lamp(&"anchor").lit)
	_set_hour(12.0)
	_weather(&"sunny")
	_lights.refresh()
	assert_false(_lights.lamp(&"anchor").lit)


func test_colours_and_mounts() -> void:
	assert_eq(_lights.lamp(&"port").color, Color("#ff2a1a"))
	assert_eq(_lights.lamp(&"starboard").color, Color("#2aff4a"))
	assert_eq(_lights.lamp(&"stern").color, Color("#fff4d6"))
	assert_lt(_lights.lamp(&"port").position.x, 0.0, "red to port")
	assert_gt(_lights.lamp(&"starboard").position.x, 0.0)
	assert_gt(_lights.lamp(&"stern").position.z, 4.0, "stern light aft")
	assert_almost_eq(_lights.lamp(&"steaming").position.y, 7.0, 0.01)
	assert_gt(
		_lights.lamp(&"anchor").position.y, BoatTypes.default_type().mast_top_y, "at the masthead"
	)


func test_omni_only_on_high_preset() -> void:
	var had: bool = Settings.cfg.has_section_key("graphics", "preset")
	var saved: Variant = Settings.get_value("graphics", "preset", "")
	Settings.cfg.set_value("graphics", "preset", "high")
	var hi := NavLights.new()
	add_child_autofree(hi)
	assert_true(hi.lamp(&"port").has_omni())
	Settings.cfg.set_value("graphics", "preset", "low")
	var lo := NavLights.new()
	add_child_autofree(lo)
	assert_false(lo.lamp(&"port").has_omni())
	if not had:
		Settings.cfg.erase_section_key("graphics", "preset")
	else:
		Settings.cfg.set_value("graphics", "preset", saved)
