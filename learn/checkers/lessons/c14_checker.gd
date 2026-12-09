extends LessonChecker
## Lesson C14 Returning to the slip (ticket 64): "Come alongside slip 3" (the CoG within 3 m of
## the named berth's marker, lined up within 20 degrees, under 0.3 kn), then "Secure" (the
## `secured` event at that dock and berth: ticket 58's rule, within 1.0 m, parallel within 10
## degrees, under 0.2 m/s). A secure anywhere else ticks nothing: the hint "That's not your
## slip" (cast off and try again). Fails: the common ones (a hard touch over 0.3 m/s).

const NEAR_M: float = 3.0
const ANGLE_DEG: float = 20.0
const SLOW_KN: float = 0.3

var _berth: String = ""
var _marker: Vector2 = Vector2.INF


func _setup() -> void:
	_berth = str(params.get("berth", "port_calder_visitor#2"))
	add_step("LESSON_C14_STEP_ALONGSIDE", [_berth.get_slice("#", 1).to_int() + 1])
	add_step("LESSON_C14_STEP_SECURE")


func _tick(_dt: float) -> void:
	var p: BoatPhysics = physics()
	if p == null:
		return
	if _marker == Vector2.INF:
		_marker = MarinaLessons.berth_pos(world, _berth)
		var d: DockData = MarinaLessons.dock(world, StringName(_berth.get_slice("#", 0)))
		var i: int = _berth.get_slice("#", 1).to_int()
		if d != null and i < d.berths.size():
			params["berth_heading"] = DockPath.berth_heading(d.berths[i])
	if current_step() != 0:
		return
	var ok_angle: bool = (
		absf(rad_to_deg(angle_difference(p.heading, float(params.get("berth_heading", p.heading)))))
		<= ANGLE_DEG
	)
	if p.pos.distance_to(_marker) <= NEAR_M and ok_angle and sog_kn() < SLOW_KN:
		complete_step(0)


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"secured":
		return
	var want_dock: String = _berth.get_slice("#", 0)
	var want_i: int = _berth.get_slice("#", 1).to_int()
	if String(data.get("id", "")) == want_dock and int(data.get("berth", -1)) == want_i:
		complete_step(0)
		complete_step(1)
	else:
		show_hint("LESSON_C14_HINT_WRONG_SLIP")
