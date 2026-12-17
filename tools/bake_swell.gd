extends SceneTree
## Bakes a region's shelter from long waves by direction (#118):
##   godot --headless -s tools/bake_swell.gd -- --region=<id>
## (no --region: the first region in data/regions/index.tres). Reads the region file and its baked
## depth and bottom images, writes res://data/regions/<id>/swell_shelter.png and nothing else (the
## region file must name it in swell_shelter_path; tools/bake_region.gd calls bake_region() and sets
## that). One 8-bit image: Seabed.SWELL_DIRS squares of 64 m cells, one below the other, the first for
## waves from the north, then clockwise every 22.5 degrees. The game never bakes.

const REGIONS_DIR: String = "res://data/regions/"
const REACH_M: float = 4000.0
const RAYS: int = 9
const SPREAD_DEG: float = 25.0
const STEP_M: float = 20.0  # the blocker grid's cell and the shortest marching step
const REEF_BLOCK_M: float = 2.5  # coral shallower than this blocks the waves
const NEAR_M: float = 500.0  # full weight for a hit this close ...
const FAR_W: float = 0.3  # ... falling to this at REACH_M
const K: float = 0.95
const MIN: float = 0.05
## Harbours stay usable in any sea: at most HARBOUR_MAX within HARBOUR_IN_M of every dock, berth and
## mooring, back to the baked value at HARBOUR_OUT_M.
const HARBOUR_MAX: float = 0.012
const HARBOUR_IN_M: float = 200.0
const HARBOUR_OUT_M: float = 600.0
## Open sea at the region's border (there is no map beyond it: no step there).
const EDGE_M: float = 600.0


func _init() -> void:
	var id: String = String(RegionIndex.default_id())
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--region="):
			id = a.trim_prefix("--region=")
	var r: RegionData = load(REGIONS_DIR + id + ".tres") as RegionData
	var err: int = ERR_FILE_NOT_FOUND
	if r == null:
		push_error("no region file for " + id)
	else:
		err = bake_region(r)
	quit(0 if err == OK else 1)


static func path_for(r: RegionData) -> String:
	return REGIONS_DIR + str(r.id) + "/swell_shelter.png"


static func bake_region(r: RegionData) -> int:
	var t0: int = Time.get_ticks_msec()  # bake time print only
	Seabed.load_region(r, false)
	if not Seabed.has_region():
		return ERR_FILE_NOT_FOUND
	IslandShapes.clear_cache()
	IslandShapes.set_high_water(r.datum_m())
	var bytes: PackedByteArray = Bake.new(r).run()
	Seabed.unload()
	var cells: int = roundi(r.size_m.x / Seabed.SHELTER_CELL_M)
	var path: String = path_for(r)
	var err: int = (
		Image
		. create_from_data(cells, cells * Seabed.SWELL_DIRS, false, Image.FORMAT_L8, bytes)
		. save_png(path)
	)
	if err != OK:
		return err
	if not FileAccess.file_exists(path + ".import"):  # read as bytes, like the other images
		var f := FileAccess.open(path + ".import", FileAccess.WRITE)
		f.store_string('[remap]\n\nimporter="keep"\n')
		f.close()
	print(
		"bake_swell %s: %d cells in %.1f s" % [r.id, cells, (Time.get_ticks_msec() - t0) / 1000.0]
	)
	return OK


## Every dock, berth and mooring of r (world x, z).
static func harbour_points(r: RegionData) -> PackedVector2Array:
	var out := PackedVector2Array()
	for dd: DockData in r.docks:
		out.append(dd.position)
		for b: Transform3D in dd.berths:
			out.append(Vector2(b.origin.x, b.origin.z))
	for d: IslandData in r.islands:
		if d.type != IslandData.Type.MARINA:
			continue
		for md: DockData in MarinaBuilder.docks(IslandShapes.shape(d) as IslandShapes.MarinaShape):
			out.append(md.position)
			for b: Transform3D in md.berths:
				out.append(Vector2(b.origin.x, b.origin.z))
	for m: MarkData in r.marks:
		if m.kind == MarkData.Kind.MOORING:
			out.append(m.position)
	return out


class Bake:
	extends RefCounted

	var r: RegionData
	var origin: Vector2
	var cells: int
	var gw: int
	var gh: int
	var dist := PackedFloat32Array()  # m to the nearest blocking grid cell

	func _init(region: RegionData) -> void:
		r = region
		origin = r.rect().position
		cells = roundi(r.size_m.x / Seabed.SHELTER_CELL_M)
		_distances()

	func run() -> PackedByteArray:
		var out := PackedByteArray()
		out.resize(cells * cells * Seabed.SWELL_DIRS)
		var cap: PackedFloat32Array = _harbour_caps()
		for dir: int in Seabed.SWELL_DIRS:
			var rays: Array[Vector2] = []
			for k: int in RAYS:
				var a: float = TAU * dir / Seabed.SWELL_DIRS
				a += deg_to_rad(lerpf(-SPREAD_DEG, SPREAD_DEG, k / (RAYS - 1.0)))
				rays.append(Vector2(sin(a), -cos(a)))
			for cy: int in cells:
				for cx: int in cells:
					var i: int = cy * cells + cx
					var p: Vector2 = Vector2(cx + 0.5, cy + 0.5) * Seabed.SHELTER_CELL_M
					var sum: float = 0.0
					for d: Vector2 in rays:
						sum += _hit(p, d)
					var v: float = clampf(1.0 - K * sum / RAYS, MIN, 1.0)
					var size: Vector2 = r.size_m
					var edge: float = minf(minf(p.x, p.y), minf(size.x - p.x, size.y - p.y))
					v = lerpf(1.0, v, smoothstep(Seabed.SHELTER_CELL_M * 0.5, EDGE_M, edge))
					v = lerpf(minf(v, HARBOUR_MAX), v, cap[i])
					out[dir * cells * cells + i] = roundi(v * 255.0)
		return out

	## The weight of what a ray from p (from the region's corner) toward d meets, 0 = open sea.
	func _hit(p: Vector2, d: Vector2) -> float:
		var s: float = 0.0
		while s <= REACH_M:
			var gx: int = floori((p.x + d.x * s) / STEP_M)
			var gy: int = floori((p.y + d.y * s) / STEP_M)
			if gx < 0 or gy < 0 or gx >= gw or gy >= gh:
				return 0.0
			var free: float = dist[gy * gw + gx]
			if free == 0.0:
				return lerpf(1.0, FAR_W, clampf((s - NEAR_M) / (REACH_M - NEAR_M), 0.0, 1.0))
			s += maxf(STEP_M, free * 0.9 - STEP_M)  # nothing closer than free
		return 0.0

	## Per cell 0 (a harbour: the cap applies) .. 1 (far from every one). A point takes its four
	## nearest cells, so a cell counts as its own diagonal closer.
	func _harbour_caps() -> PackedFloat32Array:
		var pts: PackedVector2Array = load("res://tools/bake_swell.gd").harbour_points(r)
		var out := PackedFloat32Array()
		out.resize(cells * cells)
		for i: int in out.size():
			var c: Vector2 = Vector2(i % cells + 0.5, i / cells + 0.5) * Seabed.SHELTER_CELL_M
			var best: float = INF
			for q: Vector2 in pts:
				best = minf(best, q.distance_to(origin + c))
			best -= Seabed.SHELTER_CELL_M * sqrt(2.0)
			out[i] = smoothstep(HARBOUR_IN_M, HARBOUR_OUT_M, best)
		return out

	## Land and shallow reef on a STEP_M grid, then a two-pass chamfer distance to it.
	func _distances() -> void:
		var size: Vector2i = Seabed.grid_size()
		var pool: int = roundi(STEP_M / Seabed.grid_px_m())
		gw = ceili(float(size.x) / pool)
		gh = ceili(float(size.y) / pool)
		dist.resize(gw * gh)
		dist.fill(1e7)
		var code: PackedByteArray = Seabed.bottom_grid()
		var depth: PackedFloat32Array = Seabed.depth_lat_grid()
		var datum: float = Seabed.datum_m()
		for i: int in size.x * size.y:
			var c: int = code[i]
			var reef: bool = c == Seabed.CODE_CORAL and depth[i] + datum < REEF_BLOCK_M
			if c == Seabed.CODE_LAND or reef:
				dist[((i / size.x) / pool) * gw + (i % size.x) / pool] = 0.0
		for y: int in gh:
			for x: int in gw:
				_relax(x, y, -1)
		for y: int in range(gh - 1, -1, -1):
			for x: int in range(gw - 1, -1, -1):
				_relax(x, y, 1)

	func _relax(x: int, y: int, s: int) -> void:
		var v: float = dist[y * gw + x]
		for o: Vector2i in [Vector2i(s, 0), Vector2i(0, s), Vector2i(s, s), Vector2i(-s, s)]:
			var q := Vector2i(x, y) + o
			if q.x >= 0 and q.y >= 0 and q.x < gw and q.y < gh:
				v = minf(v, dist[q.y * gw + q.x] + STEP_M * (1.0 if o.x * o.y == 0 else sqrt(2.0)))
		dist[y * gw + x] = v
