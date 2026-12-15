class_name Boatyard
extends RefCounted
## The boatyard (#9, Yoeun 2026-12-08): at a marina the player buys another boat type (the
## current boat is traded in at EconomyConfig.trade_in_share of its price, less the hull repair
## cost), repaints it (hull, boot stripe, sheer stripe, cove line, sail cloth and cover; priced
## per item changed) and renames it. Only one boat is owned: buying swaps it. Prices are in
## data/economy.tres (EconomyConfig); the money goes through Events.charge. A purchase is never
## allowed into debt.
##
## Buying rebuilds the World from the game's own save: buy() captures the game, swap_save()
## changes the boat type (the new boat is fresh: no damage, bilge, breakdowns or ground tackle
## state; the fuel carries over up to the new tank), keeps the livery colours and name, and puts
## it at a berth of the same marina that the new type fits (DockData.berth_fits; a boat is
## never put in a berth too small for it). `reload` then runs the loading screen with that
## save behind a fade (World.swap_boat); tests replace it.

## The six repaintable livery slots, in the order the Boatyard tab lists them.
const SLOTS: Array[StringName] = [
	&"hull", &"boot_stripe", &"sheer_stripe", &"cove_line", &"sail_cloth", &"sail_cover"
]
## Systems of the old boat that are not carried over to the new one: they start fresh.
const FRESH_SYSTEMS: Array[StringName] = [
	&"physics",
	&"controls",
	&"anchor",
	&"grounding",
	&"hull",
	&"systems",
	&"emergencies",
	&"contact"
]

## Called with the new game's save dictionary to start it; empty = World.swap_boat.
static var reload: Callable = Callable()


## A boatyard is a marina's visitor slips or cargo quay (the quay is where a boat too big for
## the slips, the Cruiser 40, lies). The fuel pontoon and T-docks have none.
static func is_yard(d: DockData) -> bool:
	if d == null or d.entrance_point == Vector2.INF:
		return false
	var s: String = String(d.id)
	return s.ends_with("_visitor") or s.ends_with("_cargo")


static func world() -> Node:
	return SaveGame.owner


static func boat() -> PlayerBoat:
	var w: Node = world()
	return w.call("boat") as PlayerBoat if w != null and w.has_method("boat") else null


## The type of the boat the player owns now.
static func current_type() -> BoatType:
	var econ: Economy = Economy.main
	if econ != null and econ.physics != null and econ.physics.boat_type != null:
		return econ.physics.boat_type
	return BoatTypes.default_type()


## The player's boat livery now (the type's default when none was set).
static func current_livery() -> Livery:
	var b: PlayerBoat = boat()
	if b != null and b.livery != null:
		return b.livery.duplicate() as Livery
	return Livery.for_type(current_type())


# --- buying ---


## What the current boat is worth in trade: trade_in_share of its price, less the hull repair
## cost, never below 0 (dollars).
static func trade_in_value() -> int:
	var econ: Economy = Economy.main
	if econ == null:
		return 0
	var v: float = float(current_type().price) * econ.cfg.trade_in_share
	if econ.hull != null:
		v -= econ.hull.repair_cost()
	return maxi(0, roundi(v))


## What buying type t costs after the trade-in (negative: the trade-in is worth more).
static func net_price(t: BoatType) -> int:
	return t.price - trade_in_value()


## "" when the player can buy boat type `type_id` here, else the reason: "Not enough money",
## "Unload your cargo first", "Contracts in progress", and the ones that follow from the rules
## (the same boat, no berth big enough, not docked).
static func can_buy(type_id: StringName) -> String:
	var econ: Economy = Economy.main
	if econ == null:
		return TranslationServer.translate("BOATYARD_NOT_HERE")
	if not BoatTypes.main().ids.has(type_id):
		return TranslationServer.translate("BOATYARD_UNKNOWN")
	var t: BoatType = BoatTypes.get_type(type_id)
	if t.id == current_type().id:
		return TranslationServer.translate("BOATYARD_OWN")
	if econ.money - float(net_price(t)) < -Economy.EPS:
		return TranslationServer.translate("ECON_NO_MONEY")
	if not econ.cargo.is_empty():
		return TranslationServer.translate("BOATYARD_UNLOAD")
	if not econ.active.is_empty():
		return TranslationServer.translate("BOATYARD_CONTRACTS")
	if econ.docking == null or econ.docking.state != DockingSequence.State.DOCKED:
		return TranslationServer.translate("BOATYARD_NOT_DOCKED")
	if berth_for(t).is_empty():
		return TranslationServer.translate("BOATYARD_NO_BERTH")
	return ""


## Where the new boat lies: {"dock": DockData, "berth": int} or {} when nowhere at this marina
## fits it. The current berth when the type fits it, else the first free berth of the same dock
## that fits, else one at another dock of the same island (nearest first). Only berths the type
## fits (DockData.berth_fits) and nobody else lies at.
static func berth_for(t: BoatType) -> Dictionary:
	var econ: Economy = Economy.main
	if econ == null or econ.docking == null or econ.docking.dock == null:
		return {}
	var seq: DockingSequence = econ.docking
	var here: DockData = seq.dock
	var candidates: Array[DockData] = [here]
	var others: Array[DockData] = []
	for d: DockData in seq.docks:
		if d != here and d.island_id == here.island_id:
			others.append(d)
	others.sort_custom(
		func(a: DockData, b: DockData) -> bool:
			return a.position.distance_to(here.position) < b.position.distance_to(here.position)
	)
	candidates.append_array(others)
	for d: DockData in candidates:
		var free: Array[int] = seq.free_berths(d)
		if d == here and free.has(seq.berth_index) and _fits(d, seq.berth_index, t):
			return {"dock": d, "berth": seq.berth_index}
		for i: int in free:
			if _fits(d, i, t):
				return {"dock": d, "berth": i}
	return {}


static func _fits(d: DockData, i: int, t: BoatType) -> bool:
	return d.berth_fits(i, t.berth_length_m(), t.berth_beam_m(), t.berth_draft_m())


## Buys boat type `type_id`: charges the price less the trade-in (or pays out the difference),
## then restarts the game with the new boat. Returns "" or the refusal reason (can_buy).
static func buy(type_id: StringName) -> String:
	var why: String = can_buy(type_id)
	if why != "":
		return why
	var t: BoatType = BoatTypes.get_type(type_id)
	var spot: Dictionary = berth_for(t)
	Events.charge.emit(float(net_price(t)), &"boat")
	var d: Dictionary = SaveGame.capture(world())
	d = swap_save(d, t, spot["dock"] as DockData, int(spot["berth"]))
	if reload.is_valid():
		reload.call(d)
	elif world() != null and world().has_method("swap_boat"):
		world().call("swap_boat", d)
	return ""


## A save dictionary (SaveGame.capture) with boat type t instead of the current one: its livery
## (colours and name) is kept, the old boat's state is dropped (FRESH_SYSTEMS), the fuel carries
## over up to t's tank, the engine hours restart, and the docked boat lies at `berth` of `dock`.
static func swap_save(d: Dictionary, t: BoatType, dock: DockData, berth: int) -> Dictionary:
	var out: Dictionary = d.duplicate(true)
	out["boat_type"] = String(t.id)
	var systems: Dictionary = out.get("systems", {})
	for k: StringName in FRESH_SYSTEMS:
		systems.erase(String(k))
	var motor: Dictionary = systems.get("motor", {})
	var exact: Dictionary = motor.get("exact", {})
	var tank: float = t.motor.tank_l
	var fuel: float = minf(float(motor.get("fuel_l", exact.get("fuel_l", tank))), tank)
	motor["fuel_l"] = fuel
	motor["engine_hours"] = 0.0
	if exact.has("fuel_l"):
		exact["fuel_l"] = fuel
	if exact.has("engine_hours"):
		exact["engine_hours"] = 0.0
	var dk: Dictionary = systems.get("docking", {})
	if dock != null and not dk.is_empty():
		dk["dock_id"] = String(dock.id)
		dk["berth_index"] = berth
	out["systems"] = systems
	return out


# --- repaint and rename ---


## Dollars to repaint a boat wearing `from` into `to`: each of the six slots whose colour differs
## is charged (hull, each stripe, sail cloth, sail cover; EconomyConfig.repaint_*_price).
static func repaint_cost(from: Livery, to: Livery) -> int:
	var econ: Economy = Economy.main
	if econ == null:
		return 0
	var total: float = 0.0
	for slot: StringName in changed_slots(from, to):
		total += slot_price(econ.cfg, slot)
	return roundi(total)


static func slot_price(cfg: EconomyConfig, slot: StringName) -> float:
	match slot:
		&"hull":
			return cfg.repaint_hull_price
		&"sail_cloth":
			return cfg.repaint_sails_price
		&"sail_cover":
			return cfg.repaint_cover_price
	return cfg.repaint_stripe_price


## The slots (SLOTS order) whose colours differ between two liveries.
static func changed_slots(from: Livery, to: Livery) -> Array[StringName]:
	var out: Array[StringName] = []
	for slot: StringName in SLOTS:
		if not (from.get(slot) as Color).is_equal_approx(to.get(slot) as Color):
			out.append(slot)
	return out


static func rename_cost() -> int:
	var econ: Economy = Economy.main
	return roundi(econ.cfg.rename_price) if econ != null else 0


## "" when `cost` dollars can be spent here (never into debt), else "Not enough money".
static func can_afford(cost: int) -> String:
	var econ: Economy = Economy.main
	if econ == null:
		return TranslationServer.translate("BOATYARD_NOT_HERE")
	if econ.money - float(cost) < -Economy.EPS:
		return TranslationServer.translate("ECON_NO_MONEY")
	return ""


## Paints the boat with the colours of `to` (the name is kept), charging repaint_cost. Returns
## "" or the reason ("Nothing to repaint", "Not enough money").
static func repaint(to: Livery) -> String:
	var b: PlayerBoat = boat()
	if b == null:
		return TranslationServer.translate("BOATYARD_NOT_HERE")
	var cur: Livery = current_livery()
	var cost: int = repaint_cost(cur, to)
	if changed_slots(cur, to).is_empty():
		return TranslationServer.translate("BOATYARD_NO_CHANGE")
	var why: String = can_afford(cost)
	if why != "":
		return why
	Events.charge.emit(float(cost), &"repaint")
	var out: Livery = to.duplicate() as Livery
	out.name = cur.name
	out.name_color = cur.name_color
	b.apply_livery(out)
	return ""


## Renames the boat (the name as typed; Livery.is_valid_name: at most 16 letters, digits,
## spaces, '-' and apostrophes), charging rename_price. Returns "" or the reason.
static func rename(new_name: String) -> String:
	var b: PlayerBoat = boat()
	if b == null:
		return TranslationServer.translate("BOATYARD_NOT_HERE")
	var n: String = Livery.clean_name(new_name)
	if n == "":
		return TranslationServer.translate("BOATYARD_NAME_EMPTY")
	var cur: Livery = current_livery()
	if n == cur.name:
		return TranslationServer.translate("BOATYARD_NO_CHANGE")
	var why: String = can_afford(rename_cost())
	if why != "":
		return why
	Events.charge.emit(float(rename_cost()), &"rename")
	b.apply_livery(cur.with_name(n))
	return ""
