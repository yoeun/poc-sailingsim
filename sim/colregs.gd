class_name Colregs
extends RefCounted
## The international collision rules for two vessels (#66, COLREGs 9 and 12-18): the
## closest point of approach and who gives way. Pure math, no state.
## A vessel is a Dictionary: { "pos": Vector2 (world x, z), "vel": Vector2 (m/s over ground),
## "heading": float (compass rad), "kind": Kind, "tack": int (-1 port, +1 starboard, 0 power),
## "in_channel": bool } and optionally "length": float (m, default 10) and "wind_from": float
## (compass rad the true wind blows from: decides windward on the same tack; without it the
## windward side is the side the wind comes over).

## FISHING (#11): a vessel engaged in fishing (Rule 18: power-driven and sailing vessels keep out
## of her way; against another fishing vessel Rules 13 to 15 apply).
enum Kind { SAIL, POWER, SHIP_IN_CHANNEL, FISHING }
enum Role { NONE, GIVE_WAY, STAND_ON, BOTH_GIVE_WAY }

const ROLE_CPA_M: float = 150.0  # roles apply only when the CPA is under this ...
const ROLE_TCPA_S: float = 360.0  # ... within this time (6 min)
const ABAFT_DEG: float = 112.5  # 22.5 deg abaft the beam
const HEAD_ON_DEG: float = 6.0
const SMALL_M: float = 20.0  # Rule 9: a vessel under 20 m must not impede a ship in a channel
const DEFAULT_LENGTH_M: float = 10.0


## Closest point of approach of two straight tracks: Vector2(distance m, time s from now).
## A negative time means the closest point is already past (the distance is then the one at
## that past time); equal velocities give (distance now, 0).
static func cpa(p1: Vector2, v1: Vector2, p2: Vector2, v2: Vector2) -> Vector2:
	var dp: Vector2 = p2 - p1
	var dv: Vector2 = v2 - v1
	var dv2: float = dv.length_squared()
	if dv2 < 1e-9:
		return Vector2(dp.length(), 0.0)
	var t: float = -dp.dot(dv) / dv2
	return Vector2((dp + dv * t).length(), t)


## Relative bearing (degrees 0..360, clockwise from the bow) of point q seen from a vessel at
## p heading h.
static func rel_bearing_deg(p: Vector2, h: float, q: Vector2) -> float:
	var d: Vector2 = q - p
	var brg: float = atan2(d.x, -d.y)
	return fposmod(rad_to_deg(brg - h), 360.0)


## own's role toward other (see the class notes). NONE unless the CPA is under ROLE_CPA_M and
## its time between 0 and ROLE_TCPA_S.
static func role(own: Dictionary, other: Dictionary) -> Role:
	var c: Vector2 = cpa(_p(own), _v(own), _p(other), _v(other))
	if c.x >= ROLE_CPA_M or c.y < 0.0 or c.y > ROLE_TCPA_S:
		return Role.NONE
	return rule_role(own, other)


## The rule's answer whatever the CPA (role() gates it).
static func rule_role(own: Dictionary, other: Dictionary) -> Role:
	# Rule 13: overtaking first, whatever the types.
	if _overtaking(own, other):
		return Role.GIVE_WAY
	if _overtaking(other, own):
		return Role.STAND_ON
	var ko: Kind = _kind(own)
	var kt: Kind = _kind(other)
	# Rule 9: a small boat must not impede a ship confined to a channel.
	if kt == Kind.SHIP_IN_CHANNEL and ko != Kind.SHIP_IN_CHANNEL and _len(own) < SMALL_M:
		return Role.GIVE_WAY
	if ko == Kind.SHIP_IN_CHANNEL and kt != Kind.SHIP_IN_CHANNEL and _len(other) < SMALL_M:
		return Role.STAND_ON
	# Rule 18: sail and power-driven vessels keep out of the way of a vessel engaged in fishing.
	if ko == Kind.FISHING and kt != Kind.FISHING:
		return Role.STAND_ON
	if kt == Kind.FISHING and ko != Kind.FISHING:
		return Role.GIVE_WAY
	var po: bool = ko != Kind.SAIL
	var pt: bool = kt != Kind.SAIL
	# Rule 18: power keeps out of the way of sail.
	if po and not pt:
		return Role.GIVE_WAY
	if pt and not po:
		return Role.STAND_ON
	if po:
		return _power_power(own, other)
	return _sail_sail(own, other)


## Rules 14 and 15.
static func _power_power(own: Dictionary, other: Dictionary) -> Role:
	var ro: float = rel_bearing_deg(_p(own), _h(own), _p(other))
	var rt: float = rel_bearing_deg(_p(other), _h(other), _p(own))
	if _ahead(ro) and _ahead(rt):
		return Role.BOTH_GIVE_WAY
	if ro <= ABAFT_DEG:
		return Role.GIVE_WAY  # the other on our starboard side
	if rt <= ABAFT_DEG:
		return Role.STAND_ON
	return Role.NONE


## Rule 12.
static func _sail_sail(own: Dictionary, other: Dictionary) -> Role:
	var to: int = int(own.get("tack", 1))
	var tt: int = int(other.get("tack", 1))
	if to != tt:
		return Role.GIVE_WAY if to < 0 else Role.STAND_ON
	return Role.GIVE_WAY if _windward_of(own, other) else Role.STAND_ON


## True when own is to windward of other (both on the same tack).
static func _windward_of(own: Dictionary, other: Dictionary) -> bool:
	var d: Vector2 = _p(own) - _p(other)
	if other.has("wind_from") or own.has("wind_from"):
		var wf: float = float(own.get("wind_from", other.get("wind_from", 0.0)))
		return d.dot(Vector2(sin(wf), -cos(wf))) > 0.0
	# No wind given: the windward side of `other` is the side its tack names.
	var r: float = rel_bearing_deg(_p(other), _h(other), _p(own))
	var on_starboard: bool = r > 0.0 and r < 180.0
	return on_starboard == (int(other.get("tack", 1)) > 0)


## a comes up on b from more than 22.5 deg abaft b's beam, faster than b.
static func _overtaking(a: Dictionary, b: Dictionary) -> bool:
	var r: float = rel_bearing_deg(_p(b), _h(b), _p(a))
	if r < ABAFT_DEG or r > 360.0 - ABAFT_DEG:
		return false
	return _v(a).length() > _v(b).length()


static func _ahead(rel_deg: float) -> bool:
	return rel_deg <= HEAD_ON_DEG or rel_deg >= 360.0 - HEAD_ON_DEG


## The player's role text: "Give way: sailboat on your starboard bow", "Stand on: hold your
## course and speed", "Head-on: both alter course to starboard"; "" for NONE.
static func describe(own: Dictionary, other: Dictionary, r: Role) -> String:
	match r:
		Role.GIVE_WAY:
			var rel: float = rel_bearing_deg(_p(own), _h(own), _p(other))
			var key: String = "COLREG_GIVE_WAY"
			if _kind(other) == Kind.FISHING and _kind(own) != Kind.FISHING:
				key = "COLREG_GIVE_WAY_FISHING"  # #11: Rule 18 says why
			return TranslationServer.translate(key) % [kind_text(other), side_text(rel)]
		Role.STAND_ON:
			return TranslationServer.translate("COLREG_STAND_ON")
		Role.BOTH_GIVE_WAY:
			return TranslationServer.translate("COLREG_HEAD_ON")
	return ""


## "sailboat", "power-driven vessel", "ship in a channel" or "vessel engaged in fishing" for a
## vessel dict; a vessel with a "name" (#11: the ferry, the fishing boats) is "Name (kind)".
static func kind_text(v: Dictionary) -> String:
	var text: String = TranslationServer.translate("COLREG_KIND_POWER")
	match _kind(v):
		Kind.SAIL:
			text = TranslationServer.translate("COLREG_KIND_SAIL")
		Kind.SHIP_IN_CHANNEL:
			text = TranslationServer.translate("COLREG_KIND_SHIP")
		Kind.FISHING:
			text = TranslationServer.translate("COLREG_KIND_FISHING")
	var nm: String = str(v.get("name", ""))
	if nm != "":
		return TranslationServer.translate("COLREG_NAMED") % [nm, text]
	return text


## "ahead", "starboard bow", "starboard beam", "starboard quarter", "astern" and the port
## ones, for a relative bearing in degrees.
static func side_text(rel_deg: float) -> String:
	var r: float = fposmod(rel_deg, 360.0)
	var key: String = "COLREG_SIDE_AHEAD"
	if r > HEAD_ON_DEG and r < 360.0 - HEAD_ON_DEG:
		var a: float = r if r <= 180.0 else 360.0 - r
		var side: String = "STBD" if r <= 180.0 else "PORT"
		if a > 180.0 - HEAD_ON_DEG:
			key = "COLREG_SIDE_ASTERN"
		elif a < 67.5:
			key = "COLREG_SIDE_BOW_" + side
		elif a <= ABAFT_DEG:
			key = "COLREG_SIDE_BEAM_" + side
		else:
			key = "COLREG_SIDE_QUARTER_" + side
	return TranslationServer.translate(key)


static func _p(v: Dictionary) -> Vector2:
	return v.get("pos", Vector2.ZERO)


static func _v(v: Dictionary) -> Vector2:
	return v.get("vel", Vector2.ZERO)


static func _h(v: Dictionary) -> float:
	return float(v.get("heading", 0.0))


static func _kind(v: Dictionary) -> Kind:
	var k: int = int(v.get("kind", Kind.POWER))
	if k == Kind.SHIP_IN_CHANNEL and not bool(v.get("in_channel", true)):
		return Kind.POWER  # a ship outside its channel is an ordinary power-driven vessel
	return k as Kind


static func _len(v: Dictionary) -> float:
	return float(v.get("length", DEFAULT_LENGTH_M))
