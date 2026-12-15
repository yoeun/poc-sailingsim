class_name ChartData
extends RefCounted
## What the chart prints besides its base layer (#52), built once per region load on the
## CPU from the loaded Seabed maps and the region file: soundings at three cell sizes, the mark,
## anchorage and dock symbols and the island names.

const FLAT_DEEP_M: float = 30.0  # #114: soundings thinned in flat water this deep ...
const FLAT_TOL_M: float = 1.0  # ... where the neighbours are within this ...
const FLAT_EVERY: int = 3  # ... to every third cell each way

static var _cache: ChartData
static var _cache_region: RegionData

# soundings: three levels; each entry { "p": Vector2, "depth": float } = shallowest water depth
# over 0.3 m in that cell (charted, below LAT), at the pixel centre where it occurs; cells that
# hold land have none
var soundings_60m: Array[Dictionary] = []
var soundings_240m: Array[Dictionary] = []
var soundings_960m: Array[Dictionary] = []
## { "kind": StringName, "p": Vector2, "label": String, "id": StringName, "light": String
## (marks), "heading": float (docks, rad) }
var symbols: Array[Dictionary] = []
## Island names: { "text": String, "p": Vector2, "size": int, "radius": float, "harbour": bool }
## (harbour: a HARBOR or MARINA island; its name gives way to the other islands' names, #112)
var labels: Array[Dictionary] = []
var build_ms: float = 0.0
## Per sounding level: { "origin": Vector2, "cell_m": float, "w": int, "h": int,
## "index": PackedInt32Array (cell -> index into the level's array, -1 = none) } for culling.
var grids: Array[Dictionary] = []


## The chart data of the loaded region (built on first use); an empty ChartData without one.
static func for_region(region: RegionData) -> ChartData:
	if _cache_region != region or _cache == null:
		_cache_region = region
		_cache = ChartData.new()
		if region != null:
			_cache.build(region)
	return _cache


static func clear_cache() -> void:
	_cache = null
	_cache_region = null


## Mark kind -> symbol kind (MarkData.Kind order).
static func mark_kind(k: MarkData.Kind) -> StringName:
	return StringName(String(MarkData.Kind.keys()[k]).to_lower())


func build(region: RegionData) -> void:
	var t0: int = Time.get_ticks_usec()  # build time report only
	_build_soundings()
	symbols.clear()
	for m: MarkData in region.marks:
		if m.kind == MarkData.Kind.FLOAT:
			continue  # #17: trap and crab-pot floats are not charted
		(
			symbols
			. append(
				{
					"kind": mark_kind(m.kind),
					"p": m.position,
					"label": m.label,
					"light": m.light,
					"id": m.id if m.id != &"" else StringName(m.label),
				}
			)
		)
	for a: AnchorageData in region.anchorages:
		symbols.append({"kind": &"anchorage", "p": a.position, "label": a.display_name, "id": a.id})
	for d: DockData in region.docks:
		(
			symbols
			. append(
				{
					"kind": &"dock",
					"p": d.position,
					"label": "",
					"id": d.id,
					"heading": deg_to_rad(d.heading_deg),
				}
			)
		)
	labels.clear()
	for isl: IslandData in region.islands:
		var big: bool = (
			isl.type in [IslandData.Type.HIGH, IslandData.Type.ATOLL, IslandData.Type.MARINA]
		)
		(
			labels
			. append(
				{
					"text": isl.display_name,
					"p": isl.position,
					"size": ChartStyle.LABEL_BIG_PX if big else ChartStyle.LABEL_PX,
					"radius": isl.radius_m,  # the name goes just below the island
					"harbour": isl.type in [IslandData.Type.HARBOR, IslandData.Type.MARINA],
				}
			)
		)
	build_ms = float(Time.get_ticks_usec() - t0) / 1000.0


## Soundings for the given level (0: 60 m, 1: 240 m, 2: 960 m).
func soundings(level: int) -> Array[Dictionary]:
	match level:
		0:
			return soundings_60m
		1:
			return soundings_240m
	return soundings_960m


## The sounding level whose cell is closest to SOUNDING_TARGET_PX screen pixels.
static func level_for(m_per_px: float) -> int:
	var best: int = 0
	var best_d: float = INF
	for i: int in ChartStyle.SOUNDING_CELLS_M.size():
		var d: float = absf(
			ChartStyle.SOUNDING_CELLS_M[i] / m_per_px - ChartStyle.SOUNDING_TARGET_PX
		)
		if d < best_d:
			best_d = d
			best = i
	return best


## One pass over the depth image for the 60 m cells (a cell that holds land gives none); the
## coarser levels take the shallowest of the finer cells they contain.
func _build_soundings() -> void:
	soundings_60m = []
	soundings_240m = []
	soundings_960m = []
	grids.clear()
	var g: Vector2i = Seabed.grid_size()
	if g.x == 0:
		return
	var px: float = Seabed.grid_px_m()
	var origin: Vector2 = Seabed.rect().position
	var depth: PackedFloat32Array = Seabed.depth_lat_grid()
	var bottom: PackedByteArray = Seabed.bottom_grid()
	var cell_px: int = maxi(1, roundi(ChartStyle.SOUNDING_CELLS_M[0] / px))
	var cw: int = ceili(float(g.x) / cell_px)
	var ch: int = ceili(float(g.y) / cell_px)
	var best := PackedFloat32Array()
	best.resize(cw * ch)
	best.fill(INF)
	var at := PackedInt32Array()
	at.resize(cw * ch)
	var land := PackedByteArray()  # 1 = the cell holds land: no sounding (no clutter on the shore)
	land.resize(cw * ch)
	var min_d: float = ChartStyle.SOUNDING_MIN_M
	var col_cell := PackedInt32Array()
	col_cell.resize(g.x)
	for x: int in g.x:
		col_cell[x] = floori(float(x) / cell_px)
	for y: int in g.y:
		var row: int = y * g.x
		var crow: int = floori(float(y) / cell_px) * cw
		for x: int in g.x:
			var i: int = row + x
			var c: int = crow + col_cell[x]
			if bottom[i] == Seabed.CODE_LAND:
				land[c] = 1
				continue
			var d: float = depth[i]
			if d <= min_d:
				continue
			if d < best[c]:
				best[c] = d
				at[c] = i
	var fine: Array[Dictionary] = []
	for c: int in cw * ch:
		if best[c] == INF or land[c] == 1:
			continue
		var i: int = at[c]
		var p: Vector2 = (
			origin + (Vector2(i % g.x, floori(float(i) / g.x)) + Vector2(0.5, 0.5)) * px
		)
		fine.append({"p": p, "depth": best[c], "cell": Vector2i(c % cw, floori(float(c) / cw))})
	soundings_60m = _strip(fine)
	var f1: int = roundi(ChartStyle.SOUNDING_CELLS_M[1] / ChartStyle.SOUNDING_CELLS_M[0])
	var mid: Array[Dictionary] = _coarsen(fine, f1)
	soundings_240m = _strip(mid)
	var f2: int = roundi(ChartStyle.SOUNDING_CELLS_M[2] / ChartStyle.SOUNDING_CELLS_M[1])
	soundings_960m = _strip(_coarsen(mid, f2))
	grids.clear()
	for lv: int in 3:
		grids.append(
			_grid(soundings(lv), origin, ChartStyle.SOUNDING_CELLS_M[lv], Seabed.rect().size)
		)


## A cell lookup for one sounding level (cells of cell_m from origin).
static func _grid(
	entries: Array[Dictionary], origin: Vector2, cell_m: float, size: Vector2
) -> Dictionary:
	var w: int = ceili(size.x / cell_m)
	var h: int = ceili(size.y / cell_m)
	var index := PackedInt32Array()
	index.resize(w * h)
	index.fill(-1)
	for i: int in entries.size():
		var c: Vector2i = Vector2i(((entries[i]["p"] as Vector2) - origin) / cell_m)
		if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
			index[c.y * w + c.x] = i
	return {"origin": origin, "cell_m": cell_m, "w": w, "h": h, "index": index}


## Indices into soundings(level) whose cells overlap the world rectangle r.
func soundings_in(level: int, r: Rect2) -> PackedInt32Array:
	var out := PackedInt32Array()
	if level >= grids.size():
		return out
	var g: Dictionary = grids[level]
	var cm: float = float(g["cell_m"])
	var o: Vector2 = g["origin"]
	var w: int = int(g["w"])
	var h: int = int(g["h"])
	var index: PackedInt32Array = g["index"]
	var x0: int = clampi(floori((r.position.x - o.x) / cm), 0, w)
	var x1: int = clampi(ceili((r.end.x - o.x) / cm), 0, w)
	var y0: int = clampi(floori((r.position.y - o.y) / cm), 0, h)
	var y1: int = clampi(ceili((r.end.y - o.y) / cm), 0, h)
	for y: int in range(y0, y1):
		for x: int in range(x0, x1):
			var i: int = index[y * w + x]
			if i >= 0:
				out.append(i)
	return out


static func _coarsen(cells: Array[Dictionary], f: int) -> Array[Dictionary]:
	var by: Dictionary = {}  # Vector2i -> entry
	for e: Dictionary in cells:
		var k: Vector2i = Vector2i(e["cell"]) / f
		if not by.has(k) or float(e["depth"]) < float(by[k]["depth"]):
			by[k] = {"p": e["p"], "depth": e["depth"], "cell": k}
	var out: Array[Dictionary] = []
	for k: Vector2i in by:
		out.append(by[k])
	return out


## The entries without their cells. #114: in flat deep water (a sounding over FLAT_DEEP_M
## with its four neighbours within FLAT_TOL_M of it) only every FLAT_EVERY-th cell each way keeps
## its sounding, so the open sea round a deep shelf is not a wall of the same number.
static func _strip(cells: Array[Dictionary]) -> Array[Dictionary]:
	var by: Dictionary = {}  # Vector2i -> depth
	for e: Dictionary in cells:
		by[Vector2i(e["cell"])] = float(e["depth"])
	var out: Array[Dictionary] = []
	for e: Dictionary in cells:
		var k: Vector2i = e["cell"]
		var d: float = float(e["depth"])
		if d >= FLAT_DEEP_M and (k.x % FLAT_EVERY != 0 or k.y % FLAT_EVERY != 0):
			var flat: bool = true
			for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if not by.has(k + n) or absf(float(by[k + n]) - d) > FLAT_TOL_M:
					flat = false
					break
			if flat:
				continue
		out.append({"p": e["p"], "depth": e["depth"]})
	return out
