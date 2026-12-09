extends MarinaBot
## C1 Boat checks (ticket 64): open the systems panel, battery to 1, the nav lights, VHF and
## instruments breakers on, VHF to channel 68 and a radio check; close the panel. Fault
## "engine_first" presses the engine start before anything else (battery off).

const SEQ: Array[String] = [
	"systems_overlay",
	"systems_right",  # battery Off -> 1
	"systems_down",
	"systems_right",  # nav lights
	"systems_down",
	"systems_down",
	"systems_down",
	"systems_right",  # VHF
	"systems_down",
	"systems_down",
	"systems_right",  # instruments
	"systems_down",
	"systems_right",  # channel 16 -> 22
	"systems_right",  # -> 68
	"systems_down",
	"systems_accept",  # radio check
]


func faults() -> Dictionary:
	return {&"engine_first": "LESSON_C1_FAIL_BATTERY_OFF"}


func _drive() -> void:
	if fault == &"engine_first":
		press_start()
		return
	if phase == 0:
		for c: String in SEQ:
			cmd(c)
		go(1)
	elif phase == 1 and phase_t > 6.0 and queue_empty():
		cmd("systems_close")
		go(2)
