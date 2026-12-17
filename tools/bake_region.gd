extends SceneTree
## Bakes a region's depth, bottom and shelter images from its island list (#79):
##   godot --headless -s tools/bake_region.gd -- --region=<id>
## (no --region: the first region in data/regions/index.tres). Reads res://data/regions/<id>.tres,
## writes res://data/regions/<id>/{depth,bottom,shelter}.png, each seabed patch's images in
## <id>/patches/ (#73), swell_shelter.png through tools/bake_swell.gd (#118), wind.exr through
## tools/bake_wind.gd and currents.exr through
## tools/bake_currents.gd; fills the harbour docks and the generator version and saves the region
## file again. Every PNG gets a "keep" .import file (the game reads the bytes). Run the Godot
## import afterwards so the game sees new files. Never run at game start: the game only reads the
## baked images.

const REGIONS_DIR: String = "res://data/regions/"
const SHORE_H: float = -1.5  # "shore" for the shelf distance: land, and reef flats this shallow
const EDGE_RUN_M: float = 600.0  # the shelf reaches the outside depth at the region edge
const ANCHOR_INNER_M: float = 60.0  # forced sand at 4-8 m inside this
const ANCHOR_BLEND_M: float = 60.0  # ... blending back to the natural bottom over this
const ANCHOR_DEPTH: Vector2 = Vector2(4.5, 7.5)
const SAND_MAX_M: float = 25.0
const COLD_SAND_MAX_M: float = 15.0  # cold water: mud below this (RegionData.cold_water)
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
const PATCH_BLEND_M: float = 20.0  # a patch fades into the region's images over this at its edge
const HEAD_DEPTH_M: Vector2 = Vector2(3.0, 25.0)  # coral heads grow where the floor is this deep
const HEAD_HEIGHT_M: Vector2 = Vector2(0.8, 2.2)
const HEAD_RADIUS_M: Vector2 = Vector2(1.5, 4.0)
const HEAD_MIN_DEPTH_M: float = 1.5  # a head's top stays at least this deep (below LAT)
const HEAD_CORAL_M: float = 0.25  # coral where a head rises more than this
const KEEP_IMPORT: String = '[remap]\n\nimporter="keep"\n'
const WIND_BAKE: GDScript = preload("res://tools/bake_wind.gd")
const SWELL_BAKE: GDScript = preload("res://tools/bake_swell.gd")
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
var _shelf := PackedFloat32Array()


func _init() -> void:
	var id: String = String(RegionIndex.default_id())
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
	IslandShapes.set_high_water(_r.datum_m())  # #91: quays and decks above the highest tide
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
	_write_png16(_r.depth_path, _w, _h, _depth_samples())
	_write_png8(_r.bottom_path, _w, _h, _code)
	var cells: int = roundi(_r.size_m.x / Seabed.SHELTER_CELL_M)
	_write_png8(_r.shelter_path, cells, cells, shelter)
	_bake_patches(dir)
	_fill_docks()
	_fill_marks()
	_r.generator_version = IslandShapes.VERSION
	var err: int = SWELL_BAKE.bake_region(_r)  # #118: from the new images, docks and moorings
	if err != OK:
		return err
	_r.swell_shelter_path = SWELL_BAKE.path_for(_r)
	err = ResourceSaver.save(_r, path)
	if err != OK:
		return err
	err = WIND_BAKE.bake_region(_r, path)  # #54: the wind map from the new images
	if err != OK:
		return err
	return CURRENT_BAKE.bake_region(_r, path)  # #69: the tidal current map


static func _write_png16(path: String, w: int, h: int, samples: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(Png16.encode(w, h, samples))
	f.close()
	_keep_import(path)


static func _write_png8(path: String, w: int, h: int, bytes: PackedByteArray) -> void:
	Image.create_from_data(w, h, false, Image.FORMAT_L8, bytes).save_png(path)
	_keep_import(path)


## The region images are read as bytes (Png16, Image.load_png_from_buffer): imported as "keep".
static func _keep_import(path: String) -> void:
	var imp: String = path + ".import"
	if FileAccess.file_exists(imp):
		return
	var f := FileAccess.open(imp, FileAccess.WRITE)
	f.store_string(KEEP_IMPORT)
	f.close()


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
	_shelf.resize(_w * _h)
	for i: int in _w * _h:
		var shelf: float = -(
			_r.shelf_top_m + _r.shelf_drop_m * smoothstep(0.0, _r.shelf_run_m, dist[i])
		)
		# The shelf deepens to the outside depth at the region's edge (no step at the border).
		var x: int = i % _w
		var y: int = i / _w
		var edge: float = mini(mini(x, y), mini(_w - 1 - x, _h - 1 - y)) * _px
		var t: float = smoothstep(0.0, EDGE_RUN_M, edge)
		shelf = minf(shelf, -lerpf(Seabed.OUTSIDE_DEPTH_M, _r.shelf_top_m, t))
		_shelf[i] = shelf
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
			if _r.cold_water and _code[i] == Seabed.CODE_CORAL:
				_code[i] = Seabed.CODE_ROCK
		elif _r.cold_water:
			_code[i] = Seabed.CODE_MUD if -hh > COLD_SAND_MAX_M else Seabed.CODE_SAND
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
	var lat := PackedFloat64Array()
	lat.resize(_w * _h)
	for i: int in _w * _h:
		lat[i] = -_height[i] - amps
	return _encode_depth(lat)


static func _encode_depth(depth_lat: PackedFloat64Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(depth_lat.size() * 2)
	for i: int in depth_lat.size():
		var d: float = maxf(depth_lat[i], -Seabed.DEPTH_OFFSET_M)
		var cm: int = clampi(roundi((d + Seabed.DEPTH_OFFSET_M) * 100.0), 0, 65535)
		out[i * 2] = cm >> 8
		out[i * 2 + 1] = cm & 0xff
	return out


## Issue #73: each SeabedPatch's depth and bottom images at its px_m. The island shapes are
## sampled at the patch's own pixels (the regional shelf and anchorages as in the region's
## images), faded into the region's images over PATCH_BLEND_M at the patch edge, plus the patch's
## extra coral heads.
func _bake_patches(dir: String) -> void:
	if _r.patches.is_empty():
		return
	Seabed.load_region(_r, false)  # the region's images just written: the blend target
	var pdir: String = dir + "patches/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(pdir))
	for sp: SeabedPatch in _r.patches:
		var t0: int = Time.get_ticks_msec()
		var pw: int = roundi(sp.rect.size.x / sp.px_m)
		var ph: int = roundi(sp.rect.size.y / sp.px_m)
		var heads: Array[Vector4] = _coral_heads(sp)
		var lat := PackedFloat64Array()
		lat.resize(pw * ph)
		var codes := PackedByteArray()
		codes.resize(pw * ph)
		for y: int in ph:
			for x: int in pw:
				var p: Vector2 = sp.rect.position + Vector2(x + 0.5, y + 0.5) * sp.px_m
				var e: Vector2 = p - sp.rect.position
				var edge: float = minf(
					minf(e.x, e.y), minf(sp.rect.size.x - e.x, sp.rect.size.y - e.y)
				)
				var w: float = smoothstep(0.0, PATCH_BLEND_M, edge)
				var fine: Vector2 = _fine_sample(p)  # (depth below LAT, bottom code)
				var base: float = Seabed.depth_below_lat(p)
				var d: float = lerpf(base, fine.x, w)
				var rise: float = 0.0
				for hd: Vector4 in heads:
					var q: float = p.distance_squared_to(Vector2(hd.x, hd.y))
					rise += hd.z * exp(-q / (hd.w * hd.w))
				rise = minf(rise * w, maxf(d - HEAD_MIN_DEPTH_M, 0.0))
				var i: int = y * pw + x
				lat[i] = d - rise
				var code: int = int(fine.y) if w >= 0.5 else Seabed.bottom_code(p)
				if rise > HEAD_CORAL_M and code != Seabed.CODE_LAND:
					code = Seabed.CODE_CORAL
				codes[i] = code
		sp.depth_path = pdir + str(sp.id) + "_depth.png"
		sp.bottom_path = pdir + str(sp.id) + "_bottom.png"
		_write_png16(sp.depth_path, pw, ph, _encode_depth(lat))
		_write_png8(sp.bottom_path, pw, ph, codes)
		print("patch %s: %d x %d px in %d ms" % [sp.id, pw, ph, Time.get_ticks_msec() - t0])
	Seabed.unload()


## (x, z, height, radius) of the patch's extra coral heads, seeded by its id, on floor
## HEAD_DEPTH_M deep and clear of the blend band.
func _coral_heads(sp: SeabedPatch) -> Array[Vector4]:
	var out: Array[Vector4] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(_r.id) + "/" + str(sp.id)) & 0x7fffffff
	var inner: Rect2 = sp.rect.grow(-PATCH_BLEND_M)
	var tries: int = 0
	while out.size() < sp.coral_heads and tries < sp.coral_heads * 30:
		tries += 1
		var p := Vector2(
			rng.randf_range(inner.position.x, inner.end.x),
			rng.randf_range(inner.position.y, inner.end.y)
		)
		var d: float = _fine_sample(p).x
		if d < HEAD_DEPTH_M.x or d > HEAD_DEPTH_M.y:
			continue
		var h: float = rng.randf_range(HEAD_HEIGHT_M.x, HEAD_HEIGHT_M.y)
		out.append(Vector4(p.x, p.y, h, rng.randf_range(HEAD_RADIUS_M.x, HEAD_RADIUS_M.y)))
	return out


## The region bake at one point (any resolution): (depth below LAT, bottom code). The island
## shapes, the shelf (bilinear from the bake's shelf grid), the anchorages' forced sand; weed
## comes from the region's image.
func _fine_sample(p: Vector2) -> Vector2:
	var h: float = -1e9
	var hint: int = NONE
	var carved: bool = false
	for d: IslandData in _r.islands:
		var s: IslandShapes.Shape = IslandShapes.shape(d)
		if p.distance_to(d.position) > s.reach_m():
			continue
		var v: Vector3 = s.sample(p)
		if v.x > h:
			h = v.x
			hint = NONE if int(v.y) < 0 else int(v.y)
			carved = v.z > 0.5
	if not carved:
		h = maxf(h, _grid_bilinear(_shelf, p))
	for an: AnchorageData in _r.anchorages:
		var r: float = p.distance_to(an.position)
		if r > ANCHOR_INNER_M + ANCHOR_BLEND_M:
			continue
		var forced: float = -clampf(-h, ANCHOR_DEPTH.x, ANCHOR_DEPTH.y)
		h = lerpf(forced, h, smoothstep(ANCHOR_INNER_M, ANCHOR_INNER_M + ANCHOR_BLEND_M, r))
		if r <= ANCHOR_INNER_M:
			hint = Seabed.CODE_SAND
	var code: int = Seabed.CODE_LAND
	if h <= 0.0:
		code = hint if hint != NONE else Seabed.bottom_code(p)
		if code == Seabed.CODE_LAND:
			code = Seabed.CODE_SAND
	return Vector2(-h - _r.datum_m(), code)


## Bilinear between pixel centres of one of the bake's full-size grids.
func _grid_bilinear(g: PackedFloat32Array, p: Vector2) -> float:
	var fx: float = clampf((p.x - _origin.x) / _px - 0.5, 0.0, _w - 1.0)
	var fy: float = clampf((p.y - _origin.y) / _px - 0.5, 0.0, _h - 1.0)
	var x0: int = mini(floori(fx), _w - 1)
	var y0: int = mini(floori(fy), _h - 1)
	var x1: int = mini(x0 + 1, _w - 1)
	var y1: int = mini(y0 + 1, _h - 1)
	var a: float = lerpf(g[y0 * _w + x0], g[y0 * _w + x1], fx - x0)
	var b: float = lerpf(g[y1 * _w + x0], g[y1 * _w + x1], fx - x0)
	return lerpf(a, b, fy - y0)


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


## One dock per harbour island (and per HIGH, ROCKY_FIR or FJORD island that lists one): id
## <island>_dock, cargo and market, at the T-head the island builder makes. A marina town gets
## three (#91): <island>_cargo (cargo, market), <island>_fuel (fuel, repair) and
## <island>_visitor (its free slips). A filled dock keeps the services and market the region file
## gave it.
func _fill_docks() -> void:
	var kept: Array[DockData] = []
	var old: Dictionary = {}  # id -> DockData
	for dd: DockData in _r.docks:
		old[dd.id] = dd
		var isl: IslandData = _r.island(dd.island_id)
		if isl == null or isl.type == IslandData.Type.ATOLL or isl.type == IslandData.Type.CAY:
			kept.append(dd)
	for d: IslandData in _r.islands:
		var hs: IslandShapes.Shape = IslandShapes.shape(d)
		if d.type == IslandData.Type.MARINA:
			var ids: Array[StringName] = []
			for md: DockData in MarinaBuilder.docks(hs as IslandShapes.MarinaShape):
				var prev_m: DockData = old.get(md.id) as DockData
				if prev_m != null:
					md.services = prev_m.services
					md.market_id = prev_m.market_id
				md.berths.clear()  # filled at load by the builder
				kept.append(md)
				ids.append(md.id)
			d.dock_ids = ids
			continue
		var dock: DockBuilder = hs.dock_builder()
		if dock == null:
			continue
		var dd := DockData.new()
		dd.id = d.dock_ids[0] if not d.dock_ids.is_empty() else StringName(str(d.id) + "_dock")
		dd.island_id = d.id
		var hc: Vector3 = hs.world * dock.head_center
		dd.position = Vector2(hc.x, hc.z)
		dd.heading_deg = hs.dock_heading_deg()
		dd.services = PackedStringArray(["cargo", "market"])
		dd.market_id = d.id
		var prev: DockData = old.get(dd.id) as DockData
		if prev != null:
			dd.services = prev.services
			dd.market_id = prev.market_id
		if d.dock_ids.is_empty():
			d.dock_ids = [dd.id]
		kept.append(dd)
	_r.docks = kept


## Marks (#91): the hand-listed ones in the region file stay; every generated one is made
## again by MarkPlacer from the islands, plus the day beacons it finds in the new images.
func _fill_marks() -> void:
	var marks: Array[MarkData] = []
	for m: MarkData in _r.marks:
		if not m.generated:
			marks.append(m)
	for d: IslandData in _r.islands:
		var mine: Array[MarkData] = MarkPlacer.marks_for(d, _r)
		marks.append_array(mine)
		var ids: Array[StringName] = []
		for m: MarkData in mine:
			ids.append(m.id)
		d.mark_ids = ids
	Seabed.load_region(_r, false)  # the images just written
	var beacons: Array[MarkData] = MarkPlacer.day_beacons(
		_r,
		func(p: Vector2) -> float: return Seabed.depth_below_lat(p),
		func(p: Vector2) -> int: return Seabed.bottom(p)
	)
	# #17: the route buoys on the main routes (printed with each route's clearance).
	var rm := RouteMarks.new()
	var cfg := load(RouteMarks.CONFIG_PATH) as EncounterConfig
	var routes: Array[Dictionary] = rm.main_routes(_r, cfg.route_max_nm, cfg.route_shore_clear_m)
	print("main routes: %d\n%s" % [routes.size(), RouteMarks.describe(routes)])
	var route: Array[MarkData] = rm.marks(_r)
	Seabed.unload()
	marks.append_array(beacons)
	marks.append_array(route)
	_r.marks = marks
	print(
		"marks: %d (%d day beacons, %d route buoys)" % [marks.size(), beacons.size(), route.size()]
	)
