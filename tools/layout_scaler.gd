class_name LayoutScaler
extends RefCounted
## Ticket 100: moves a region's layout toward its centre by a plan (tools/layout_plans/*.json)
## and rewrites the region file and the satellite files that hold world positions. The CLI is
## tools/scale_region.gd; tests call run() on copies. The mapping rule is LayoutMap's; this adds
## the plan's groups, hand moves (`moves`), owner overrides (`owners`) and relative points
## (`relative`). Generated docks and marks are left alone: the bake makes them again from the
## moved islands. See docs/making-a-region.md, "Moving a layout".

const GRID_M: float = 40.0  # seabed patches stay on this grid from the region corner (ticket 43)

var region: RegionData
var plan: Dictionary
var entry: Dictionary = {}  # the layout_moves entry this run appends
var map: LayoutMap
var lines: PackedStringArray = PackedStringArray()  # the printed report
## [{file, key, from, to, owner}] for every satellite point (also filled by a dry run)
var satellite_points: Array[Dictionary] = []
var _sat_res: Dictionary = {}  # file -> Resource


## Plan JSON -> Dictionary (arrays of two numbers stay arrays; see vec()).
static func read_plan(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	return v as Dictionary if v is Dictionary else {}


static func vec(v: Variant) -> Vector2:
	if v is Vector2:
		return v as Vector2
	var a: Array = v as Array
	return Vector2(float(a[0]), float(a[1]))


## Loads the region at region_path (uncached) and computes the move; error string or "".
func prepare(region_path: String, p: Dictionary) -> String:
	plan = p
	region = (
		ResourceLoader.load(region_path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as RegionData
	)
	if region == null:
		return "no region at " + region_path
	var to: int = int(plan.get("to", 2))
	if region.layout_version >= to:
		return (
			"%s is already at layout %d (plan goes to %d): refusing to apply it twice"
			% [region.id, region.layout_version, to]
		)
	entry = _make_entry()
	map = LayoutMap.new()
	map.add_move(entry, region)
	return ""


## The whole run: prepare, map everything, report, and (unless dry_run) save the region file and
## the satellite files. `also` (res:// paths) overrides the plan's list when given (tests).
func run(region_path: String, p: Dictionary, dry_run: bool, also: Variant = null) -> String:
	var err: String = prepare(region_path, p)
	if err != "":
		return err
	var files: Array = (also as Array) if also != null else (plan.get("also", []) as Array)
	_report_islands()
	_map_region()
	_map_satellites(files)
	_report_legs()
	if dry_run:
		lines.append("dry run: nothing written")
		return ""
	region.layout_version = int(entry["to"])
	region.layout_moves.append(entry)
	if plan.has("shelf_run_m"):
		region.shelf_run_m = float(plan["shelf_run_m"])
	var e: int = ResourceSaver.save(region, region_path)
	if e != OK:
		return "saving %s: %s" % [region_path, error_string(e)]
	for f: String in _sat_res:
		err = _rewrite_text(f)
		if err != "":
			return err
	lines.append("wrote %s and %d satellite files" % [region_path, _sat_res.size()])
	return ""


## New island centres: scaled, groups moved as one by their centroid, then the plan's moves.
func _make_entry() -> Dictionary:
	var factor: float = float(plan.get("factor", 1.0))
	var c: Vector2 = vec(plan.get("centre", [0, 0]))
	var to_pos: Dictionary = {}
	for d: IslandData in region.islands:
		to_pos[String(d.id)] = c + (d.position - c) * factor
	for g: Variant in plan.get("groups", []):
		var ids: Array = g as Array
		var cen := Vector2.ZERO
		for id: Variant in ids:
			cen += region.island(StringName(str(id))).position / ids.size()
		var delta: Vector2 = c + (cen - c) * factor - cen
		for id: Variant in ids:
			to_pos[str(id)] = region.island(StringName(str(id))).position + delta
	var moves: Dictionary = plan.get("moves", {})
	for k: String in moves:
		if to_pos.has(k):
			to_pos[k] = vec(moves[k])
	var islands: Dictionary = {}
	for d: IslandData in region.islands:
		islands[String(d.id)] = {"from": d.position, "to": to_pos[String(d.id)] as Vector2}
	return {
		"to": int(plan.get("to", 2)),
		"factor": factor,
		"centre": c,
		"attach_m": float(plan.get("attach_m", 600.0)),
		"islands": islands,
	}


## Where p goes under the plan's owner override for key (an island id, "free", or the rule).
func map_keyed(key: String, p: Vector2) -> Vector2:
	var moves: Dictionary = plan.get("moves", {})
	if moves.has(key):
		return vec(moves[key])
	var owners: Dictionary = plan.get("owners", {})
	if owners.has(key):
		var o: String = str(owners[key])
		if o == "free":
			return map.scale_point(p)
		return p + map.island_delta(StringName(o))
	return map.map_point(p)


func owner_label(key: String, p: Vector2) -> String:
	if plan.get("moves", {}).has(key):
		return "moved by hand"
	var owners: Dictionary = plan.get("owners", {})
	if owners.has(key):
		return str(owners[key]) + " (plan)"
	var o: StringName = map.owner_of(p)
	return "free" if o == &"" else String(o)


func _line(what: String, a: Vector2, b: Vector2, owner: String) -> void:
	lines.append("  %-44s (%8.1f, %8.1f) -> (%8.1f, %8.1f)  %s" % [what, a.x, a.y, b.x, b.y, owner])


func _report_islands() -> void:
	lines.append("islands:")
	for d: IslandData in region.islands:
		var mv: Dictionary = entry["islands"][String(d.id)]
		var how: String = "moved by hand" if plan.get("moves", {}).has(String(d.id)) else "scaled"
		_line(String(d.id), mv["from"], mv["to"], how)
		d.position = mv["to"]
	IslandShapes.clear_cache()


func _map_region() -> void:
	lines.append("region items:")
	for a: AnchorageData in region.anchorages:
		var p: Vector2 = map_keyed(String(a.id), a.position)
		_line("anchorage " + String(a.id), a.position, p, owner_label(String(a.id), a.position))
		a.position = p
	for m: MarkData in region.marks:
		if m.generated:
			continue
		var p: Vector2 = map_keyed(String(m.id), m.position)
		_line("mark " + String(m.id), m.position, p, owner_label(String(m.id), m.position))
		m.position = p
	for dd: DockData in region.docks:  # docks the bake keeps (atolls, cays) are not regenerated
		var isl: IslandData = region.island(dd.island_id)
		if isl != null and isl.type != IslandData.Type.ATOLL and isl.type != IslandData.Type.CAY:
			continue
		var p: Vector2 = map_keyed(String(dd.id), dd.position)
		_line("dock " + String(dd.id), dd.position, p, owner_label(String(dd.id), dd.position))
		dd.position = p
	var sp: Vector2 = map_keyed("start_position", region.start_position)
	_line(
		"start_position",
		region.start_position,
		sp,
		owner_label("start_position", region.start_position)
	)
	region.start_position = sp
	for i: int in region.current_passes.size():
		var jet: Dictionary = region.current_passes[i]
		var key: String = "current_passes/%d" % i
		var c: Vector2 = jet["centre"]
		var p: Vector2 = map_keyed(key, c)
		_line("%s %s" % [key, str(jet.get("name", ""))], c, p, owner_label(key, c))
		jet["centre"] = p
	for patch: SeabedPatch in region.patches:
		var key: String = String(patch.id)
		var c: Vector2 = patch.rect.get_center()
		var moved: Vector2 = patch.rect.position + (map_keyed(key, c) - c)
		var corner: Vector2 = region.rect().position
		var snapped: Vector2 = corner + ((moved - corner) / GRID_M).round() * GRID_M
		_line("patch " + key, patch.rect.position, snapped, owner_label(key, c))
		patch.rect.position = snapped


## Every Vector2 in the satellite files, by "<file>#<key path>".
func _map_satellites(files: Array) -> void:
	satellite_points.clear()
	_sat_res.clear()
	var found: Array[Dictionary] = []
	for f: Variant in files:
		var path: String = str(f)
		var res: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if res == null:
			lines.append("  missing satellite file " + path)
			continue
		_sat_res[path] = res
		for prop: Dictionary in res.get_property_list():
			if int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
				continue
			var name: String = prop["name"]
			_collect(found, path, name, res.get(name))
	var olds: Dictionary = {}  # "<file>#<key>" -> old position
	for it: Dictionary in found:
		olds[it["id"]] = it["from"]
	var rel: Dictionary = plan.get("relative", {})
	lines.append("satellite files:")
	for it: Dictionary in found:
		var id: String = it["id"]
		var p: Vector2 = it["from"]
		var to: Vector2
		var owner: String
		if rel.has(id) and olds.has(str(rel[id])):
			var ref_id: String = str(rel[id])
			var ref_old: Vector2 = olds[ref_id]
			to = p + (map_keyed(ref_id, ref_old) - ref_old)
			owner = "relative to " + ref_id.get_slice("#", 1)
		else:
			to = map_keyed(id, p)
			owner = owner_label(id, p)
		_line(id.trim_prefix("res://data/"), p, to, owner)
		satellite_points.append({"id": id, "from": p, "to": to, "owner": owner})


func _collect(out: Array[Dictionary], file: String, key: String, v: Variant) -> void:
	if v is Vector2:
		out.append({"id": file + "#" + key, "from": v})
	elif v is Dictionary:
		var d: Dictionary = v
		var keys: Array = d.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
		for k: Variant in keys:
			_collect(out, file, key + "/" + str(k), d[k])
	elif v is Array:
		var a: Array = v
		for i: int in a.size():
			_collect(out, file, key + "/" + str(i), a[i])


## Straight-line legs between cargo docks on different islands (each dock moves with its island).
func _report_legs() -> void:
	lines.append("legs (straight line between cargo docks):")
	for row: Dictionary in legs(region, map):
		lines.append(
			(
				"  %-20s - %-20s %5.2f nm -> %5.2f nm  (%4.1f min at 6 kn)"
				% [row["a"], row["b"], row["old_nm"], row["new_nm"], row["min_6kn"]]
			)
		)


## [{a, b, old_nm, new_nm, min_6kn}] for every pair of cargo docks on different islands; m
## maps the region's dock positions (identity map: the region as it stands).
static func legs(r: RegionData, m: LayoutMap) -> Array[Dictionary]:
	var cargo: Array[DockData] = []
	for dd: DockData in r.docks:
		if dd.services.has("cargo"):
			cargo.append(dd)
	var out: Array[Dictionary] = []
	for i: int in cargo.size():
		for j: int in range(i + 1, cargo.size()):
			var a: DockData = cargo[i]
			var b: DockData = cargo[j]
			if a.island_id == b.island_id:
				continue
			var pa: Vector2 = a.position + m.island_delta(a.island_id)
			var pb: Vector2 = b.position + m.island_delta(b.island_id)
			var nm: float = pa.distance_to(pb) / 1852.0
			(
				out
				. append(
					{
						"a": String(a.id),
						"b": String(b.id),
						"old_nm": a.position.distance_to(b.position) / 1852.0,
						"new_nm": nm,
						"min_6kn": nm / 6.0 * 60.0,
					}
				)
			)
	return out


## Satellite files are rewritten as text (loading them compiles lesson checkers that need the
## game's autoloads; saving such a resource could drop its fields): every Vector2(x, y) literal
## takes the new position of the first not yet used point of the same value.
func _rewrite_text(path: String) -> String:
	var text: String = FileAccess.get_file_as_string(path)
	if text == "":
		return "cannot read " + path
	var todo: Array[Dictionary] = []
	for it: Dictionary in satellite_points:
		if (it["id"] as String).begins_with(path + "#"):
			todo.append(it)
	var re := RegEx.create_from_string("Vector2\\(\\s*(-?[0-9.e+-]+)\\s*,\\s*(-?[0-9.e+-]+)\\s*\\)")
	var out: String = ""
	var at: int = 0
	for m: RegExMatch in re.search_all(text):
		var v := Vector2(float(m.get_string(1)), float(m.get_string(2)))
		out += text.substr(at, m.get_start() - at)
		var lit: String = m.get_string()
		for k: int in todo.size():
			if (todo[k]["from"] as Vector2).distance_to(v) < 1e-3:
				var to: Vector2 = todo[k]["to"]
				lit = "Vector2(%s, %s)" % [_num(to.x), _num(to.y)]
				todo.remove_at(k)
				break
		out += lit
		at = m.get_end()
	out += text.substr(at)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "cannot write " + path
	f.store_string(out)
	f.close()
	return ""


static func _num(x: float) -> String:
	var r: float = snappedf(x, 0.01)
	return str(int(r)) if is_equal_approx(r, roundf(r)) else str(r)
