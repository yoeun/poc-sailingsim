class_name LearnCommandWheelScript
extends LearnLessonScript
## learn_command_wheel / learn_horn_page (ticket 59): T1 sailing in first person (the good run),
## and from OPEN_S the crew command wheel held open: the main page with Hard alee highlighted, or
## the horn page with "One prolonged, two short" highlighted. Marker: wheel.

const OPEN_S: float = 8.0

var horn_page: bool = false


func tick(t: float) -> void:
	super.tick(t)
	if t < OPEN_S:
		return
	var w: CommandWheel = world.get("command_wheel") as CommandWheel
	if w == null:
		return
	if not w.open:
		if horn_page:
			w.give(&"horn")
		else:
			w.call(&"_open", &"main", true)
	w.set(&"_mouse", true)  # the highlight stays where it is put (as by the mouse)
	# Hard alee; on the horn page: one prolonged, two short (the third wedge since ticket 62)
	w.highlighted = CrewCommands.HORN_IDS.find(&"one_prolonged_two_short") if horn_page else 1
	w.queue_redraw()
	if not has_mark("wheel"):
		mark("wheel")
