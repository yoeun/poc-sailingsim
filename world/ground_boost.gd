class_name GroundBoost
extends RefCounted
## Issue #135: in the player's Cruise game the boat covers TimeConfig.ground_boost times the
## ground (2.0): BoatPhysics.boost scales only its position update, so every force, speed
## through the water and apparent wind stay real. The boost fades to 1.0 toward the dock zones,
## the marina basins and the mooring balls (linear over TimeConfig.ground_boost_fade_m from
## their edge), and is 1.0 while docking or docked, anchored, under tow or with the physics
## asleep. Learn, tests and quality scenarios run at 1.0 unless World.ground_boost_on asks.
## AI traffic gets the same factor (Traffic.tick), its harbour slow zones counting as edges.

var on: bool = false
var physics: BoatPhysics
var docking: DockingSequence
var anchor: Anchor
var tow: Tow


## 1.0 at dist_m <= 0, `full` at dist_m >= fade_m, linear between.
static func fade(dist_m: float, fade_m: float, full: float) -> float:
	if fade_m <= 0.0:
		return full if dist_m > 0.0 else 1.0
	return lerpf(1.0, full, clampf(dist_m / fade_m, 0.0, 1.0))


## The boost at p (1.0 when off). `circles` are extra centres of radius `circle_r` that count
## as edges too (the AI's harbour slow zones).
func factor_at(
	p: Vector2, circles: PackedVector2Array = PackedVector2Array(), circle_r: float = 0.0
) -> float:
	if not on:
		return 1.0
	var c: TimeConfig = Clock.config
	if c.ground_boost <= 1.0:
		return 1.0
	var d: float = INF
	for h: Vector2 in circles:
		d = minf(d, p.distance_to(h) - circle_r)
	if docking != null:
		d = minf(d, _dock_distance(p))
	if d <= 0.0:
		return 1.0
	return fade(d, c.ground_boost_fade_m, c.ground_boost)


## Sets the player's boost for the next step (before the boat steps, so a load at a berth or in
## a basin never moves the boat a boosted step).
func apply() -> void:
	if physics == null:
		return
	physics.boost = 1.0 if held() else factor_at(physics.pos)


## True while the boost must be 1.0 wherever the boat is.
func held() -> bool:
	if not on or physics.sleeping:
		return true
	if docking != null and (docking.is_busy() or docking.is_docked()):
		return true
	if anchor != null and anchor.state != Anchor.State.UP:
		return true
	return tow != null and tow.towing


## Distance to the nearest dock zone ring, marina basin (0 inside, else to its gate) or mooring
## ball's pickup circle; INF with none.
func _dock_distance(p: Vector2) -> float:
	var d: float = INF
	for z: Node in docking.zones:
		if z is DockZone:
			var dz := z as DockZone
			d = minf(d, p.distance_to(dz.center) - dz.radius())
		elif z is MarinaGate:
			var g := z as MarinaGate
			if g.marina != null and DockPath.in_basin(g.marina, p):
				return 0.0
			d = minf(d, p.distance_to(g.gate_c))
	if docking.pickup != null:
		var r: float = docking.cfg.mooring_zone_m
		for b: MarkData in docking.pickup.balls:
			d = minf(d, p.distance_to(b.position) - r)
	return d


## Builds the World's GroundBoost (after the docking, the tow and the traffic exist) and hands it
## to the traffic.
static func attach(world: Node, enabled: bool) -> GroundBoost:
	var g := GroundBoost.new()
	g.on = enabled
	var boat: PlayerBoat = world.call(&"boat")
	g.physics = boat.physics
	g.anchor = boat.anchor
	g.docking = world.get(&"docking") as DockingSequence
	g.tow = world.get(&"tow") as Tow
	var t: Traffic = world.get(&"traffic") as Traffic
	if t != null:
		t.ground_boost = g
	return g
