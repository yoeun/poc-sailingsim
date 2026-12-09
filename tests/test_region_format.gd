extends GutTest
## Ticket 43: the region index and picker, seabed patches (Seabed and the sea floor mesh), the
## sun from the region's latitude, the regional data fields, and no region id in code.

const SAMPLES: int = 100
const PATCH_ID: StringName = &"turtle_reef_wall"

var _r: RegionData
var _rng := RandomNumberGenerator.new()
var _clock: Dictionary
var _lat: float
var _lon: float
var _start_day: int


func before_all() -> void:
	_r = RegionLoader.load_region(RegionIndex.default_path())


func before_each() -> void:
	_rng.seed = 4343
	_clock = Clock.to_dict()
	_lat = GeoUtil.origin_lat_deg
	_lon = GeoUtil.origin_lon_deg
	_start_day = Clock.config.start_day_of_year
	if Seabed.region != _r or not Seabed.has_region():
		Seabed.load_region(_r)
	Seabed.tide_fn = Callable()


func after_each() -> void:
	Clock.from_dict(_clock)
	GeoUtil.origin_lat_deg = _lat
	GeoUtil.origin_lon_deg = _lon
	Clock.config.start_day_of_year = _start_day


func after_all() -> void:
	RegionLoader.clear()


func _patch() -> SeabedPatch:
	for sp: SeabedPatch in _r.patches:
		if sp.id == PATCH_ID:
			return sp
	return null


# ---------------------------------------------------------------- index and picker


func test_index_lists_the_default_region_first() -> void:
	var idx: RegionIndex = RegionIndex.main()
	assert_gt(idx.ids().size(), 0)
	assert_eq(RegionIndex.default_id(), idx.ids()[0])
	assert_eq(_r.id, RegionIndex.default_id(), "the region's file is data/regions/<id>.tres")
	for id: StringName in idx.ids():
		var r: RegionData = load(RegionIndex.path_for(id)) as RegionData
		assert_not_null(r, "region file for %s" % id)
		if r != null:
			assert_eq(r.id, id)
		assert_ne(idx.display_name(id), "", "name of %s" % id)
		assert_false(idx.display_name(id).begins_with("REGION_"), "name key translated")
		assert_false(idx.description(id).begins_with("REGION_"), "description key translated")


func test_picker_lists_every_region_in_the_index() -> void:
	var picker := RegionPicker.new()
	add_child_autofree(picker)
	var idx: RegionIndex = RegionIndex.main()
	assert_eq(picker.region_ids(), idx.unlocked_ids())
	for id: StringName in idx.ids():
		if bool(idx.entry(id).get("unlocked", true)):
			assert_has(picker.region_ids(), id)
	assert_eq(picker.selected_id(), RegionIndex.default_id())
	assert_eq(picker.selected_path(), RegionIndex.default_path())


func test_picker_steps_and_wraps() -> void:
	var idx := RegionIndex.new()
	idx.regions = [
		{"id": &"a", "name_key": "A", "description_key": "A_DESC", "unlocked": true},
		{"id": &"b", "name_key": "B", "description_key": "B_DESC", "unlocked": true},
		{"id": &"c", "name_key": "C", "description_key": "C_DESC", "unlocked": false},
	]
	var picker := RegionPicker.new()
	picker.index = idx
	add_child_autofree(picker)
	assert_eq(picker.region_ids(), [&"a", &"b"] as Array[StringName], "locked regions hidden")
	picker.step(1)
	assert_eq(picker.selected_id(), &"b")
	picker.step(1)
	assert_eq(picker.selected_id(), &"a", "wraps around")
	var ev := InputEventAction.new()
	ev.action = &"ui_left"
	ev.pressed = true
	picker._gui_input(ev)
	assert_eq(picker.selected_id(), &"b", "D-pad left steps back")


# ---------------------------------------------------------------- seabed patches


func test_region_has_the_dive_patch() -> void:
	var sp: SeabedPatch = _patch()
	assert_not_null(sp)
	if sp == null:
		return
	assert_eq(sp.kind, &"dive_site")
	assert_eq(sp.rect.size, Vector2(200, 200))
	assert_almost_eq(sp.px_m, 0.5, 1e-6)
	var reef: IslandData = _r.island(&"turtle_reef")
	assert_lt(sp.rect.get_center().distance_to(reef.position), reef.radius_m + 150.0, "on the reef")
	assert_eq(Seabed.patch_rects().size(), _r.patches.size())


func test_depth_outside_patches_matches_the_region_image() -> void:
	var rect: Rect2 = _r.rect()
	var pts: Array[Vector2] = []
	for i: int in SAMPLES:
		pts.append(
			Vector2(
				_rng.randf_range(rect.position.x, rect.end.x),
				_rng.randf_range(rect.position.y, rect.end.y)
			)
		)
	var with_patches: Array[float] = []
	for p: Vector2 in pts:
		with_patches.append(Seabed.depth(p))
	Seabed.load_region(_r, false)
	var inside: int = 0
	for i: int in SAMPLES:
		var in_patch: bool = false
		for pr: Rect2 in [_patch().rect]:
			in_patch = in_patch or pr.has_point(pts[i])
		if in_patch:
			inside += 1
			continue
		assert_eq(with_patches[i], Seabed.depth(pts[i]), "identical at %s" % pts[i])
	assert_lt(inside, SAMPLES)
	Seabed.load_region(_r)


func test_patch_depth_matches_its_image_at_pixel_centres() -> void:
	var sp: SeabedPatch = _patch()
	var png: Dictionary = Png16.decode(FileAccess.get_file_as_bytes(sp.depth_path))
	var w: int = png["w"]
	var h: int = png["h"]
	assert_eq(w, 400)
	assert_eq(h, 400)
	var s: PackedByteArray = png["samples"]
	var datum: float = _r.datum_m()
	for k: int in 300:
		var x: int = _rng.randi_range(0, w - 1)
		var y: int = _rng.randi_range(0, h - 1)
		var cm: int = (s[(y * w + x) * 2] << 8) | s[(y * w + x) * 2 + 1]
		var lat: float = cm * 0.01 - Seabed.DEPTH_OFFSET_M
		var p: Vector2 = sp.rect.position + Vector2(x + 0.5, y + 0.5) * sp.px_m
		assert_almost_eq(Seabed.depth_below_lat(p), lat, 0.01, "pixel (%d, %d)" % [x, y])
		assert_almost_eq(Seabed.depth(p), lat + datum, 0.01)


func test_just_outside_the_patch_is_the_region_image() -> void:
	var sp: SeabedPatch = _patch()
	var outside: Array[Vector2] = []
	for k: int in 40:
		var t: float = _rng.randf()
		var r: Rect2 = sp.rect
		outside.append(Vector2(lerpf(r.position.x, r.end.x, t), r.position.y - 0.1))
		outside.append(Vector2(lerpf(r.position.x, r.end.x, t), r.end.y + 0.1))
		outside.append(Vector2(r.position.x - 0.1, lerpf(r.position.y, r.end.y, t)))
		outside.append(Vector2(r.end.x + 0.1, lerpf(r.position.y, r.end.y, t)))
	var got: Array[float] = []
	var codes: Array[int] = []
	for p: Vector2 in outside:
		got.append(Seabed.depth_below_lat(p))
		codes.append(Seabed.bottom_code(p))
	Seabed.load_region(_r, false)
	for i: int in outside.size():
		assert_eq(got[i], Seabed.depth_below_lat(outside[i]))
		assert_eq(codes[i], Seabed.bottom_code(outside[i]))
	Seabed.load_region(_r)


func test_patch_blends_into_the_region_and_adds_detail() -> void:
	var sp: SeabedPatch = _patch()
	var fine: Array[float] = []
	var edge: Array[float] = []
	var pts: Array[Vector2] = []
	var coral: int = 0
	for k: int in 400:
		var r: Rect2 = sp.rect
		var p := Vector2(
			_rng.randf_range(r.position.x, r.end.x), _rng.randf_range(r.position.y, r.end.y)
		)
		pts.append(p)
		fine.append(Seabed.depth_below_lat(p))
		if Seabed.bottom_code(p) == Seabed.CODE_CORAL:
			coral += 1
	var cols: int = roundi(sp.rect.size.x / sp.px_m)
	for k: int in 100:  # pixel centres on the patch's outer row of pixels
		var x: float = sp.rect.position.x + (_rng.randi_range(0, cols - 1) + 0.5) * sp.px_m
		var p := Vector2(x, sp.rect.position.y + sp.px_m * 0.5)
		pts.append(p)
		edge.append(Seabed.depth_below_lat(p))
	Seabed.load_region(_r, false)
	var max_diff: float = 0.0
	for i: int in fine.size():
		max_diff = maxf(max_diff, absf(fine[i] - Seabed.depth_below_lat(pts[i])))
	for i: int in edge.size():
		assert_almost_eq(
			edge[i], Seabed.depth_below_lat(pts[fine.size() + i]), 0.02, "no seam at the edge"
		)
	Seabed.load_region(_r)
	assert_gt(max_diff, 0.5, "the patch has finer detail than the region image")
	assert_gt(coral, 10, "coral on the reef wall and the extra heads")


func test_seabed_mesh_builds_the_patch_at_1_m() -> void:
	var mesh := SeabedMesh.new()
	add_child_autofree(mesh)
	mesh.build_now()
	gut.p("SeabedMesh with patches: %d chunks in %.0f ms" % [mesh.chunk_count, mesh.build_ms])
	assert_lt(mesh.build_ms, 2000.0, "built in under 2 s")
	assert_eq(mesh.patch_count, _r.patches.size())
	var sp: SeabedPatch = _patch()
	var patch_mi: MeshInstance3D = mesh.get_node_or_null(^"Patch0") as MeshInstance3D
	assert_not_null(patch_mi)
	if patch_mi == null:
		return
	var arrays: Array = patch_mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: int = roundi(sp.rect.size.x / SeabedMesh.PATCH_SPACING_M) + 1
	assert_eq(verts.size(), n * n + 4 * (n - 1), "1 m grid and its skirt")
	for i: int in range(0, n * n, 97):
		var w: Vector3 = verts[i] + patch_mi.position
		var expect: float = SeabedMesh.vertex_y(Vector2(w.x, w.z))
		assert_almost_eq(w.y, expect, 0.01)
	# The region chunk under the patch leaves out its cells there.
	var full: int = 5000 + 400
	var holed: int = 0
	for c: Node in mesh.get_children():
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi == null or not mi.name.ends_with("_LOD0"):
			continue
		var tris: int = (
			(mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		)
		if tris < full:
			holed += 1
			assert_eq(tris, full - 20 * 20 * 2, "the 200 m patch's 400 cells left out")
	assert_eq(holed, 1)


## Ticket 82: the patch's floor shader reads the patch's own maps and draws its coral as solid
## heads (the map holds them); the region's chunks draw heads with rubble between.
func test_seabed_patch_material_reads_the_patch_maps() -> void:
	var mesh := SeabedMesh.new()
	add_child_autofree(mesh)
	mesh.build_now()
	var patch_mi: MeshInstance3D = mesh.get_node_or_null(^"Patch0") as MeshInstance3D
	var chunk_mi: MeshInstance3D = mesh.get_node_or_null(^"Chunk0_LOD0") as MeshInstance3D
	assert_not_null(patch_mi)
	assert_not_null(chunk_mi)
	if patch_mi == null or chunk_mi == null:
		return
	var mat: ShaderMaterial = patch_mi.material_override as ShaderMaterial
	var sp: SeabedPatch = _patch()
	assert_true(bool(mat.get_shader_parameter(&"has_map")))
	assert_eq(mat.get_shader_parameter(&"map_origin"), sp.rect.position)
	assert_almost_eq(float(mat.get_shader_parameter(&"map_px")), sp.px_m, 1e-6)
	assert_eq(float(mat.get_shader_parameter(&"coral_head_mix")), 0.0)
	var bottom_img: Image = (mat.get_shader_parameter(&"map_bottom") as Texture2D).get_image()
	var coral: int = 0
	for y: int in bottom_img.get_height():
		for x: int in bottom_img.get_width():
			var p: Vector2 = sp.rect.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * sp.px_m
			var code: int = roundi(bottom_img.get_pixel(x, y).r * 255.0)
			if code != Seabed.bottom_code(p):
				assert_eq(code, Seabed.bottom_code(p), "patch bottom pixel %d, %d" % [x, y])
				return
			if code == Seabed.CODE_CORAL:
				coral += 1
	assert_gt(coral, 10)
	var chunk_mat: ShaderMaterial = chunk_mi.material_override as ShaderMaterial
	assert_ne(chunk_mat, mat)
	assert_almost_eq(float(chunk_mat.get_shader_parameter(&"map_px")), _r.px_m, 1e-6)


## Ticket 82: every seabed_look key names a sea floor shader knob.
func test_seabed_look_keys_are_shader_uniforms() -> void:
	var names: Array[String] = []
	for u: Dictionary in SeabedMesh.SHADER.get_shader_uniform_list():
		names.append(str(u["name"]))
	assert_gt(RegionIndex.main().ids().size(), 1)
	for id: StringName in RegionIndex.main().ids():
		var path: String = RegionIndex.path_for(id)
		var r: RegionData = load(path) as RegionData
		for key: Variant in r.seabed_look:
			assert_has(names, str(key), "%s: seabed_look key %s" % [path, key])


# ---------------------------------------------------------------- the sun from the latitude


func test_sunrise_follows_the_region_latitude() -> void:
	Clock.config.start_day_of_year = 60
	RegionLoader.apply_geo(_r)
	assert_almost_eq(GeoUtil.origin_lat_deg, 15.0, 1e-6)
	var rise_15: float = SunCalc.event_hour(1, &"sunrise")
	gut.p("sunrise at 15 N, day 60: %.2f h" % rise_15)
	assert_almost_eq(rise_15, 6.0 + 10.0 / 60.0, 0.25, "near 06:10")
	var north: RegionData = _r.duplicate() as RegionData
	north.origin_lat_deg = 48.5
	north.origin_lon_deg = -120.0  # on its zone meridian: local solar time
	RegionLoader.apply_geo(north)
	var rise_48: float = SunCalc.event_hour(1, &"sunrise")
	gut.p("sunrise at 48.5 N, day 60: %.2f h" % rise_48)
	assert_gt(rise_48, rise_15 + 0.25, "later sunrise further north")
	assert_almost_eq(rise_48, 6.0 + 50.0 / 60.0, 0.25, "about 06:50 local solar time")


# ---------------------------------------------------------------- regional data


func test_water_palette_reaches_the_ocean() -> void:
	var params: Dictionary = RegionLoader.ocean_params_for(_r)
	for key: String in RegionLoader.PALETTE_KEYS:
		assert_true(_r.water_palette.has(key), key)
		assert_eq(params[key + "_color"], _r.water_palette[key])
	var other: RegionData = _r.duplicate() as RegionData
	other.water_palette = {"deep": Color.BLACK, "visibility_m": 6.0}
	params = RegionLoader.ocean_params_for(other)
	assert_eq(params["deep_color"], Color.BLACK)
	assert_false(params.has("mid_color"), "a missing key keeps the shader default")
	assert_almost_eq(float(params["visibility_m"]), 6.0, 1e-6)


func test_species_list_filters_wildlife() -> void:
	for id: String in _r.species_ids:
		assert_true(MarineLife.region_allows(StringName(id)), id)
	var saved: PackedStringArray = _r.species_ids
	_r.species_ids = PackedStringArray(["dolphin"])
	assert_true(MarineLife.region_allows(&"dolphin"))
	assert_false(MarineLife.region_allows(&"manta"))
	_r.species_ids = PackedStringArray()
	assert_true(MarineLife.region_allows(&"manta"), "empty list: every species")
	_r.species_ids = saved


func test_region_passes_come_from_data() -> void:
	var r := RegionData.new()
	r.current_passes = [{"centre": Vector2(100, -50), "into_deg": 90.0}]
	var ps: Array[Dictionary] = CurrentField.region_passes(r)
	assert_eq(ps.size(), 1)
	assert_eq(ps[0]["centre"], Vector2(100, -50))
	assert_almost_eq((ps[0]["into"] as Vector2).x, 1.0, 1e-6, "090: flooding east")
	assert_eq(CurrentField.region_passes(_r).size(), _r.current_passes.size())


func test_new_fields_have_their_defaults() -> void:
	assert_eq(_r.start_dock_id, &"port_calder_visitor", "ticket 51: a new game starts docked")
	assert_true(_r.docks.any(func(d: DockData) -> bool: return d.id == _r.start_dock_id))
	assert_true(_r.economy is EconomyConfig, "ticket 24: the region's markets")
	assert_false((_r.economy as EconomyConfig).markets.is_empty())
	assert_true(_r.traffic is TrafficFleet, "ticket 36: the fleet")
	assert_almost_eq(_r.origin_lat_deg, 15.0, 1e-6)


# ---------------------------------------------------------------- no region id in code


func test_no_code_names_a_region_id() -> void:
	var needle: String = "trop" + "ical"  # built so this file passes its own check
	var bad: Array[String] = []
	var files: Array[String] = []
	_collect_gd("res://", files)
	assert_gt(files.size(), 100)
	for path: String in files:
		if path.get_file() == "region_index.gd":
			continue
		if FileAccess.get_file_as_string(path).to_lower().contains(needle):
			bad.append(path)
	assert_eq(bad, [] as Array[String], "only the index names a region")


func _collect_gd(dir: String, out: Array[String]) -> void:
	for sub: String in DirAccess.get_directories_at(dir):
		if sub.begins_with(".") or sub in ["addons", "poc"]:
			continue
		_collect_gd(dir.path_join(sub), out)
	for f: String in DirAccess.get_files_at(dir):
		if f.get_extension() == "gd":
			out.append(dir.path_join(f))
