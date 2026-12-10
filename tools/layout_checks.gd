class_name LayoutChecks
extends RefCounted
## Issue #114: the checks a moved layout must pass (tools/scale_region.gd prints them,
## tests/test_scale_region.gd asserts them). Footprint = land plus water shallower than
## SHALLOW_M at chart datum, from the island shapes on a CELL_M grid.

const CELL_M: float = 20.0
const SHALLOW_M: float = 3.0
const JET_CENTRED_M: float = 60.0
const JET_SCAN_M: float = 1000.0
const ENTRANCE_DEPTH_M: float = 4.0
const ENTRANCE_R_M: float = 60.0
const WIND_MIN: float = 0.6
const WIND_SLACK: float = 0.05
const ROUTE_CLEAR_M: float = 300.0
const ROUTE_MAX_NM: float = 2.0
const ROUTE_DEEP_M: float = 50.0
const ROUTE_LAND_M: float = 550.0
const ROUTE_BAND_M: float = 300.0


## Island id -> {cells: Dictionary (Vector2i -> true), edge: Array[Vector2i], box: Rect2i}.
static func footprints(r: RegionData) -> Dictionary:
	IslandShapes.set_high_water(r.datum_m())
	var floor_h: float = -(SHALLOW_M + r.datum_m())
	var o: Vector2 = r.rect().position
	var out: Dictionary = {}
	for d: IslandData in r.islands:
		var s: IslandShapes.Shape = IslandShapes.shape(d)
		var reach: float = s.reach_m()
		var c0: Vector2i = Vector2i(((d.position - Vector2(reach, reach) - o) / CELL_M).floor())
		var c1: Vector2i = Vector2i(((d.position + Vector2(reach, reach) - o) / CELL_M).ceil())
		var cells: Dictionary = {}
		for y: int in range(c0.y, c1.y + 1):
			for x: int in range(c0.x, c1.x + 1):
				var p: Vector2 = o + (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL_M
				if p.distance_to(d.position) > reach:
					continue
				if s.height(p) > floor_h:
					cells[Vector2i(x, y)] = true
		var edge: Array[Vector2i] = []
		var lo := Vector2i(1 << 30, 1 << 30)
		var hi := Vector2i(-(1 << 30), -(1 << 30))
		for k: Vector2i in cells:
			lo = Vector2i(mini(lo.x, k.x), mini(lo.y, k.y))
			hi = Vector2i(maxi(hi.x, k.x), maxi(hi.y, k.y))
			for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if not cells.has(k + n):
					edge.append(k)
					break
		out[String(d.id)] = {
			"cells": cells, "edge": edge, "box": Rect2i(lo, hi - lo + Vector2i.ONE)
		}
	return out


## Water (m) between two footprints: 0 when they touch or overlap; INF beyond `limit_m`.
static func gap_m(fa: Dictionary, fb: Dictionary, limit_m: float) -> float:
	if (fa["edge"] as Array).is_empty() or (fb["edge"] as Array).is_empty():
		return INF
	var lim: int = ceili(limit_m / CELL_M) + 1
	var bb: Rect2i = (fb["box"] as Rect2i).grow(lim)
	var ba: Rect2i = (fa["box"] as Rect2i).grow(lim)
	var ea: Array[Vector2i] = []
	for k: Vector2i in fa["edge"]:
		if bb.has_point(k):
			ea.append(k)
	var eb: Array[Vector2i] = []
	for k: Vector2i in fb["edge"]:
		if ba.has_point(k):
			eb.append(k)
	if ea.is_empty() or eb.is_empty():
		return INF
	var cb: Dictionary = fb["cells"]
	var best: int = 1 << 30
	for a: Vector2i in ea:
		if cb.has(a):
			return 0.0
		for b: Vector2i in eb:
			var dx: int = a.x - b.x
			var dy: int = a.y - b.y
			best = mini(best, dx * dx + dy * dy)
	return maxf(sqrt(float(best)) * CELL_M - CELL_M, 0.0)


## [{a, b, gap_m, min_m, max_m, ok}] for every island pair closer than the limits (plan keys
## min_gap_m and narrows [{a, b, min_m, max_m}]).
static func gap_rows(r: RegionData, plan: Dictionary, fp: Dictionary = {}) -> Array[Dictionary]:
	if fp.is_empty():
		fp = footprints(r)
	var min_gap: float = float(plan.get("min_gap_m", 350.0))
	var narrows: Dictionary = {}
	for n: Variant in plan.get("narrows", []):
		var nd: Dictionary = n
		narrows[_pair_key(str(nd["a"]), str(nd["b"]))] = nd
	var out: Array[Dictionary] = []
	for i: int in r.islands.size():
		for j: int in range(i + 1, r.islands.size()):
			var a: String = String(r.islands[i].id)
			var b: String = String(r.islands[j].id)
			var nd: Dictionary = narrows.get(_pair_key(a, b), {})
			var lo: float = float(nd.get("min_m", min_gap))
			var hi: float = float(nd.get("max_m", INF))
			var g: float = gap_m(fp[a], fp[b], maxf(lo, 0.0 if is_inf(hi) else hi) + 100.0)
			if is_inf(g) and nd.is_empty():
				continue
			out.append(
				{"a": a, "b": b, "gap_m": g, "min_m": lo, "max_m": hi, "ok": g >= lo and g <= hi}
			)
	return out


static func _pair_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


## True when p is inside some island's footprint.
static func in_footprint(fp: Dictionary, r: RegionData, p: Vector2) -> bool:
	var k: Vector2i = Vector2i(((p - r.rect().position) / CELL_M).floor())
	for id: String in fp:
		if (fp[id]["cells"] as Dictionary).has(k):
			return true
	return false


## Current jets: a named jet (a narrows) is centred between the shores either side across its
## flood direction (offset < JET_CENTRED_M); an unnamed wide jet has no land within its sigma.
## [{i, name, centre, offset_m, clear_m, ok}]
static func jet_rows(r: RegionData, fp: Dictionary = {}) -> Array[Dictionary]:
	if fp.is_empty():
		fp = footprints(r)
	var out: Array[Dictionary] = []
	for i: int in r.current_passes.size():
		var jet: Dictionary = r.current_passes[i]
		var c: Vector2 = jet["centre"]
		var into: float = deg_to_rad(float(jet.get("into_deg", 0.0)))
		var across := Vector2(cos(into), sin(into))  # compass into_deg rotated 90°
		var row: Dictionary = {"i": i, "name": str(jet.get("name", "")), "centre": c}
		if jet.has("name"):
			var dp: float = _scan(fp, r, c, across)
			var dm: float = _scan(fp, r, c, -across)
			row["offset_m"] = absf(dp - dm) * 0.5
			row["width_m"] = dp + dm
			row["ok"] = dp < JET_SCAN_M and dm < JET_SCAN_M and row["offset_m"] < JET_CENTRED_M
		else:
			var sigma: float = float(jet.get("sigma_m", r.current_pass_sigma_m))
			var clear: float = _clear_m(fp, r, c)
			row["clear_m"] = clear
			row["ok"] = clear >= sigma
			if clear < sigma:
				row["suggest"] = _nearest_clear(fp, r, c, sigma)
		out.append(row)
	return out


static func _clear_m(fp: Dictionary, r: RegionData, c: Vector2) -> float:
	var clear: float = INF
	for k: int in 72:
		clear = minf(clear, _scan(fp, r, c, Vector2.from_angle(k * TAU / 72.0)))
	return clear


## The nearest point to c (rings 25 m apart, up to JET_SCAN_M) with land at least sigma away.
static func _nearest_clear(fp: Dictionary, r: RegionData, c: Vector2, sigma: float) -> Vector2:
	var ring: float = 25.0
	while ring <= JET_SCAN_M:
		var n: int = maxi(8, ceili(TAU * ring / 25.0))
		for k: int in n:
			var p: Vector2 = c + Vector2.from_angle(k * TAU / n) * ring
			if not in_footprint(fp, r, p) and _clear_m(fp, r, p) >= sigma + 10.0:
				return p
		ring += 25.0
	return Vector2.INF


static func _scan(fp: Dictionary, r: RegionData, c: Vector2, dv: Vector2) -> float:
	var s: float = 0.0
	while s < JET_SCAN_M:
		if in_footprint(fp, r, c + dv * s):
			return s
		s += 5.0
	return JET_SCAN_M


## Dock id -> [the point a boat comes in from, its island id]: a marina's entrance point, else
## the T-head's approach point.
static func entrance_points(r: RegionData) -> Dictionary:
	IslandShapes.set_high_water(r.datum_m())
	var out: Dictionary = {}
	for d: IslandData in r.islands:
		var hs: IslandShapes.Shape = IslandShapes.shape(d)
		if d.type == IslandData.Type.MARINA:
			for dd: DockData in MarinaBuilder.docks(hs as IslandShapes.MarinaShape):
				out[String(dd.id)] = [dd.entrance_point, d.id]
			continue
		var db: DockBuilder = hs.dock_builder()
		if db == null or d.dock_ids.is_empty():
			continue
		var ap: Vector3 = hs.world * db.approach_point()
		out[String(d.dock_ids[0])] = [Vector2(ap.x, ap.z), d.id]
	return out


## With the region's images loaded (Seabed.load_region): the shallowest water (m at chart datum)
## within ENTRANCE_R_M of every dock's entrance that another island makes (points nearer the
## dock's own island are its own harbour: breakwater, T-head, shore, and the island builder's
## depths, which a layout move does not change). [{id, at, min_depth_m, ok}]
static func entrance_depth_rows(r: RegionData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ep: Dictionary = entrance_points(r)
	for id: String in ep:
		var c: Vector2 = ep[id][0]
		var own: StringName = ep[id][1]
		var shallow: float = INF
		for y: int in range(-6, 7):
			for x: int in range(-6, 7):
				var p: Vector2 = c + Vector2(x, y) * 10.0
				if p.distance_to(c) > ENTRANCE_R_M or nearest_island(r, p) == own:
					continue
				shallow = minf(shallow, Seabed.depth_below_lat(p))
		out.append({"id": id, "at": c, "min_depth_m": shallow, "ok": shallow >= ENTRANCE_DEPTH_M})
	return out


## The island whose footprint (LayoutMap's rule) is nearest p.
static func nearest_island(r: RegionData, p: Vector2) -> StringName:
	var best: float = INF
	var id: StringName = &""
	for d: IslandData in r.islands:
		var dist: float = shore_m(r, p, [], d)
		if dist < best:
			best = dist
			id = d.id
	return id


## The baked wind map's speed factor at the prevailing wind at every dock entrance and
## anchorage. It must be at least WIND_MIN, or (a harbour in its own island's lee before the
## move) no more than WIND_SLACK below the plan's `wind_before` record. [{id, at, factor, ok}];
## empty when the map is missing.
static func wind_rows(r: RegionData, plan: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var wm := WindMap.new()
	if not wm.load(r.wind_map_path, r):
		return out
	var before: Dictionary = plan.get("wind_before", {})
	var from: float = deg_to_rad(r.prevailing_from_deg)
	var pts: Dictionary = {}
	var ep: Dictionary = entrance_points(r)
	for id: String in ep:
		pts[id] = ep[id][0]
	for a: AnchorageData in r.anchorages:
		pts[String(a.id)] = a.position
	for id: String in pts:
		var f: float = wm.sample(pts[id] as Vector2, from).x
		var need: float = WIND_MIN
		if before.has(id):
			need = minf(WIND_MIN, float(before[id]) - WIND_SLACK)
		out.append({"id": id, "at": pts[id], "factor": f, "need": need, "ok": f >= need})
	return out


## Distance (m) from p to the nearest island footprint by the LayoutMap rule (radius, or the
## fjord block), skipping the ids in `skip`.
static func shore_m(r: RegionData, p: Vector2, skip: Array = [], only: IslandData = null) -> float:
	var best: float = INF
	for d: IslandData in r.islands:
		if skip.has(d.id) or (only != null and d != only):
			continue
		var it: Dictionary = {
			"from": d.position,
			"radius": d.radius_m,
			"fjord": d.type == IslandData.Type.FJORD,
			"rot": deg_to_rad(d.rotation_deg),
			"half_len": clampf(d.radius_m, 600.0, 2500.0),
		}
		best = minf(best, LayoutMap.shore_distance(it, p))
	return best


## With the region's images loaded: the main routes (cargo dock to cargo dock on different
## islands, at most ROUTE_MAX_NM, the line clearing every other island by ROUTE_CLEAR_M) and the
## deepest point in each one's middle third within ROUTE_BAND_M of the line that is at least
## ROUTE_LAND_M from land. [{a, b, nm, deepest_m, at, ok}]
static func deep_route_rows(r: RegionData) -> Array[Dictionary]:
	var cargo: Array[DockData] = []
	for dd: DockData in r.docks:
		if dd.services.has("cargo"):
			cargo.append(dd)
	var out: Array[Dictionary] = []
	for i: int in cargo.size():
		for j: int in range(i + 1, cargo.size()):
			var a: DockData = cargo[i]
			var b: DockData = cargo[j]
			var nm: float = a.position.distance_to(b.position) / 1852.0
			if a.island_id == b.island_id or nm > ROUTE_MAX_NM:
				continue
			if not _route_clear(r, a.position, b.position, [a.island_id, b.island_id]):
				continue
			out.append(_deepest_mid(r, a, b, nm))
	return out


static func _route_clear(r: RegionData, a: Vector2, b: Vector2, ends: Array) -> bool:
	var n: int = ceili(a.distance_to(b) / 20.0)
	for k: int in n + 1:
		if shore_m(r, a.lerp(b, float(k) / n), ends) < ROUTE_CLEAR_M:
			return false
	return true


static func _deepest_mid(r: RegionData, a: DockData, b: DockData, nm: float) -> Dictionary:
	var along: Vector2 = b.position - a.position
	var side: Vector2 = along.normalized().orthogonal()
	var best: float = -INF
	var at := Vector2.ZERO
	var steps: int = ceili(along.length() / 3.0 / 20.0)
	for k: int in steps + 1:
		var base: Vector2 = a.position + along * (1.0 / 3.0 + float(k) / steps / 3.0)
		for s: int in range(-15, 16):
			var p: Vector2 = base + side * (s * ROUTE_BAND_M / 15.0)
			var dep: float = Seabed.depth_below_lat(p)
			if dep > best and shore_m(r, p) >= ROUTE_LAND_M:
				best = dep
				at = p
	return {
		"a": String(a.id),
		"b": String(b.id),
		"nm": nm,
		"deepest_m": best,
		"at": at,
		"ok": best >= ROUTE_DEEP_M
	}
