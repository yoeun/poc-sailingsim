class_name AutoIce
extends RefCounted
## Auto-sail in ice (#18): the warning and the handover. Auto-sail never stops for ice by itself,
## so IceField ticks this (every EVERY_S of sim time while contact ice is on) and it works on the
## Autopilot from outside, as AutoClear (#109), AutoHeavy (#71) and AutoTraffic (#66) do, so
## boat/autopilot.gd does not grow.
##
## The course line runs toward the next waypoint (via.point of the destination), else along the
## heading. The zone is measured along it, on the centre line and 50 m to either side, every
## 25 m (IceZone.first_on_line):
## - the first time the zone is within warn_m: "Ice ahead in %d m" (ICE_AHEAD). The warning
##   re-arms once the zone is more than 2 x warn_m away.
## - the zone within handover_m, the boat inside it, or a contact piece within piece_ahead_m and
##   30 degrees of the bow: auto-sail is switched off (toggle()) with ICE_HANDOVER (an alarm).
##   The sails, the engine and the destination stay as they are.
## - the same conditions when auto-sail has just been switched on (it was not sailing at the last
##   tick, or the docking sequence had the boat): switched off again, with ICE_NO_AUTO.
## Automatic docking is a sequence, not auto-sail: while `paused_by_sequence` (docking, casting off)
## or the anchoring sequence runs, nothing here acts.
## The state (the warning, the tick clock) is saved with the IceField.

const EVERY_S: float = 0.5  # sim seconds between ticks
const HALF_W_M: float = 50.0  # the course line is looked at this far to either side
const CONE_DEG: float = 30.0  # a piece within this angle of the heading counts as ahead

var warned: bool = false  # ICE_AHEAD has been said and the zone has not been left behind since
var _sailing: bool = false  # auto-sail was on at the last tick (and not handed over)
var _since_s: float = 0.0  # sim seconds since the last tick


## Once per IceField step: counts the sim seconds of the inner steps (their dt summed, so any
## grouping of the same steps, the passage factor included, gives the same ticks) and ticks every
## EVERY_S of them.
func step(dt: float, ap: Autopilot, physics: BoatPhysics, field: IceField) -> void:
	_since_s += dt
	if _since_s < EVERY_S - 1e-9:
		return
	_since_s -= EVERY_S
	if _since_s >= EVERY_S:
		_since_s = 0.0  # a step longer than a tick: one tick, not a burst
	tick(ap, physics, field)


## The course direction (unit): toward the point auto-sail is steering at (the next waypoint of a
## channel, else the destination) while there is a destination, else along the heading.
static func course_dir(ap: Autopilot, physics: BoatPhysics) -> Vector2:
	if ap != null and ap.destination_kind != &"":
		var to: Vector2 = ap.via.point(ap.destination) - physics.pos
		if to.length_squared() > 1.0:
			return to.normalized()
	return physics.forward()


func tick(ap: Autopilot, physics: BoatPhysics, field: IceField) -> void:
	if ap == null or physics == null or field == null or not field.contact_on:
		_sailing = false
		return
	if ap.paused_by_sequence or ap.phase == Autopilot.Phase.ANCHORING:
		_sailing = false  # a sequence owns the boat; when it is given back, that is a switch-on
		return
	var cfg: IceConfig = field.config
	var zone: IceZone = field.zone
	var pos: Vector2 = physics.pos
	var d: float = zone.first_on_line(pos, course_dir(ap, physics), 2.0 * cfg.warn_m, HALF_W_M)
	if is_inf(d):
		warned = false  # more than 2 x warn_m of clear water ahead: the warning re-arms
	if ap.enabled:
		var stop: bool = (
			d <= cfg.handover_m or zone.contains(pos) or _piece_ahead(physics, field, cfg)
		)
		if stop:
			var handover: bool = _sailing
			ap.toggle()
			Events.message.emit(
				tr("ICE_HANDOVER") if handover else tr("ICE_NO_AUTO"),
				&"alarm" if handover else &"warning"
			)
			warned = true  # the skipper knows
		elif d <= cfg.warn_m and not warned:
			warned = true
			Events.message.emit(tr("ICE_AHEAD") % roundi(d), &"warning")
	_sailing = ap.enabled


## A contact piece within piece_ahead_m of the boat and within CONE_DEG of its heading. A piece in
## its last seconds (it no longer touches the boat) does not count.
func _piece_ahead(physics: BoatPhysics, field: IceField, cfg: IceConfig) -> bool:
	var pos: Vector2 = physics.pos
	var fwd: Vector2 = physics.forward()
	var limit: float = deg_to_rad(CONE_DEG)
	for p: IcePiece in field.pieces_within(pos, cfg.piece_ahead_m):
		if p.dead or p.fading(cfg.fade_s):
			continue
		var rel: Vector2 = p.pos - pos
		if rel.length_squared() < 1.0 or absf(fwd.angle_to(rel)) <= limit:
			return true
	return false


func to_array() -> PackedFloat64Array:
	return PackedFloat64Array([1.0 if warned else 0.0, 1.0 if _sailing else 0.0, _since_s])


func from_array(a: PackedFloat64Array) -> void:
	if a.size() < 3:
		warned = false
		_sailing = false
		_since_s = 0.0
		return
	warned = a[0] > 0.5
	_sailing = a[1] > 0.5
	_since_s = a[2]
