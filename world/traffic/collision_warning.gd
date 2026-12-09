class_name CollisionWarning
extends RefCounted
## The player's collision warning (ticket 36, spec section 25 and I16): an AI boat with a CPA
## under warn_cpa_m within warn_tcpa_s puts an amber message under the compass tape, "Collision
## course: sailboat 30° to starboard, 1.8 min", followed by the role from Colregs.describe
## ("Give way: power-driven vessel on your starboard bow" / "Stand on: hold your course and
## speed"); re-shown every warn_repeat_s while it lasts. Passage mode stops on it (ticket 55).

var cfg: TrafficConfig
var active: bool = false
var other_id: StringName = &""
## (own, other) -> Colregs.Role: Traffic.locked_role (the encounter's role); default Colregs.role.
var role_fn: Callable = Colregs.role
var role: Colregs.Role = Colregs.Role.NONE
var text: String = ""  # "Collision course: ..."
var role_text: String = ""
var cpa_m: float = INF
var tcpa_s: float = INF
var shown: int = 0  # times the message was sent (tests)

var _since: float = INF


func _init(c: TrafficConfig) -> void:
	cfg = c


## own: the player's vessel dict ({} when there is none, e.g. docked); others: AI vessels.
func tick(dt: float, own: Dictionary, others: Array[Dictionary]) -> void:
	_since += dt
	var best: Dictionary = {}
	var best_c := Vector2(INF, INF)
	if not own.is_empty():
		for o: Dictionary in others:
			var c: Vector2 = Colregs.cpa(own["pos"], own["vel"], o["pos"], o["vel"])
			if c.x < cfg.warn_cpa_m and c.y >= 0.0 and c.y <= cfg.warn_tcpa_s and c.y < best_c.y:
				best = o
				best_c = c
	if best.is_empty():
		active = false
		other_id = &""
		text = ""
		role_text = ""
		return
	var id := StringName(str(best.get("id", "")))
	if not active or id != other_id:
		_since = INF  # a new warning shows at once
	active = true
	other_id = id
	cpa_m = best_c.x
	tcpa_s = best_c.y
	role = role_fn.call(own, best)
	text = course_text(own, best, best_c.y)
	role_text = Colregs.describe(own, best, role)
	if _since >= cfg.warn_repeat_s:
		_since = 0.0
		shown += 1
		if role_text != "":
			Events.message.emit(role_text, &"warning")
		Events.message.emit(text, &"warning")  # newest on top: the collision line above the role


## "Collision course: sailboat 30° to starboard, 1.8 min".
static func course_text(own: Dictionary, other: Dictionary, tcpa_s: float) -> String:
	var rel: float = Colregs.rel_bearing_deg(own["pos"], float(own["heading"]), other["pos"])
	var off: float = rel if rel <= 180.0 else rel - 360.0
	var kind: String = Colregs.kind_text(other)
	var mins: float = tcpa_s / 60.0
	if absf(off) < 2.5:
		return TranslationServer.translate("TRAFFIC_COLLISION_COURSE_AHEAD") % [kind, mins]
	var side: String = TranslationServer.translate(
		"TRAFFIC_TO_STBD" if off > 0.0 else "TRAFFIC_TO_PORT"
	)
	return (
		TranslationServer.translate("TRAFFIC_COLLISION_COURSE")
		% [kind, roundi(absf(off)), side, mins]
	)
