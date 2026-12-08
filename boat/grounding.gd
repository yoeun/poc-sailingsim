class_name Grounding
extends RefCounted
## Running aground (ticket 19): three contact samples on the boat's centreline (keel, bow,
## rudder) against Seabed.depth + the local wave height, Coulomb holding friction through
## BoatPhysics.friction_limits, the AFLOAT/GROUNDED state, impact damage, restitution on coral
## and rock and the hard land wall through BoatPhysics.velocity_filters, and the messages.
## Runs inside physics.step (once per sub-step); World creates it with the boat and keeps it.

signal state_changed(state: State)

enum State { AFLOAT, GROUNDED }

const CONFIG_PATH := "res://data/grounding_config.tres"
const SEVERITY_MPS: float = 3.0  # Events.grounded severity = impact speed / this (spec M18)
const SETTLE_S: float = 1.0  # contact at any speed for this long grounds the boat (falling tide)
const GRAD_STEP_M: float = 2.5  # central differences of Seabed.depth for the up-slope normal
const GRAD_MIN: float = 1e-4
const LAND_PUSH_MAX_M: float = 0.5  # the land wall moves the boat out by at most this per sub-step
const LAND_PUSH_STEP_M: float = 0.05
const WAVE_MARGIN_M: float = 0.5  # samples further than the highest crest + this skip Waves.height
const BOTTOM_KEYS: Dictionary = {
	Seabed.Bottom.SAND: "BOTTOM_SAND",
	Seabed.Bottom.MUD: "BOTTOM_MUD",
	Seabed.Bottom.CORAL: "BOTTOM_CORAL",
	Seabed.Bottom.ROCK: "BOTTOM_ROCK",
	Seabed.Bottom.WEED: "BOTTOM_WEED",
	Seabed.Bottom.LAND: "BOTTOM_LAND",
}

var config: GroundingConfig
var state: State = State.AFLOAT
var in_contact: bool = false  # any sample in contact this sub-step
var penetration: float = 0.0  # deepest sample's penetration, metres (0 when afloat)
var bottom_kind: Seabed.Bottom = Seabed.Bottom.SAND  # bottom under the deepest sample
var grounded_time: float = 0.0  # sim seconds since entering GROUNDED (ticket 56: tow offer)
## What the last first contact hit (LAND for land): read by the grounding sound (ticket 26).
var contact_kind: Seabed.Bottom = Seabed.Bottom.SAND

var _physics: BoatPhysics
var _deep_p: Vector2 = Vector2.ZERO  # world position of the deepest sample in contact
var _on_land: bool = false  # in contact with land this sub-step (the hard wall applies)
var _contact_t: float = 0.0  # seconds of contact while AFLOAT
var _free_t: float = 0.0  # seconds without contact while GROUNDED
var _impact_pending: bool = false  # restitution of a hard first contact, applied in the filter
var _limits_fn: Callable
var _filter_fn: Callable
var _sim_t: float = 0.0  # sim seconds this Grounding has stepped (sum of sub-steps)
var _last_shake_t: float = -INF  # _sim_t of the last grounding camera shake


func _init(physics: BoatPhysics, cfg: GroundingConfig) -> void:
	_physics = physics
	config = cfg if cfg != null else GroundingConfig.new()
	_limits_fn = _limits
	_filter_fn = _filter
	physics.friction_limits.append(_limits_fn)
	physics.velocity_filters.append(_filter_fn)


## Removes the hooks from the physics (a test that wants the boat without grounding again).
func detach() -> void:
	_physics.friction_limits.erase(_limits_fn)
	_physics.velocity_filters.erase(_filter_fn)


## The three samples now: [{ name, p, draft_eff, depth, pen }], depth = water over the bottom
## including the wave height (a sample out of reach of any crest skips the wave lookup).
func samples() -> Array[Dictionary]:
	var bp: BoatPhysics = _physics
	var f: Vector2 = bp.forward()
	var c: float = cos(bp.heel)
	var crest: float = _crest_bound()
	var out: Array[Dictionary] = []
	var defs: Array = [
		[&"keel", config.keel_x, config.keel_draft],
		[&"bow", config.bow_x, config.bow_draft],
		[&"rudder", config.rudder_x, config.rudder_draft],
	]
	for d: Array in defs:
		var p: Vector2 = bp.pos + float(d[1]) * f
		var draft_eff: float = float(d[2]) * c
		var water: float = Seabed.depth(p)
		if water - draft_eff < crest:
			water += Waves.height(p) - Waves.tide_m  # the waves only: depth() has the tide
		out.append(
			{"name": d[0], "p": p, "draft_eff": draft_eff, "depth": water, "pen": draft_eff - water}
		)
	return out


## Back to AFLOAT with no contact (ticket 56: the tow lifts the boat off).
func reset() -> void:
	var was: State = state
	state = State.AFLOAT
	in_contact = false
	penetration = 0.0
	grounded_time = 0.0
	_on_land = false
	_contact_t = 0.0
	_free_t = 0.0
	_impact_pending = false
	if was != state:
		state_changed.emit(state)


## Ticket 25: the contact state (SaveGame also keeps the private timers exactly).
func to_dict() -> Dictionary:
	return {
		"state": State.keys()[state],
		"grounded_time": grounded_time,
		"penetration": penetration,
		"in_contact": in_contact,
		"bottom_kind": Seabed.Bottom.keys()[bottom_kind],
		"contact_kind": Seabed.Bottom.keys()[contact_kind],
	}


func from_dict(d: Dictionary) -> void:
	state = SaveVars.enum_index(State.keys(), d.get("state", "AFLOAT")) as State
	grounded_time = float(d.get("grounded_time", 0.0))
	penetration = float(d.get("penetration", 0.0))
	in_contact = bool(d.get("in_contact", false))
	var bottoms: Array = Seabed.Bottom.keys()
	bottom_kind = SaveVars.enum_index(bottoms, d.get("bottom_kind", "SAND")) as Seabed.Bottom
	contact_kind = SaveVars.enum_index(bottoms, d.get("contact_kind", "SAND")) as Seabed.Bottom
	state_changed.emit(state)


func is_grounded() -> bool:
	return state == State.GROUNDED


## Highest the water can stand above still water: the sum of the wave amplitudes (or the
## significant height for a spectral sea), plus a margin.
static func _crest_bound() -> float:
	var a: float = 0.0
	for w: Vector4 in Waves.components_now():
		a += absf(w.z)
	return maxf(a, Waves.significant_height()) + WAVE_MARGIN_M


static func _is_hard(b: Seabed.Bottom) -> bool:
	return b == Seabed.Bottom.CORAL or b == Seabed.Bottom.ROCK or b == Seabed.Bottom.LAND


# --- hooks ---


## BoatPhysics.friction_limits: samples, state and the holding friction for this sub-step.
func _limits(h: float) -> Vector2:
	if in_contact and _on_land:
		_push_off_land()
	_measure()
	_update_state(h)
	if not in_contact:
		return Vector2.ZERO
	var k: float = config.hold_soft_n_per_m
	if _on_land or _is_hard(bottom_kind):
		k = config.hold_hard_n_per_m
	var f_max: float = k * penetration
	return Vector2(f_max, f_max * config.yaw_lever_m)


## BoatPhysics.velocity_filters: restitution on a hard first contact, the land wall.
func _filter(vel: Vector2, _h: float) -> Vector2:
	if not _impact_pending and not (in_contact and _on_land):
		return vel
	var keep: float = 0.0 if _on_land else config.restitution_hard
	_impact_pending = false
	var n: Vector2 = _up_slope(_deep_p, vel)
	var vn: float = vel.dot(n)
	if vn > 0.0:
		vel -= (1.0 - keep) * vn * n
	return vel


# --- internals ---


func _measure() -> void:
	in_contact = false
	penetration = 0.0
	_on_land = false
	var deepest: Dictionary = {}
	for s: Dictionary in samples():
		var pen: float = s["pen"]
		if pen > 0.0 and pen > penetration:
			penetration = pen
			deepest = s
	if deepest.is_empty():
		return
	in_contact = true
	_deep_p = deepest["p"]
	bottom_kind = Seabed.bottom(_deep_p)
	var keel_p: Vector2 = _physics.pos + config.keel_x * _physics.forward()
	_on_land = bottom_kind == Seabed.Bottom.LAND or Seabed.is_land(keel_p)


func _update_state(h: float) -> void:
	_sim_t += h
	var speed: float = _physics.world_velocity().length()
	if state == State.AFLOAT:
		if not in_contact:
			_contact_t = 0.0
			return
		_contact_t += h
		if speed >= config.moving_mps or _contact_t >= SETTLE_S - 1e-9:
			_first_contact(speed)
		return
	grounded_time += h
	if in_contact:
		_free_t = 0.0
		var grinding: bool = bottom_kind == Seabed.Bottom.CORAL or bottom_kind == Seabed.Bottom.ROCK
		if grinding and speed > config.moving_mps:
			_add_damage(config.dmg_grind_per_s * h)
		return
	_free_t += h
	if _free_t >= config.clear_after_s - 1e-9:
		_free_t = 0.0
		_contact_t = 0.0
		grounded_time = 0.0
		state = State.AFLOAT
		state_changed.emit(state)


func _first_contact(s_imp: float) -> void:
	state = State.GROUNDED
	grounded_time = 0.0
	_free_t = 0.0
	_contact_t = 0.0
	var hard: bool = _on_land or _is_hard(bottom_kind)
	var kind: Seabed.Bottom = Seabed.Bottom.LAND if _on_land else bottom_kind
	var severity: float = clampf(s_imp / SEVERITY_MPS, 0.0, 1.0)
	contact_kind = kind
	Events.grounded.emit(severity)
	_shake(severity)
	var what: String = tr(BOTTOM_KEYS[kind])
	if hard:
		_impact_pending = true
		if s_imp >= config.moving_mps:
			_add_damage(s_imp * config.dmg_hard_per_mps)
		var text: String = tr("MSG_GROUND_HARD") % [what, roundi(_physics.hull_damage)]
		Events.message.emit(text, &"alarm")
	else:
		if s_imp >= config.moving_mps:
			_add_damage(s_imp * config.dmg_soft_per_mps)
		Events.message.emit(tr("MSG_GROUND_SOFT") % what, &"warning")
	state_changed.emit(state)


## Camera shake for an impact (ticket 70): strong enough, and not a bounce of the last one.
func _shake(severity: float) -> void:
	if severity < config.shake_min_severity:
		return
	if _sim_t - _last_shake_t < config.shake_cooldown_s - 1e-9:
		return
	_last_shake_t = _sim_t
	var amp: float = config.shake_amplitude_m * lerpf(0.4, 1.0, severity)
	Events.camera_shake.emit(config.shake_seconds, amp)


func _add_damage(points: float) -> void:
	_physics.hull_damage = clampf(_physics.hull_damage + points, 0.0, 100.0)


## Up-slope unit vector at p (toward shallower water); the velocity's direction on flat ground.
static func _up_slope(p: Vector2, vel: Vector2) -> Vector2:
	var dx := Vector2(GRAD_STEP_M, 0.0)
	var dz := Vector2(0.0, GRAD_STEP_M)
	var g := Vector2(
		Seabed.depth(p + dx) - Seabed.depth(p - dx), Seabed.depth(p + dz) - Seabed.depth(p - dz)
	)
	g /= 2.0 * GRAD_STEP_M
	if g.length() < GRAD_MIN:
		return vel.normalized()
	return -g.normalized()


## The land wall: a keel sample on land moves the boat back out, at most LAND_PUSH_MAX_M per
## sub-step (never a teleport).
func _push_off_land() -> void:
	var f: Vector2 = _physics.forward()
	var keel_p: Vector2 = _physics.pos + config.keel_x * f
	if not Seabed.is_land(keel_p):
		return
	var n: Vector2 = _up_slope(keel_p, _physics.world_velocity())
	if n == Vector2.ZERO:
		n = f
	var moved: float = 0.0
	while moved < LAND_PUSH_MAX_M - 1e-9 and Seabed.is_land(_physics.pos + config.keel_x * f):
		_physics.pos -= n * LAND_PUSH_STEP_M
		moved += LAND_PUSH_STEP_M
