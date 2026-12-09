class_name EmergBot
extends LessonBot
## Tests only (ticket 64): the base of C13's scenario bots: the C13 checker, and the Systems
## overlay worked through its routed commands (open, D-pad up / down to a row, left / right /
## A, close), one command a tick, as a player on the pad.

var _sys_done: Dictionary = {}


func c13() -> SkillChecker:
	return checker


func cval(name: StringName) -> Variant:
	return checker.get(name)


func overlay() -> SystemsOverlay:
	return world.get(&"systems_overlay") as SystemsOverlay


func systems() -> BoatSystems:
	return world.get(&"boat_systems") as BoatSystems


## Works the Systems overlay once per `key`: selects row `id` and sends `action`
## ("systems_left", "systems_right" or "systems_accept"), then closes it. True once done.
func systems_op(key: String, id: StringName, action: String) -> bool:
	if _sys_done.has(key):
		return true
	if not queue_empty():
		return false
	var o: SystemsOverlay = overlay()
	if not o.is_open:
		if _sys_done.has(key + "_sent"):
			_sys_done[key] = true
			return true
		cmd("systems_overlay")
		return false
	if _sys_done.has(key + "_sent"):
		cmd("systems_close")
		return false
	var want: int = _row_index(o, id)
	if o.selected < want:
		cmd("systems_down")
	elif o.selected > want:
		cmd("systems_up")
	else:
		cmd(action)
		_sys_done[key + "_sent"] = true
	return false


static func _row_index(o: SystemsOverlay, id: StringName) -> int:
	var rows: Array[Dictionary] = o.rows()
	for i: int in rows.size():
		if rows[i]["kind"] == &"row" and rows[i]["id"] == id:
			return i
	return -1
