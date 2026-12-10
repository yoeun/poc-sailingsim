class_name MarinaLessons
extends RefCounted
## Issue #89: what the Port Calder lessons (K8, C1, C2, C3, C14) look up in the World: docks,
## berth markers and the marina entrance point.


static func dock(world: Node, id: StringName) -> DockData:
	var md: ManualDocking = world.get(&"manual_docking") as ManualDocking if world != null else null
	if md == null:
		return null
	for d: DockData in md.docks:
		if d.id == id:
			return d
	return null


## The marina's entrance point (60 m outside the breakwater gap); INF when unknown.
static func entrance_point(world: Node, dock_id: StringName) -> Vector2:
	var d: DockData = dock(world, dock_id)
	return d.entrance_point if d != null else Vector2.INF


## "<dock_id>#<n>": the berth marker (world x, z); INF when unknown.
static func berth_pos(world: Node, berth: String) -> Vector2:
	var d: DockData = dock(world, StringName(berth.get_slice("#", 0)))
	var i: int = berth.get_slice("#", 1).to_int()
	if d == null or i < 0 or i >= d.berths.size():
		return Vector2.INF
	return Vector2(d.berths[i].origin.x, d.berths[i].origin.z)
