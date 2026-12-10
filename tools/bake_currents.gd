extends SceneTree
## Bakes a region's tidal current map (ticket 39):
##   godot --headless -s tools/bake_currents.gd -- --region=<id>
## (no --region: the first region in data/regions/index.tres).
## Reads res://data/regions/<id>.tres and its baked bottom image, writes
## res://data/regions/<id>/currents.exr (CurrentField's layout: the current at peak flood, m/s)
## and sets the region's current_map_path. tools/bake_region.gd calls bake_region() at its end.
## The numbers come from the region file (RegionData.current_*). The game never bakes.

const REGIONS_DIR: String = "res://data/regions/"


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


## Bakes r's current map from its bottom image and islands and saves r (at path) with the path.
static func bake_region(r: RegionData, path: String) -> int:
	var t0: int = Time.get_ticks_msec()  # bake time print only
	Seabed.load_region(r, false)  # region-scale map: the region's images, not its patches
	if not Seabed.has_region():
		return ERR_FILE_NOT_FOUND
	IslandShapes.clear_cache()
	var cx: int = roundi(r.size_m.x / CurrentField.CELL_M)
	var cy: int = roundi(r.size_m.y / CurrentField.CELL_M)
	var data: PackedFloat32Array = bake_data(r, cx, cy)
	var dir: String = REGIONS_DIR + str(r.id) + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var out: String = dir + "currents.exr"
	var img: Image = CurrentField.to_image(data, cx, cy)
	var err: int = img.save_exr(ProjectSettings.globalize_path(out), false)
	if err != OK:
		push_error("bake_currents: could not write %s: %s" % [out, error_string(err)])
		return err
	r.current_map_path = out
	err = ResourceSaver.save(r, path)
	print(
		(
			"bake_currents %s: %d x %d cells in %.1f s"
			% [r.id, cx, cy, (Time.get_ticks_msec() - t0) / 1000.0]
		)
	)
	Seabed.unload()
	return err


## The field (CurrentField layout) for r with Seabed holding r's maps.
static func bake_data(r: RegionData, cx: int, cy: int) -> PackedFloat32Array:
	var cell: float = CurrentField.CELL_M
	var origin: Vector2 = r.rect().position
	var dist: PackedFloat32Array = _land_distance(origin, cx, cy, cell)
	var ta: float = deg_to_rad(r.current_flood_toward_deg)
	var flood := Vector2(sin(ta), -cos(ta))
	var passes: Array[Dictionary] = CurrentField.atoll_passes(r) + CurrentField.region_passes(r)
	for ps: Dictionary in passes:  # each jet's speed and size (the region's unless it has its own)
		var sig: float = float(ps.get("sigma_m", r.current_pass_sigma_m))
		var alo: float = float(ps.get("along_m", r.current_pass_along_m))
		ps["mps"] = float(ps.get("mps", r.current_pass_mps))
		ps["reach"] = 4.0 * maxf(alo, sig)
		ps["s2"] = 2.0 * sig * sig
		ps["a2"] = 2.0 * alo * alo
	# Ticket 100: the slow, wide channel jets first, so a fast narrows jet keeps its full speed
	# where they overlap (the islands moved closer, a channel jet now reaches Cedar Pass).
	passes.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return float(a["mps"]) < float(b["mps"])
	)
	var out := PackedFloat32Array()
	out.resize(cx * cy * 2)
	for y: int in cy:
		for x: int in cx:
			var i: int = y * cx + x
			if dist[i] <= 0.0:
				continue  # land
			var p: Vector2 = origin + Vector2(x + 0.5, y + 0.5) * cell
			var v: Vector2
			if CurrentField.in_lagoon(r, p):
				v = flood * r.current_lagoon_mps
			else:
				var fade: float = clampf(dist[i] / maxf(r.current_land_fade_m, 1.0), 0.0, 1.0)
				v = flood * r.current_flood_mps * fade
			for ps: Dictionary in passes:
				var q: Vector2 = p - (ps["centre"] as Vector2)
				if q.length() > float(ps["reach"]):
					continue
				var into: Vector2 = ps["into"]
				var along: float = q.dot(into)
				var across: float = q.dot(Vector2(-into.y, into.x))
				var g: float = exp(
					-across * across / float(ps["s2"]) - along * along / float(ps["a2"])
				)
				v = v * (1.0 - g) + into * float(ps["mps"]) * g
			out[i * 2] = v.x
			out[i * 2 + 1] = v.y
	return out


## Distance (m) from every cell centre to the nearest land cell (two-pass chamfer); 0 on land.
static func _land_distance(origin: Vector2, cx: int, cy: int, cell: float) -> PackedFloat32Array:
	var big: float = 1e7
	var d := PackedFloat32Array()
	d.resize(cx * cy)
	for y: int in cy:
		for x: int in cx:
			var p: Vector2 = origin + Vector2(x + 0.5, y + 0.5) * cell
			d[y * cx + x] = 0.0 if Seabed.bottom_code(p) == Seabed.CODE_LAND else big
	var a: float = cell
	var b: float = cell * sqrt(2.0)
	for y: int in cy:
		for x: int in cx:
			var i: int = y * cx + x
			var v: float = d[i]
			if v == 0.0:
				continue
			if x > 0:
				v = minf(v, d[i - 1] + a)
			if y > 0:
				v = minf(v, d[i - cx] + a)
				if x > 0:
					v = minf(v, d[i - cx - 1] + b)
				if x < cx - 1:
					v = minf(v, d[i - cx + 1] + b)
			d[i] = v
	for y: int in range(cy - 1, -1, -1):
		for x: int in range(cx - 1, -1, -1):
			var i: int = y * cx + x
			var v: float = d[i]
			if v == 0.0:
				continue
			if x < cx - 1:
				v = minf(v, d[i + 1] + a)
			if y < cy - 1:
				v = minf(v, d[i + cx] + a)
				if x < cx - 1:
					v = minf(v, d[i + cx + 1] + b)
				if x > 0:
					v = minf(v, d[i + cx - 1] + b)
			d[i] = v
	return d
