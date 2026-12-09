class_name HullState
extends RefCounted
## Hull leak, bilge water and pumps (ticket 56). Damage over 20 % leaks into the bilge, the
## electric and manual pumps take it out, a dock crew pumps it dry. The water weighs the boat
## down (BoatPhysics.extra_mass_kg) and slows it (BoatPhysics.resistance_factor). Ticked by
## World.sim_step after the physics.

signal leak_fast  # damage crossed 70 %: the tow is offered
signal bilge_full  # the water reached WATER_CAP_L: the tow is offered

const WATER_CAP_L := 2000.0
const LEAK_START_PCT := 20.0
const LEAK_LPS_PER_PCT := 0.5
const FAST_PCT := 70.0
const ELECTRIC_LPS := 2.0
const MANUAL_LPS := 1.0
const DOCK_PUMP_LPS := 10.0
const LOSS_PER_L := 0.02 / 100.0  # 2 % speed per 100 L
const LOSS_MAX := 0.40
## resistance_factor = 1 / (1 − loss)^this. The ticket's square would lower the steady speed by
## `loss` only with a constant drive; the motor's thrust (and a sail's drive) grows as the boat
## slows, so 4.5 is what makes 1,000 L cost 20 % of the steady motoring speed (test_hull_state).
const RESISTANCE_EXP := 4.5
const RISING_MSG_S := 60.0  # "Bilge … and rising" every this many real seconds
const FULL_REARM := 0.9  # "Bilge full" fires again only after the water falls below this × cap
const REPAIR_PER_PCT := 3.0  # dollars per percent of damage

var water_l: float = 0.0
var electric_pump_on: bool = true  # the battery switch (ticket 60 drives it); true until 60 exists
var manual_pumping: bool = false  # set while the player holds the manual pump (ticket 60)
## Ticket 61: a failed hose behind an open seacock (Emergencies sets it each step), L/s.
var extra_leak_lps: float = 0.0

var _physics: BoatPhysics
var _prev_damage: float = 0.0
var _rising_t: float = 0.0
var _full_shown: bool = false


func _init(physics: BoatPhysics) -> void:
	_physics = physics
	_prev_damage = physics.hull_damage


func leak_rate_lps() -> float:
	var d: float = _physics.hull_damage
	var hull: float = (d - LEAK_START_PCT) * LEAK_LPS_PER_PCT if d > LEAK_START_PCT else 0.0
	return hull + maxf(extra_leak_lps, 0.0)


func pump_rate_lps() -> float:
	var r: float = 0.0
	if electric_pump_on:
		r += ELECTRIC_LPS
	if manual_pumping:
		r += MANUAL_LPS
	return r


## 0..LOSS_MAX: the fraction of steady speed the bilge water costs.
func speed_loss() -> float:
	return minf(LOSS_PER_L * water_l, LOSS_MAX)


func tick(dt: float, docked: bool) -> void:
	var before: float = water_l
	if dt > 0.0:
		if docked:
			water_l -= DOCK_PUMP_LPS * dt
		else:
			if water_l < WATER_CAP_L:
				water_l = minf(water_l + leak_rate_lps() * dt, WATER_CAP_L)
			water_l -= pump_rate_lps() * dt
	water_l = clampf(water_l, 0.0, WATER_CAP_L)
	_apply()
	_messages(dt, water_l > before + 1e-9)


## Puts the water's weight and drag on the physics.
func _apply() -> void:
	_physics.extra_mass_kg = water_l  # 1 L = 1 kg
	_physics.resistance_factor = pow(1.0 - speed_loss(), -RESISTANCE_EXP)


func _messages(dt: float, rising: bool) -> void:
	var d: float = _physics.hull_damage
	if _prev_damage <= LEAK_START_PCT and d > LEAK_START_PCT:
		Events.message.emit(tr("MSG_LEAKING"), &"warning")
	if _prev_damage <= FAST_PCT and d > FAST_PCT:
		Events.message.emit(tr("MSG_LEAK_FAST"), &"alarm")
		leak_fast.emit()
	_prev_damage = d
	if rising:
		_rising_t += dt
		if _rising_t >= RISING_MSG_S - 1e-9:
			_rising_t = 0.0
			Events.message.emit(tr("MSG_BILGE_RISING") % roundi(water_l), &"warning")
	else:
		_rising_t = 0.0
	if water_l >= WATER_CAP_L - 1e-6:
		if not _full_shown:
			_full_shown = true
			Events.message.emit(tr("MSG_BILGE_FULL"), &"alarm")
			bilge_full.emit()
	elif water_l < FULL_REARM * WATER_CAP_L:
		_full_shown = false


func is_full() -> bool:
	return water_l >= WATER_CAP_L - 1e-6


## $3 per percent of damage, rounded up to whole dollars.
func repair_cost() -> float:
	return ceilf(REPAIR_PER_PCT * _physics.hull_damage - 1e-9)


func repair() -> void:
	_physics.hull_damage = 0.0
	_prev_damage = 0.0
	water_l = 0.0
	_full_shown = false
	_rising_t = 0.0
	_apply()


## Damage itself is saved with the physics (BoatPhysics.to_dict).
func to_dict() -> Dictionary:
	return {"water_l": water_l}


func from_dict(d: Dictionary) -> void:
	water_l = clampf(float(d.get("water_l", 0.0)), 0.0, WATER_CAP_L)
	_prev_damage = _physics.hull_damage
	_full_shown = is_full()
	_rising_t = 0.0
	_apply()
