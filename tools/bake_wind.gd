extends SceneTree
## Bakes a region's island wind map (ticket 22):
##   godot --headless -s tools/bake_wind.gd -- --region=<id>
## (no --region: the first region in data/regions/index.tres).
## Reads res://data/regions/<id>.tres and its baked depth/bottom images, writes
## res://data/regions/<id>/wind.exr (WindMap's layout) and sets the region's wind_map_path.
## tools/bake_region.gd calls bake_region() at its end. The game never bakes.

const REGIONS_DIR: String = "res://data/regions/"
const MASK_M: float = 32.0  # land mask cell
const SHADOW_STEP_M: float = 32.0
const SHADOW_REACH_M: float = 3000.0
const SHADOW_DROP: float = 0.6  # factor = 1 - SHADOW_DROP × exp(-d / (SHADOW_K × H))
const SHADOW_K: float = 8.0
## Each direction slot marches this many rays across its width (the wind wanders that much),
## and the deepest shadow wins: a small cay still shades a point between two slots.
const SHADOW_RAYS: int = 5
const SHADOW_SPREAD_DEG: float = 22.5
## Obstacle height: the highest point of the shore's island along the upwind ray over this
## distance past the first land (a ray across a high island's middle meets its peak).
const HEIGHT_SCAN_M: float = 1200.0
const HEIGHT_STEP_M: float = 16.0
const MIN_HEIGHT_M: float = 3.0
## Palms and bush stand on the land: an island with palms is this much taller to the wind (a
## 3 m sandy cay with its palms still shades the water a few hundred metres downwind).
const CANOPY_M: float = 15.0
const SIDE_CLEAR_M: float = 1000.0  # headlands and gaps only with no land this close upwind
const SIDE_REACH_M: float = 300.0
const SIDE_STEP_M: float = 16.0
const SIDE_GAIN: float = 0.2
const SIDE_TURN_RAD: float = 0.1
const FACTOR_MIN: float = 0.4
const FACTOR_MAX: float = 1.2
const OFFSET_MAX_RAD: float = 0.2


func _init() -> void:
	var id: String = String(RegionIndex.default_id())
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--region="):
			id = a.trim_prefix("--region=")
	var path: String = REGIONS_DIR + id + ".tres"
	var r: RegionData = load(path) as RegionData
	var err: int = ERR_FILE_NOT_FOUND
	if r == null:
		push_error("no region file at " + path)
	else:
		err = bake_region(r, path)
	quit(0 if err == OK else 1)


## Bakes r's wind map from its depth and bottom images and saves r (at path) with the map path.
static func bake_region(r: RegionData, path: String) -> int:
	var t0: int = Time.get_ticks_msec()  # bake time print only
	Seabed.load_region(r, false)  # region-scale map: the region's images, not its patches
	if not Seabed.has_region():
		return ERR_FILE_NOT_FOUND
	IslandShapes.clear_cache()
	var b := WindBake.new(r)
	var data: PackedFloat32Array = b.run()
	var dir: String = REGIONS_DIR + str(r.id) + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var out: String = dir + "wind.exr"
	var img: Image = WindMap.to_image(data, b.cx, b.cy)
	var err: int = img.save_exr(ProjectSettings.globalize_path(out), false)
	if err != OK:
		push_error("bake_wind: could not write %s: %s" % [out, error_string(err)])
		return err
	r.wind_map_path = out
	err = ResourceSaver.save(r, path)
	print(
		(
			"bake_wind %s: %d x %d cells x %d directions in %.1f s"
			% [r.id, b.cx, b.cy, WindMap.DIRS, (Time.get_ticks_msec() - t0) / 1000.0]
		)
	)
	Seabed.unload()
	return err


## One bake: the land mask, then every cell for every direction.
class WindBake:
	extends RefCounted

	var r: RegionData
	var cx: int
	var cy: int
	var origin: Vector2
	var mw: int
	var mh: int
	var land := PackedByteArray()  # MASK_M cells
	var island_of := PackedInt32Array()  # nearest island index per land mask cell, -1 water
	var _height_cache: Dictionary = {}  # mask index × DIRS × SHADOW_RAYS + ray id -> H

	func _init(region: RegionData) -> void:
		r = region
		cx = roundi(r.size_m.x / WindMap.CELL_M)
		cy = roundi(r.size_m.y / WindMap.CELL_M)
		origin = r.rect().position
		mw = ceili(r.size_m.x / MASK_M)
		mh = ceili(r.size_m.y / MASK_M)

	func run() -> PackedFloat32Array:
		_build_mask()
		var out := PackedFloat32Array()
		out.resize(cx * cy * WindMap.DIRS * 3)
		for k: int in WindMap.DIRS:
			var th: float = k * WindMap.SLOT_RAD
			var n := Vector2(-cos(th), -sin(th))  # to the right of the downwind flow
			var rays: Array[Vector2] = []  # upwind unit vectors across the slot's width
			for j: int in SHADOW_RAYS:
				var a: float = th + deg_to_rad(SHADOW_SPREAD_DEG) * (j / (SHADOW_RAYS - 1.0) - 0.5)
				rays.append(Vector2(sin(a), -cos(a)))
			for y: int in cy:
				for x: int in cx:
					var c: Vector2 = origin + Vector2(x + 0.5, y + 0.5) * WindMap.CELL_M
					var v: Vector3 = _cell(c, rays, n, k)
					var i: int = ((k * cy + y) * cx + x) * 3
					out[i] = v.x
					out[i + 1] = v.y
					out[i + 2] = v.z
		return out

	## (factor, offset, lee) for the cell centred at c, wind from slot k: the deepest shadow of
	## the slot's rays, then the headland and gap terms when no land is near upwind.
	func _cell(c: Vector2, rays: Array[Vector2], n: Vector2, k: int) -> Vector3:
		if Seabed.is_land(c):
			return Vector3(1.0, 0.0, 0.0)
		var f: float = 1.0
		var nearest: float = INF
		for j: int in rays.size():
			var hit: Vector2 = _march(c, rays[j])  # (mask index, distance)
			if hit.x < 0.0:
				continue
			nearest = minf(nearest, hit.y)
			var h: float = _height(int(hit.x), rays[j], (k * SHADOW_RAYS) + j)
			f = minf(f, 1.0 - SHADOW_DROP * exp(-hit.y / (SHADOW_K * h)))
		f = clampf(f, FACTOR_MIN, FACTOR_MAX)
		var lee: float = clampf((1.0 - f) / SHADOW_DROP, 0.0, 1.0)
		if nearest < SIDE_CLEAR_M:
			return Vector3(f, 0.0, lee)
		return _sides(c, n, f, lee)

	## First land mask cell upwind of c along u within SHADOW_REACH_M: (index, distance), or
	## (-1, 0) when the ray meets none (or leaves the region first).
	func _march(c: Vector2, u: Vector2) -> Vector2:
		var steps: int = floori(SHADOW_REACH_M / SHADOW_STEP_M)
		for s: int in range(1, steps + 1):
			var d: float = s * SHADOW_STEP_M
			var mi: int = _mask_index(c + u * d)
			if mi == -2:
				break  # left the region: open sea beyond
			if mi >= 0 and land[mi] == 1:
				return Vector2(mi, d)
		return Vector2(-1.0, 0.0)

	## Headland and gap speed-up and the turn away from the nearer side.
	func _sides(c: Vector2, n: Vector2, f: float, lee: float) -> Vector3:
		var wp: float = _side_weight(c, n)
		var wm: float = _side_weight(c, -n)
		var fac: float = f * (1.0 + SIDE_GAIN * maxf(wp, wm))
		var off: float = SIDE_TURN_RAD * (wm - wp)
		return Vector3(
			clampf(fac, FACTOR_MIN, FACTOR_MAX), clampf(off, -OFFSET_MAX_RAD, OFFSET_MAX_RAD), lee
		)

	func _side_weight(c: Vector2, dir: Vector2) -> float:
		var steps: int = floori(SIDE_REACH_M / SIDE_STEP_M)
		for s: int in range(1, steps + 1):
			var dist: float = s * SIDE_STEP_M
			var mi: int = _mask_index(c + dir * dist)
			if mi >= 0 and land[mi] == 1:
				return clampf(1.0 - dist / SIDE_REACH_M, 0.0, 1.0)
		return 0.0

	## Obstacle height for a ray (index ray_id) that first meets land in mask cell mi (cached).
	func _height(mi: int, u: Vector2, ray_id: int) -> float:
		var key: int = mi * WindMap.DIRS * SHADOW_RAYS + ray_id
		if _height_cache.has(key):
			return _height_cache[key]
		var d: IslandData = r.islands[island_of[mi]]
		var start: Vector2 = _mask_centre(mi)
		var h: float = MIN_HEIGHT_M
		var steps: int = floori(HEIGHT_SCAN_M / HEIGHT_STEP_M)
		for s: int in range(0, steps + 1):
			var p: Vector2 = start + u * (s * HEIGHT_STEP_M)
			h = maxf(h, IslandShapes.height(d.type, d, p))
		if d.palm_count > 0:
			h += CANOPY_M
		_height_cache[key] = h
		return h

	## Land mask from Seabed (reefs are not land) and the nearest island of each land cell.
	func _build_mask() -> void:
		land.resize(mw * mh)
		land.fill(0)
		island_of.resize(mw * mh)
		island_of.fill(-1)
		var q: float = MASK_M * 0.25
		var offs: Array[Vector2] = [
			Vector2.ZERO, Vector2(-q, -q), Vector2(q, -q), Vector2(-q, q), Vector2(q, q)
		]
		for j: int in mh:
			for i: int in mw:
				var c: Vector2 = _mask_centre(j * mw + i)
				var is_l: bool = false
				for o: Vector2 in offs:
					if Seabed.is_land(c + o):
						is_l = true
						break
				if not is_l:
					continue
				land[j * mw + i] = 1
				island_of[j * mw + i] = _nearest_island(c)

	func _nearest_island(p: Vector2) -> int:
		var best: int = 0
		var best_d: float = INF
		for i: int in r.islands.size():
			var d: IslandData = r.islands[i]
			var dd: float = p.distance_to(d.position) - d.radius_m
			if dd < best_d:
				best_d = dd
				best = i
		return best

	func _mask_centre(mi: int) -> Vector2:
		return origin + Vector2((mi % mw) + 0.5, (mi / mw) + 0.5) * MASK_M

	## Mask index at p; -2 outside the region.
	func _mask_index(p: Vector2) -> int:
		var i: int = floori((p.x - origin.x) / MASK_M)
		var j: int = floori((p.y - origin.y) / MASK_M)
		if i < 0 or j < 0 or i >= mw or j >= mh:
			return -2
		return j * mw + i
