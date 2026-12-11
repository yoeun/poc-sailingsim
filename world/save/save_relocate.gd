class_name SaveRelocate
extends RefCounted
## Issue #114: a save made in an older layout of its region (save "layout" < the region's
## layout_version) is moved into the current layout after SaveGame.apply, through LayoutMap:
## 1. docked or moored: DockingSequence.from_dict already put the boat on the same berth or ball
##    by id, from the new region;
## 2. anchored: boat and anchor are mapped; the anchor stays set when its new spot is safe and
##    no deeper than before (same scope), else it is weighed and the boat goes on as under way;
## 3. under way, drifting or aground: the boat's mapped position, or the nearest safe point on
##    rings RING_M apart up to MAX_SEARCH_M, or the start dock; heading and speed kept, grounding
##    cleared;
## 4. the autopilot keeps its id destinations, maps a free point, drops its channel waypoints;
##    the chart track is cleared; plotting lines and fixes are mapped; AI boats are not restored
##    (SaveGame marks their dict, Traffic.from_dict skips it).
## A move of more than MESSAGE_M from the mapped point, or a re-docking, shows SAVE_RELOCATED.

const RING_M: float = 25.0
const MAX_SEARCH_M: float = 1000.0
const DEPTH_R_M: float = 30.0  # draft + KEEL_CLEAR_M everywhere within this
const KEEL_CLEAR_M: float = 1.0
const LAND_R_M: float = 50.0  # no land within this
const DOCK_ZONE_M: float = 120.0  # not this close to a dock (its zone, the moored boats)
const BASIN_EXTRA_M: float = 60.0  # nor inside a marina's breakwaters (radius + this)
const MESSAGE_M: float = 50.0
const ANCHOR_DEEPER_M: float = 0.5  # the same scope: the new spot at most this much deeper


static func needed(d: Dictionary, r: RegionData) -> bool:
	return r != null and int(d.get("layout", 1)) < r.layout_version


## Marks the saved AI boats as from an older layout (SaveGame.apply calls this first).
static func mark_stale(d: Dictionary) -> void:
	var sys: Dictionary = d.get("systems", {})
	if sys.has("ai_boats"):
		(sys["ai_boats"] as Dictionary)["stale_layout"] = true


## After SaveGame.apply restored every system: moves the boat and its state into the current
## layout. {moved_m, how: &"docked" | &"anchored" | &"mapped" | &"searched" | &"start"}.
static func apply(world: Node, d: Dictionary) -> Dictionary:
	var r: RegionData = world.get("region") as RegionData
	var boat: PlayerBoat = world.call("boat") as PlayerBoat
	var out: Dictionary = {"moved_m": 0.0, "how": &"mapped"}
	if r == null or boat == null:
		return out
	var m: LayoutMap = LayoutMap.for_region(r, int(d.get("layout", 1)))
	var sys: Dictionary = d.get("systems", {})
	var ph: Dictionary = sys.get("physics", {})
	var old_pos := Vector2(
		float(ph.get("x", boat.physics.pos.x)), float(ph.get("z", boat.physics.pos.y))
	)
	var mapped: Vector2 = m.map_point(old_pos)
	var seq: DockingSequence = world.get("docking") as DockingSequence
	var draft: float = boat.physics.cfg.draft_m
	var docked: bool = (
		seq != null
		and (seq.state == DockingSequence.State.DOCKED or seq.state == DockingSequence.State.MOORED)
	)
	if docked:
		out["how"] = &"docked"
		out["moved_m"] = boat.physics.pos.distance_to(mapped)
		out["redocked"] = boat.physics.pos.distance_to(old_pos) > 1.0
	else:
		_relocate_free(boat, m, old_pos, mapped, draft, r, seq, out)
	_relocate_rest(boat, m)
	var msg: bool = float(out["moved_m"]) > MESSAGE_M or bool(out.get("redocked", false))
	if msg:
		Events.message.emit(TranslationServer.translate("SAVE_RELOCATED"), &"info")
	out["message"] = msg
	return out


static func _relocate_free(
	boat: PlayerBoat,
	m: LayoutMap,
	old_pos: Vector2,
	mapped: Vector2,
	draft: float,
	r: RegionData,
	seq: DockingSequence,
	out: Dictionary
) -> void:
	var p: BoatPhysics = boat.physics
	var a: Anchor = boat.anchor
	if a != null and a.state != Anchor.State.UP:
		var old_anchor: Vector2 = a.anchor_pos
		var new_anchor: Vector2 = m.map_point(old_anchor)
		var keep: bool = (
			safe_at(new_anchor, draft)
			and Seabed.depth(new_anchor) <= Seabed.depth(old_anchor) + ANCHOR_DEEPER_M
		)
		if keep:
			a.anchor_pos = new_anchor
			p.pos = new_anchor + (old_pos - old_anchor)
			out["how"] = &"anchored"
			out["moved_m"] = p.pos.distance_to(mapped)
			_clear_grounding(boat)
			return
		a.from_dict({"state": Anchor.State.UP})
	var at: Vector2 = mapped
	out["how"] = &"mapped"
	if not safe_at(at, draft):
		at = search(mapped, draft)
		out["how"] = &"searched"
	if at == Vector2.INF:
		out["how"] = &"start"
		var dd: DockData = seq.dock_by_id(r.start_dock_id) if seq != null else null
		if dd != null:
			dd = seq.dock_with_room(dd, mapped)  # #8: a big boat goes where it fits
		var bi: int = seq.room_berth(dd) if dd != null else -1
		if bi >= 0:
			seq.dock_now(dd, bi, false)
			at = p.pos
		else:
			at = r.start_position
	p.pos = at
	out["moved_m"] = at.distance_to(mapped)
	_clear_grounding(boat)


static func _clear_grounding(boat: PlayerBoat) -> void:
	var g: Object = SaveGame.system(&"grounding")
	if g != null:
		g.call("from_dict", {})
	boat.physics.sleeping = false


## Autopilot (free points mapped, channel waypoints dropped), chart track, plotting.
static func _relocate_rest(boat: PlayerBoat, m: LayoutMap) -> void:
	var ap: Autopilot = boat.autopilot
	if ap != null:
		if ap.destination_kind == &"point":
			ap.destination = m.map_point(ap.destination)
		for i: int in ap.route.size():
			ap.route[i] = m.map_point(ap.route[i])
		ap.via.clear()
	var track: Object = SaveGame.system(&"track")
	if track != null and track.has_method("clear"):
		track.call("clear")
	var plot: Object = SaveGame.system(&"plot")
	if plot != null:
		for e: Dictionary in plot.get("lines") as Array[Dictionary]:
			e["a"] = m.map_point(e["a"] as Vector2)
			e["b"] = m.map_point(e["b"] as Vector2)
		for f: Dictionary in plot.get("fixes") as Array[Dictionary]:
			f["p"] = m.map_point(f["p"] as Vector2)
		var dr: Dictionary = plot.get("dr_track") as Dictionary
		if dr.has("from"):
			dr["from"] = m.map_point(dr["from"] as Vector2)


## The nearest point to p (rings RING_M apart, up to MAX_SEARCH_M) where safe_at passes;
## Vector2.INF when there is none.
static func search(p: Vector2, draft_m: float) -> Vector2:
	var ring: float = RING_M
	while ring <= MAX_SEARCH_M:
		var n: int = maxi(8, ceili(TAU * ring / RING_M))
		var best := Vector2.INF
		for k: int in n:
			var q: Vector2 = p + Vector2.from_angle(k * TAU / n) * ring
			if safe_at(q, draft_m):
				best = q
				break
		if best != Vector2.INF:
			return best
		ring += RING_M
	return Vector2.INF


## draft + KEEL_CLEAR_M of water at chart datum everywhere within DEPTH_R_M, no land within
## LAND_R_M, and not at a dock or inside a marina basin.
static func safe_at(p: Vector2, draft_m: float) -> bool:
	if not Seabed.has_region():
		return true
	var r: RegionData = Seabed.region
	if r != null:
		for dd: DockData in r.docks:
			if dd.position.distance_to(p) < DOCK_ZONE_M:
				return false
		for d: IslandData in r.islands:
			if (
				d.type == IslandData.Type.MARINA
				and d.position.distance_to(p) < d.radius_m + BASIN_EXTRA_M
			):
				return false
	var step: float = 10.0
	var n: int = ceili(LAND_R_M / step)
	for y: int in range(-n, n + 1):
		for x: int in range(-n, n + 1):
			var q: Vector2 = p + Vector2(x, y) * step
			var dist: float = q.distance_to(p)
			if dist > LAND_R_M:
				continue
			if Seabed.is_land(q):
				return false
			if dist <= DEPTH_R_M and Seabed.depth_below_lat(q) < draft_m + KEEL_CLEAR_M:
				return false
	return true
