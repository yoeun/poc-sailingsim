class_name LayoutMap
extends RefCounted
## Issue #114: maps a position from an older layout of a region to its current one, through the
## region's `layout_moves` (tools/scale_region.gd writes them; the tool and SaveRelocate both use
## this one source). Per move, in order:
## 1. a point whose nearest island shore is within attach_m moves rigidly with that island (its
##    centre's move): docks, marks, anchorages, lesson spots keep their place by their island;
## 2. any other point is scaled about the centre: centre + (p - centre) * factor.
## "Shore" is the island's footprint: radius_m round its centre, or a FJORD's block rectangle.

var _steps: Array[Dictionary] = []  # {factor, centre, attach_m, islands: Array[Dictionary]}


## The moves from layout `from_version` up to r.layout_version (identity when they are equal).
static func for_region(r: RegionData, from_version: int) -> LayoutMap:
	var m := LayoutMap.new()
	if r == null:
		return m
	for e: Dictionary in r.layout_moves:
		if int(e.get("to", 0)) > from_version:
			m.add_move(e, r)
	return m


## Appends one move entry (the layout_moves format); r gives the islands' sizes and shapes.
func add_move(e: Dictionary, r: RegionData) -> void:
	var isl: Array[Dictionary] = []
	var moves: Dictionary = e.get("islands", {})
	for d: IslandData in r.islands:
		var mv: Dictionary = moves.get(String(d.id), {})
		if mv.is_empty():
			continue
		var from: Vector2 = mv.get("from", d.position)
		var to: Vector2 = mv.get("to", d.position)
		(
			isl
			. append(
				{
					"id": d.id,
					"from": from,
					"delta": to - from,
					"radius": d.radius_m,
					"fjord": d.type == IslandData.Type.FJORD,
					"rot": deg_to_rad(d.rotation_deg),
					"half_len": clampf(d.radius_m, 600.0, 2500.0),
				}
			)
		)
	(
		_steps
		. append(
			{
				"factor": float(e.get("factor", 1.0)),
				"centre": e.get("centre", Vector2.ZERO) as Vector2,
				"attach_m": float(e.get("attach_m", 600.0)),
				"islands": isl,
			}
		)
	)


func is_identity() -> bool:
	return _steps.is_empty()


## p in the oldest layout of this map -> p in the newest.
func map_point(p: Vector2) -> Vector2:
	var q: Vector2 = p
	for st: Dictionary in _steps:
		var own: Dictionary = _owner_in(st, q)
		if own.is_empty():
			q = scale_in(st, q)
		else:
			q += own["delta"] as Vector2
	return q


## The island p moves with in the first move (&"" = scaled).
func owner_of(p: Vector2) -> StringName:
	if _steps.is_empty():
		return &""
	var own: Dictionary = _owner_in(_steps[0], p)
	return &"" if own.is_empty() else own["id"] as StringName


## The total move of island `id`'s centre over every step.
func island_delta(id: StringName) -> Vector2:
	var out := Vector2.ZERO
	for st: Dictionary in _steps:
		for it: Dictionary in st["islands"]:
			if it["id"] == id:
				out += it["delta"] as Vector2
	return out


## p scaled about the centre by every step's factor (the rule for a point with no owner).
func scale_point(p: Vector2) -> Vector2:
	var q: Vector2 = p
	for st: Dictionary in _steps:
		q = scale_in(st, q)
	return q


static func scale_in(st: Dictionary, p: Vector2) -> Vector2:
	var c: Vector2 = st["centre"]
	return c + (p - c) * float(st["factor"])


## Distance (m) from p to an island's footprint (0 inside it).
static func shore_distance(it: Dictionary, p: Vector2) -> float:
	var c: Vector2 = it["from"]
	if not bool(it["fjord"]):
		return maxf(0.0, p.distance_to(c) - float(it["radius"]))
	# FjordShape's local frame: world = Basis(UP, -rot); local -y points up the inlet (the head).
	var l: Vector2 = (p - c).rotated(-float(it["rot"]))
	var hl: float = float(it["half_len"])
	var lo := Vector2(-IslandShapes.FjordShape.LAND_HALF_W, -hl)
	var hi := Vector2(
		IslandShapes.FjordShape.LAND_HALF_W, hl + IslandShapes.FjordShape.LAND_BEHIND_M
	)
	var dx: float = maxf(maxf(lo.x - l.x, l.x - hi.x), 0.0)
	var dy: float = maxf(maxf(lo.y - l.y, l.y - hi.y), 0.0)
	return Vector2(dx, dy).length()


func _owner_in(st: Dictionary, p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = float(st["attach_m"])
	for it: Dictionary in st["islands"]:
		var d: float = shore_distance(it, p)
		if d <= best_d:
			best_d = d
			best = it
	return best
