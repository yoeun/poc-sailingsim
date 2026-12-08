extends SceneTree
## Bakes a region's depth, bottom and shelter images from its island list (ticket 54):
##   godot --headless -s tools/bake_region.gd -- --region=tropical
## Reads res://data/regions/<id>.tres, writes res://data/regions/<id>/{depth,bottom,shelter}.png
## (and wind.exr through tools/bake_wind.gd, currents.exr through tools/bake_currents.gd),
## fills the harbour docks and the generator version and saves the region file again. Never run
## at game start: the game only reads the baked images.

const REGIONS_DIR: String = "res://data/regions/"
const SHORE_H: float = -1.5  # "shore" for the shelf distance: land, and reef flats this shallow
const SHELF_TOP_M: float = 4.0
const SHELF_DROP_M: float = 56.0
const SHELF_RUN_M: float = 1500.0
const EDGE_RUN_M: float = 600.0  # the shelf reaches the outside depth at the region edge
const ANCHOR_INNER_M: float = 60.0  # forced sand at 4-8 m inside this
const ANCHOR_BLEND_M: float = 60.0  # ... blending back to the natural bottom over this
const ANCHOR_DEPTH: Vector2 = Vector2(4.5, 7.5)
const SAND_MAX_M: float = 25.0
const WEED_MAX_M: float = 40.0
const WEED_FRACTION: float = 0.15
const REEF_BLOCK_M: float = 2.5  # coral shallower than this blocks the swell
const SHELTER_REACH_M: float = 2000.0
const SHELTER_RAYS: int = 7
const SHELTER_SPREAD_DEG: float = 30.0
const SHELTER_STEP_M: float = 20.0  # marching step; the blocker grid is pooled to this
const SHELTER_NEAR_M: float = 500.0  # full weight for a hit this close ...
const SHELTER_FAR_W: float = 0.3  # ... falling to this at SHELTER_REACH_M
const SHELTER_K: float = 0.9
const SHELTER_MIN: float = 0.1
const NONE: int = 255
const WIND_BAKE: GDScript = preload("res://tools/bake_wind.gd")
const CURRENT_BAKE: GDScript = preload("res://tools/bake_currents.gd")

var _r: RegionData
var _w: int = 0
var _h: int = 0
var _px: float = 5.0
var _origin := Vector2.ZERO
var _height := PackedFloat32Array()
var _hint := PackedByteArray()
var _carved := PackedByteArray()
var _code := PackedByteArray()


func _init() -> void:
	var id: String = "tropical"
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--region="):
			id = a.trim_prefix("--region=")
	var t0: int = Time.get_ticks_msec()
	var err: int = bake(id)
	print(
		(
			"bake_region %s: %s in %.1f s"
			% [id, error_string(err), (Time.get_ticks_msec() - t0) / 1000.0]
		)
	)
	quit(0 if err == OK else 1)


func bake(id: String) -> int:
	var path: String = REGIONS_DIR + id + ".tres"
	_r = load(path) as RegionData
	if _r == null:
		push_error("no region file at " + path)
		return ERR_FILE_NOT_FOUND
	if _r.generator_version != IslandShapes.VERSION:
		print(
			(
				"note: %s was baked with island generator %d, now %d"
				% [id, _r.generator_version, IslandShapes.VERSION]
			)
		)
	IslandShapes.clear_cache()
	_px = _r.px_m
	_w = roundi(_r.size_m.x / _px)
	_h = roundi(_r.size_m.y / _px)
	_origin = _r.rect().position
	_sample_islands()
	_apply_shelf()
	_apply_anchorages()
	_classify_bottom()
	var shelter: PackedByteArray = _bake_shelter()
	var dir: String = REGIONS_DIR + id + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	_r.depth_path = dir + "depth.png"
	_r.bottom_path = dir + "bottom.png"
	_r.shelter_path = dir + "shelter.png"
	var f := FileAccess.open(_r.depth_path, FileAccess.WRITE)
	f.store_buffer(Png16.encode(_w, _h, _depth_samples()))
	f.close()
	Image.create_from_data(_w, _h, false, Image.FORMAT_L8, _code).save_png(_r.bottom_path)
	var cells: int = roundi(_r.size_m.x / Seabed.SHELTER_CELL_M)
	Image.create_from_data(cells, cells, false, Image.FORMAT_L8, shelter).save_png(_r.shelter_path)
	_fill_docks()
	_fill_marks()
	_r.generator_version = IslandShapes.VERSION
	var err: int = ResourceSaver.save(_r, path)
	if err != OK:
		return err
	err = WIND_BAKE.bake_region(_r, path)  # ticket 22: the wind map from the new images
	if err != OK:
		return err
	return CURRENT_BAKE.bake_region(_r, path)  # ticket 39: the tidal current map


func _centre(x: int, y: int) -> Vector2:
	return _origin + Vector2((x + 0.5) * _px, (y + 0.5) * _px)


## Highest island height per pixel, with that island's bottom hint and carve flag.
func _sample_islands() -> void:
	var n: int = _w * _h
	_height.resize(n)
	_height.fill(-1e9)
	_hint.resize(n)
	_hint.fill(NONE)
	_carved.resize(n)
	_carved.fill(0)
	for d: IslandData in _r.islands:
		var s: IslandShapes.Shape = IslandShapes.shape(d)
		var reach: float = s.reach_m()
		var x0: int = maxi(0, floori((d.position.x - reach - _origin.x) / _px))
		var x1: int = mini(_w - 1, ceili((d.position.x + reach - _origin.x) / _px))
		var y0: int = maxi(0, floori((d.position.y - reach - _origin.y) / _px))
		var y1: int = mini(_h - 1, ceili((d.position.y + reach - _origin.y) / _px))
		for y: int in range(y0, y1 + 1):
			for x: int in range(x0, x1 + 1):
				var p: Vector2 = _centre(x, y)
				if p.distance_to(d.position) > reach:
					continue
				var v: Vector3 = s.sample(p)
				var i: int = y * _w + x
				if v.x > _height[i]:
					_height[i] = v.x
					_hint[i] = NONE if int(v.y) < 0 else int(v.y)
					_carved[i] = 1 if v.z > 0.5 else 0


## max(island, shelf), except where the island carves its own depth (passes, lagoons, the
## marina basin, the water around a T-head).
func _apply_shelf() -> void:
	var dist: PackedFloat32Array = _shore_distance()
	for i: int in _w * _h:
		var shelf: float = -(SHELF_TOP_M + SHELF_DROP_M * smoothstep(0.0, SHELF_RUN_M, dist[i]))
		# The shelf deepens to the outside depth at the region's edge (no step at the border).
		var x: int = i % _w
		var y: int = i / _w
		var edge: float = mini(mini(x, y), mini(_w - 1 - x, _h - 1 - y)) * _px
		var t: float = smoothstep(0.0, EDGE_RUN_M, edge)
		shelf = minf(shelf, -lerpf(Seabed.OUTSIDE_DEPTH_M, SHELF_TOP_M, t))
		if _carved[i] == 1:
			continue
		_height[i] = maxf(_height[i], shelf)  # the island's bottom hint (coral, rock) stays


## Distance (m) from every pixel to the nearest shore pixel (two-pass chamfer).
func _shore_distance() -> PackedFloat32Array:
	var big: float = 1e7
	var d := PackedFloat32Array()
	d.resize(_w * _h)
	for i: int in _w * _h:
		d[i] = 0.0 if _height[i] > SHORE_H else big
	var a: float = _px
	var b: float = _px * sqrt(2.0)
	for y: int in _h:
		for x: int in _w:
			var i: int = y * _w + x
			var v: float = d[i]
			if v == 0.0:
				continue
			if x > 0:
				v = minf(v, d[i - 1] + a)
			if y > 0:
				v = minf(v, d[i - _w] + a)
				if x > 0:
					v = minf(v, d[i - _w - 1] + b)
				if x < _w - 1:
					v = minf(v, d[i - _w + 1] + b)
			d[i] = v
	for y: int in range(_h - 1, -1, -1):
		for x: int in range(_w - 1, -1, -1):
			var i: int = y * _w + x
			var v: float = d[i]
			if v == 0.0:
				continue
			if x < _w - 1:
				v = minf(v, d[i + 1] + a)
			if y < _h - 1:
				v = minf(v, d[i + _w] + a)
				if x < _w - 1:
					v = minf(v, d[i + _w + 1] + b)
				if x > 0:
					v = minf(v, d[i + _w - 1] + b)
			d[i] = v
	return d


func _apply_anchorages() -> void:
	for an: AnchorageData in _r.anchorages:
		var reach: float = ANCHOR_INNER_M + ANCHOR_BLEND_M
		var x0: int = maxi(0, floori((an.position.x - reach - _origin.x) / _px))
		var x1: int = mini(_w - 1, ceili((an.position.x + reach - _origin.x) / _px))
		var y0: int = maxi(0, floori((an.position.y - reach - _origin.y) / _px))
		var y1: int = mini(_h - 1, ceili((an.position.y + reach - _origin.y) / _px))
		for y: int in range(y0, y1 + 1):
			for x: int in range(x0, x1 + 1):
				var r: float = _centre(x, y).distance_to(an.position)
				if r > reach:
					continue
				var i: int = y * _w + x
				var forced: float = -clampf(-_height[i], ANCHOR_DEPTH.x, ANCHOR_DEPTH.y)
				var t: float = smoothstep(ANCHOR_INNER_M, reach, r)
				_height[i] = lerpf(forced, _height[i], t)
				if r <= ANCHOR_INNER_M:
					_hint[i] = Seabed.CODE_SAND


func _classify_bottom() -> void:
	var n: int = _w * _h
	_code.resize(n)
	var weed := FastNoiseLite.new()
	weed.seed = hash(str(_r.id)) & 0x7fffffff
	weed.frequency = 0.004
	var band: PackedInt32Array = PackedInt32Array()
	var vals: PackedFloat32Array = PackedFloat32Array()
	for i: int in n:
		var hh: float = _height[i]
		if hh > 0.0:
			_code[i] = Seabed.CODE_LAND
		elif _hint[i] != NONE:
			_code[i] = _hint[i]
		else:
			_code[i] = Seabed.CODE_SAND
			if -hh > SAND_MAX_M and -hh <= WEED_MAX_M:
				band.append(i)
				var p: Vector2 = _centre(i % _w, i / _w)
				vals.append(weed.get_noise_2d(p.x, p.y))
	if band.is_empty():
		return
	var sorted: PackedFloat32Array = vals.duplicate()
	sorted.sort()
	var thr: float = sorted[clampi(
		int(sorted.size() * (1.0 - WEED_FRACTION)), 0, sorted.size() - 1
	)]
	for k: int in band.size():
		if vals[k] > thr:
			_code[band[k]] = Seabed.CODE_WEED


## 16-bit samples, big-endian: round((depth below LAT + 10 m) × 100), depth below LAT at least
## −10 m.
func _depth_samples() -> PackedByteArray:
	var amps: float = _r.datum_m()
	var out := PackedByteArray()
	out.resize(_w * _h * 2)
	for i: int in _w * _h:
		var depth_lat: float = maxf(-_height[i] - amps, -Seabed.DEPTH_OFFSET_M)
		var cm: int = clampi(roundi((depth_lat + Seabed.DEPTH_OFFSET_M) * 100.0), 0, 65535)
		out[i * 2] = cm >> 8
		out[i * 2 + 1] = cm & 0xff
	return out


## For each 64 m cell, rays 2 km upwind (prevailing ± 30°): hits on land or shallow reef shelter
## the cell (weight 1 within 500 m, falling to 0.3 at 2 km).
func _bake_shelter() -> PackedByteArray:
	var pool: int = roundi(SHELTER_STEP_M / _px)
	var gw: int = ceili(float(_w) / pool)
	var gh: int = ceili(float(_h) / pool)
	var block := PackedByteArray()
	block.resize(gw * gh)
	block.fill(0)
	for i: int in _w * _h:
		var hh: float = _height[i]
		if hh > 0.0 or (_code[i] == Seabed.CODE_CORAL and -hh < REEF_BLOCK_M):
			block[((i / _w) / pool) * gw + (i % _w) / pool] = 1
	var cells: int = roundi(_r.size_m.x / Seabed.SHELTER_CELL_M)
	var gstep: float = _px * pool
	var out := PackedByteArray()
	out.resize(cells * cells)
	var from: float = deg_to_rad(_r.prevailing_from_deg)
	var dirs: Array[Vector2] = []
	for k: int in SHELTER_RAYS:
		var a: float = (
			from
			+ deg_to_rad(lerpf(-SHELTER_SPREAD_DEG, SHELTER_SPREAD_DEG, k / (SHELTER_RAYS - 1.0)))
		)
		dirs.append(Vector2(sin(a), -cos(a)))
	var steps: int = roundi(SHELTER_REACH_M / SHELTER_STEP_M)
	for cy: int in cells:
		for cx: int in cells:
			var c: Vector2 = _origin + Vector2(cx + 0.5, cy + 0.5) * Seabed.SHELTER_CELL_M
			var sum: float = 0.0
			for dv: Vector2 in dirs:
				for s: int in range(0, steps + 1):
					var q: Vector2 = c + dv * (s * SHELTER_STEP_M) - _origin
					var gx: int = floori(q.x / gstep)
					var gy: int = floori(q.y / gstep)
					if gx < 0 or gy < 0 or gx >= gw or gy >= gh:
						break
					if block[gy * gw + gx] == 1:
						var dist: float = s * SHELTER_STEP_M
						var t: float = clampf(
							(dist - SHELTER_NEAR_M) / (SHELTER_REACH_M - SHELTER_NEAR_M), 0.0, 1.0
						)
						sum += lerpf(1.0, SHELTER_FAR_W, t)
						break
			var sh: float = clampf(1.0 - SHELTER_K * sum / SHELTER_RAYS, SHELTER_MIN, 1.0)
			out[cy * cells + cx] = roundi(sh * 255.0)
	return out


## One dock per harbour island (and per HIGH island that lists one): id <island>_dock, cargo
## and market, at the T-head the island builder makes.
func _fill_docks() -> void:
	var kept: Array[DockData] = []
	for dd: DockData in _r.docks:
		var isl: IslandData = _r.island(dd.island_id)
		if isl == null or (isl.type != IslandData.Type.HARBOR and isl.type != IslandData.Type.HIGH):
			kept.append(dd)  # Port Calder's are ticket 66's
	for d: IslandData in _r.islands:
		var hs: IslandShapes.HarborShape = IslandShapes.shape(d) as IslandShapes.HarborShape
		if hs == null or hs.dock == null or d.type == IslandData.Type.MARINA:
			continue
		var dd := DockData.new()
		dd.id = d.dock_ids[0] if not d.dock_ids.is_empty() else StringName(str(d.id) + "_dock")
		dd.island_id = d.id
		var hc: Vector3 = hs.world * hs.dock.head_center
		dd.position = Vector2(hc.x, hc.z)
		dd.heading_deg = fposmod(d.rotation_deg + d.dock_angle_deg, 360.0)
		dd.services = PackedStringArray(["cargo", "market"])
		dd.market_id = d.id
		if d.dock_ids.is_empty():
			d.dock_ids = [dd.id]
		kept.append(dd)
	_r.docks = kept


## Marks come from the island builders (ticket 66): each shape's marks() if it has one.
func _fill_marks() -> void:
	var marks: Array[MarkData] = []
	for d: IslandData in _r.islands:
		var s: IslandShapes.Shape = IslandShapes.shape(d)
		if s.has_method("marks"):
			for m: MarkData in s.call("marks"):
				marks.append(m)
	if not marks.is_empty():
		_r.marks = marks
