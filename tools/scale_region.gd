extends SceneTree
## Issue #114: move a region's layout by a plan (docs/making-a-region.md, "Moving a layout"):
##   godot --headless --path . -s tools/scale_region.gd -- --region=<id> \
##       --plan=res://tools/layout_plans/<id>_v2.json [--dry-run]
## prints every old -> new position with its owner, the leg table and the gap check, then
## rewrites the region file and the plan's satellite files (not with --dry-run). Refuses to run
## when the region is already at the plan's layout. Re-bake afterwards (tools/bake_region.gd).
##   ... -s tools/scale_region.gd -- --region=<id> --plan=<plan> --check
## checks the region as it stands, with its baked images: gaps, jets, the depth at every dock
## entrance, the wind at the entrances and anchorages, the deep middle of every main route.


func _init() -> void:
	var id: String = String(RegionIndex.default_id())
	var plan_path: String = ""
	var dry: bool = false
	var check: bool = false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--region="):
			id = a.trim_prefix("--region=")
		elif a.begins_with("--plan="):
			plan_path = a.trim_prefix("--plan=")
		elif a == "--dry-run":
			dry = true
		elif a == "--check":
			check = true
	var plan: Dictionary = LayoutScaler.read_plan(plan_path)
	if plan.is_empty():
		push_error("no plan at '%s'" % plan_path)
		quit(1)
		return
	var path: String = "res://data/regions/%s.tres" % id
	var ok: bool = check_region(path, plan) if check else scale(path, plan, dry)
	quit(0 if ok else 1)


func scale(path: String, plan: Dictionary, dry: bool) -> bool:
	var sc := LayoutScaler.new()
	var err: String = sc.run(path, plan, dry)
	for l: String in sc.lines:
		print(l)
	if err != "":
		push_error(err)
		return false
	return print_layout_checks(sc.region, plan)


func check_region(path: String, plan: Dictionary) -> bool:
	var r: RegionData = load(path) as RegionData
	var ok: bool = print_layout_checks(r, plan)
	Seabed.load_region(r, false)
	print("dock entrances (water at chart datum within %d m):" % LayoutChecks.ENTRANCE_R_M)
	for row: Dictionary in LayoutChecks.entrance_depth_rows(r):
		print("  %-24s %6.1f m  %s" % [row["id"], row["min_depth_m"], _ok(row)])
		ok = ok and bool(row["ok"])
	print("wind factor at the prevailing wind (%03d):" % roundi(r.prevailing_from_deg))
	for row: Dictionary in LayoutChecks.wind_rows(r, plan):
		print("  %-24s %5.2f (need %4.2f)  %s" % [row["id"], row["factor"], row["need"], _ok(row)])
		ok = ok and bool(row["ok"])
	print("main routes, deepest middle point at least %d m from land:" % LayoutChecks.ROUTE_LAND_M)
	for row: Dictionary in LayoutChecks.deep_route_rows(r):
		var at: Vector2 = row["at"]
		print(
			(
				"  %-20s - %-20s %4.2f nm  %5.1f m at (%.0f, %.0f)  %s"
				% [row["a"], row["b"], row["nm"], row["deepest_m"], at.x, at.y, verdict(row, plan)]
			)
		)
		if plan.get("deep_routes", false):  # only the deep-channel plans promise it
			ok = ok and bool(row["ok"])
	print("legs:")
	for row: Dictionary in LayoutScaler.legs(r, LayoutMap.new()):
		print(
			(
				"  %-20s - %-20s %5.2f nm  (%4.1f min at 6 kn)"
				% [row["a"], row["b"], row["new_nm"], row["min_6kn"]]
			)
		)
	Seabed.unload()
	print("CHECK " + ("OK" if ok else "FAILED"))
	return ok


static func print_layout_checks(r: RegionData, plan: Dictionary) -> bool:
	var ok: bool = true
	var fp: Dictionary = LayoutChecks.footprints(r)
	print(
		(
			"gap check (water between footprints, land + under %d m at chart datum):"
			% LayoutChecks.SHALLOW_M
		)
	)
	for row: Dictionary in LayoutChecks.gap_rows(r, plan, fp):
		var rng: String = (
			">= %d" % roundi(row["min_m"])
			if is_inf(row["max_m"])
			else "%d-%d" % [roundi(row["min_m"]), roundi(row["max_m"])]
		)
		print(
			"  %-14s - %-14s %7.0f m  (%s)  %s" % [row["a"], row["b"], row["gap_m"], rng, _ok(row)]
		)
		ok = ok and bool(row["ok"])
	print("current jets:")
	for row: Dictionary in LayoutChecks.jet_rows(r, fp):
		var c: Vector2 = row["centre"]
		var what: String = (
			"off centre %.0f m (width %.0f m)" % [row["offset_m"], row["width_m"]]
			if row.has("offset_m")
			else "land %.0f m away" % row["clear_m"]
		)
		if row.has("suggest"):
			var sg: Vector2 = row["suggest"]
			what += "; nearest clear point (%.0f, %.0f)" % [sg.x, sg.y]
		print("  %d %-14s (%.0f, %.0f) %s  %s" % [row["i"], row["name"], c.x, c.y, what, _ok(row)])
		ok = ok and bool(row["ok"])
	return ok


## A deep route's verdict: only plans with deep_routes promise the 50 m.
static func verdict(row: Dictionary, plan: Dictionary) -> String:
	return _ok(row) if plan.get("deep_routes", false) else "(not promised)"


static func _ok(row: Dictionary) -> String:
	return "ok" if bool(row["ok"]) else "FAIL"
