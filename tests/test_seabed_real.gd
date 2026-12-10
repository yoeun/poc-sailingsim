extends GutTest
## Issue #79: the real Seabed reads the baked depth, bottom and shelter images, and the
## SeabedMesh matches it.

const COPY_DIR: String = "user://test_seabed_real/"

var _r: RegionData
var _samples := PackedByteArray()  # depth image, big-endian
var _w: int = 0
var _h: int = 0
var _rng := RandomNumberGenerator.new()


func before_all() -> void:
	_r = load(RegionIndex.default_path()) as RegionData
	var png: Dictionary = Png16.decode(FileAccess.get_file_as_bytes(_r.depth_path))
	_w = int(png["w"])
	_h = int(png["h"])
	_samples = png["samples"]


func before_each() -> void:
	Seabed.load_region(_r, false)  # the region's images (seabed patches: test_region_format)
	Seabed.tide_fn = Callable()
	_rng.seed = 5454


func after_all() -> void:
	Seabed.unload()
	Seabed.tide_fn = Callable()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()


func _cm(x: int, y: int) -> int:
	var i: int = (y * _w + x) * 2
	return (_samples[i] << 8) | _samples[i + 1]


## Depth below MSL at tide 0 that the image stores for pixel (x, y).
func _image_depth(x: int, y: int) -> float:
	return _cm(x, y) * 0.01 - Seabed.DEPTH_OFFSET_M + _r.datum_m()


func _centre(x: int, y: int) -> Vector2:
	return _r.rect().position + Vector2(x + 0.5, y + 0.5) * _r.px_m


func test_image_is_the_region_size() -> void:
	assert_eq(_w, 1600)
	assert_eq(_h, 1600)
	assert_true(Seabed.has_region())


func test_depth_equals_image_at_pixel_centres() -> void:
	for k: int in 400:
		var x: int = _rng.randi_range(0, _w - 1)
		var y: int = _rng.randi_range(0, _h - 1)
		assert_almost_eq(
			Seabed.depth(_centre(x, y)), _image_depth(x, y), 0.01, "pixel %d,%d" % [x, y]
		)


func test_bilinear_midpoints() -> void:
	for k: int in 200:
		var x: int = _rng.randi_range(0, _w - 2)
		var y: int = _rng.randi_range(0, _h - 2)
		var c: Vector2 = _centre(x, y)
		var px: float = _r.px_m
		var mx: float = (_image_depth(x, y) + _image_depth(x + 1, y)) * 0.5
		assert_almost_eq(Seabed.depth(c + Vector2(px * 0.5, 0)), mx, 0.01)
		var mid: float = (
			(
				_image_depth(x, y)
				+ _image_depth(x + 1, y)
				+ _image_depth(x, y + 1)
				+ _image_depth(x + 1, y + 1)
			)
			* 0.25
		)
		assert_almost_eq(Seabed.depth(c + Vector2(px, px) * 0.5), mid, 0.01)


func test_changed_pixel_shows_in_depth_and_bottom() -> void:
	# A sandy pixel at 3.0-30 m in open water, changed to 1.5 m of coral in a copy of the images.
	var x: int = 0
	var y: int = 0
	var bottom := Image.new()
	bottom.load_png_from_buffer(FileAccess.get_file_as_bytes(_r.bottom_path))
	for k: int in 5000:
		x = _rng.randi_range(2, _w - 3)
		y = _rng.randi_range(2, _h - 3)
		var d: float = _image_depth(x, y)
		if d > 3.0 and d < 30.0 and bottom.get_pixel(x, y).r8 == Seabed.CODE_SAND:
			break
	var p: Vector2 = _centre(x, y)
	assert_eq(Seabed.bottom(p), Seabed.Bottom.SAND)
	var samples: PackedByteArray = _samples.duplicate()
	var cm: int = roundi((1.5 - _r.datum_m() + Seabed.DEPTH_OFFSET_M) * 100.0)
	samples[(y * _w + x) * 2] = cm >> 8
	samples[(y * _w + x) * 2 + 1] = cm & 0xff
	bottom.set_pixel(x, y, Color8(Seabed.CODE_CORAL, Seabed.CODE_CORAL, Seabed.CODE_CORAL))
	DirAccess.make_dir_recursive_absolute(COPY_DIR)
	var f := FileAccess.open(COPY_DIR + "depth.png", FileAccess.WRITE)
	f.store_buffer(Png16.encode(_w, _h, samples))
	f.close()
	bottom.save_png(COPY_DIR + "bottom.png")
	var copy: RegionData = _r.duplicate() as RegionData
	copy.depth_path = COPY_DIR + "depth.png"
	copy.bottom_path = COPY_DIR + "bottom.png"
	Seabed.load_region(copy)
	assert_almost_eq(Seabed.depth(p), 1.5, 0.01)
	assert_eq(Seabed.bottom(p), Seabed.Bottom.CORAL)
	var far: Vector2 = p + Vector2(_r.px_m * 2.0, 0.0)
	assert_almost_eq(Seabed.depth(far), _image_depth(x + 2, y), 0.01, "neighbours unchanged")
	DirAccess.remove_absolute(COPY_DIR + "depth.png")
	DirAccess.remove_absolute(COPY_DIR + "bottom.png")


## A tiny region whose every pixel stores `cm`: depth below LAT = cm / 100 − 10 m.
func _flat_region(cm: int, code: int) -> void:
	var r := RegionData.new()
	r.size_m = Vector2(20, 20)
	r.px_m = 5.0
	r.tide_harmonics = [{"amp_m": 0.35}, {"amp_m": 0.12}]
	var depth := PackedByteArray()
	var bottom := PackedByteArray()
	for i: int in 16:
		depth.append_array(PackedByteArray([cm >> 8, cm & 0xff]))
		bottom.append(code)
	Seabed.set_maps(r, 4, 4, depth, bottom, 1, 1, PackedByteArray([255]))


func test_datum() -> void:
	# 953 cm = 0.47 m above LAT = mean sea level: no water at tide 0. (LAT = MSL − 0.47 m.)
	_flat_region(953, Seabed.CODE_SAND)
	assert_almost_eq(Seabed.datum_m(), 0.47, 1e-6)
	assert_almost_eq(Seabed.depth(Vector2(1, 1)), 0.0, 1e-4)
	# 1,047 cm = 0.47 m below LAT: 0.94 m below MSL.
	_flat_region(1047, Seabed.CODE_SAND)
	assert_almost_eq(Seabed.depth_below_lat(Vector2(1, 1)), 0.47, 1e-4)
	assert_almost_eq(Seabed.depth(Vector2(1, 1)), 0.94, 1e-4)
	Seabed.tide_fn = func(_t: float) -> float: return 0.3
	assert_almost_eq(Seabed.depth(Vector2(1, 1)), 1.24, 1e-4)


func test_land_and_outside() -> void:
	_flat_region(500, Seabed.CODE_LAND)  # 5 m above LAT
	assert_true(Seabed.is_land(Vector2(3, 3)))
	assert_lt(Seabed.depth(Vector2(3, 3)), 0.0)
	assert_almost_eq(Seabed.depth(Vector2(500, 500)), Seabed.OUTSIDE_DEPTH_M, 1e-4)
	assert_eq(Seabed.bottom(Vector2(500, 500)), Seabed.Bottom.SAND)
	assert_eq(Seabed.shelter(Vector2(500, 500)), 1.0)


func test_overrides_still_win() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 3.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.ROCK
	assert_eq(Seabed.depth(Vector2.ZERO), 3.0)
	assert_eq(Seabed.bottom(Vector2.ZERO), Seabed.Bottom.ROCK)
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()


func test_seabed_mesh_matches_seabed() -> void:
	var mesh := SeabedMesh.new()
	add_child_autofree(mesh)
	mesh.build_now()
	gut.p("SeabedMesh: %d chunks in %.0f ms" % [mesh.chunk_count, mesh.build_ms])
	assert_lt(mesh.build_ms, 2000.0, "built in under 2 s")
	assert_gt(mesh.chunk_count, 20)
	assert_lt(mesh.chunk_count, 256, "deep chunks are skipped")
	var checked: int = 0
	for c: Node in mesh.get_children():
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi == null or not mi.name.ends_with("_LOD0"):
			continue
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		assert_eq(verts.size(), 51 * 51 + 200, "10 m grid: 51 x 51 vertices and the skirt")
		var tris: int = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		assert_eq(tris, 5000 + 400, "5,000 triangles and the skirt")
		for i: int in range(0, 51 * 51, 7):
			var w: Vector3 = verts[i] + mi.position
			var expect: float = -Seabed.depth(Vector2(w.x, w.z))
			if expect < SeabedMesh.LAND_Y:
				assert_almost_eq(w.y, expect, 0.01)
				checked += 1
	assert_gt(checked, 1000)


## Issue #106: the floor shader gets the region's depth and bottom maps (smooth normals, bottom
## blended per pixel), holding the same values Seabed reads.
func test_seabed_mesh_hands_the_shader_the_maps() -> void:
	var mesh := SeabedMesh.new()
	add_child_autofree(mesh)
	mesh.build_now()
	var mi: MeshInstance3D = mesh.get_node_or_null(^"Chunk0_LOD0") as MeshInstance3D
	assert_not_null(mi)
	if mi == null:
		return
	var mat: ShaderMaterial = mi.material_override as ShaderMaterial
	assert_true(bool(mat.get_shader_parameter(&"has_map")))
	var depth_img: Image = (mat.get_shader_parameter(&"map_depth") as Texture2D).get_image()
	var bottom_img: Image = (mat.get_shader_parameter(&"map_bottom") as Texture2D).get_image()
	assert_eq(depth_img.get_size(), Seabed.grid_size())
	assert_eq(bottom_img.get_size(), Seabed.grid_size())
	var origin: Vector2 = mat.get_shader_parameter(&"map_origin")
	var px: float = mat.get_shader_parameter(&"map_px")
	assert_almost_eq(float(mat.get_shader_parameter(&"datum_m")), Seabed.datum_m(), 1e-4)
	for k: int in 200:
		var x: int = _rng.randi_range(0, _w - 1)
		var y: int = _rng.randi_range(0, _h - 1)
		var p: Vector2 = origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * px
		assert_almost_eq(depth_img.get_pixel(x, y).r, Seabed.depth_below_lat(p), 0.01)
		assert_eq(roundi(bottom_img.get_pixel(x, y).r * 255.0), Seabed.bottom_code(p))
