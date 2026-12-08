class_name AutoHeaveTo
extends RefCounted
## Auto-sail and the helm lock (ticket 34): locking the helm while auto-sail steers hands the
## helm to the player (hand_tasks[&"helm"], HUD "Helm: hand"), so auto-sail stops steering and the
## rudder stays where it was locked. Unlocking does not give it back: only L3 twice does, as for
## every hand task (ticket 08). Kept out of autopilot.gd (at its lint size limit).


## Called once from Autopilot.setup.
static func hook(ap: Autopilot, controls: BoatControls) -> void:
	if controls.helm_lock.has_meta(&"auto_heave_to"):
		return
	controls.helm_lock.set_meta(&"auto_heave_to", true)
	controls.helm_lock.changed.connect(
		func(locked: bool, _angle: float) -> void: on_helm_lock(ap, locked)
	)


static func on_helm_lock(ap: Autopilot, locked: bool) -> void:
	if not locked or not is_instance_valid(ap) or not ap.enabled or not ap.assist_helm:
		return
	ap.hand_tasks[&"helm"] = true
	ap.assist_helm = false
	ap.controls.auto_helm = false
