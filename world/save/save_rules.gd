class_name SaveRules
extends RefCounted
## When a Cruise game may be saved (ticket 25, spec section 20). The first rule that fails gives
## the text shown under the greyed Save item; an autosave (53) waits until this returns "".
## Allowed: sailing, motoring, drifting, docked, moored or anchored.


static func can_save(world: Node) -> String:
	if Game.mode == &"learn":
		return _t("SAVE_NO_LESSON")
	var passage: Object = world.get("passage")  # ticket 55
	if passage != null and bool(passage.get("active")):
		return _t("SAVE_NO_PASSAGE")
	var docking: DockingSequence = world.get("docking") as DockingSequence
	if docking != null and docking.is_busy():
		return _t("SAVE_NO_DOCKING")
	var boat: PlayerBoat = world.call("boat")
	var ap: Autopilot = boat.autopilot
	var ap_on: bool = ap != null and ap.enabled
	if ap_on and ap.phase in [Autopilot.Phase.ANCHORING, Autopilot.Phase.RAISE]:
		return _t("SAVE_NO_ANCHORING")
	if boat.anchor != null and boat.anchor.state in [Anchor.State.DROPPING, Anchor.State.RAISING]:
		return _t("SAVE_NO_ANCHORING")
	if boat.controls.is_handling_sails() or (ap_on and ap.phase == Autopilot.Phase.HOIST):
		return _t("SAVE_NO_SAILS")
	var g: Grounding = world.get("grounding") as Grounding
	if g != null and g.state == Grounding.State.GROUNDED:
		return _t("SAVE_NO_AGROUND")
	return ""


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
