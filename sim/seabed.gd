class_name Seabed
extends RefCounted
## Seabed queries (#79): depth, bottom type and lagoon shelter from the region's baked
## images (tools/bake_region.gd). The one source of truth for grounding, anchoring, wave damping,
## water colour, the depth sounder, auto-sail's avoidance and the charts.
##
## Datum: world y = 0 is mean sea level (MSL); chart datum is lowest astronomical tide,
## LAT = MSL − Σ(tide amplitudes). The depth image stores (depth below LAT + 10 m) in centimetres
## (16-bit), pixel (0, 0) at the north-west corner, x east, rows south, `px_m` metres per pixel.
## Bottom image codes: CODE_*. Shelter image: 0–255 → 0..1, SHELTER_CELL_M per cell.
## Issue #73: a region's SeabedPatch images (finer, same datum and codes) replace the region's
## images inside their rectangles (depth bilinear, bottom nearest).

enum Bottom { SAND, MUD, CORAL, ROCK, WEED, LAND }

const CODE_LAND: int = 0
const CODE_SAND: int = 1
const CODE_MUD: int = 2
const CODE_CORAL: int = 3
const CODE_ROCK: int = 4
const CODE_WEED: int = 5
const CODE_TO_BOTTOM: Array[Bottom] = [
	Bottom.LAND, Bottom.SAND, Bottom.MUD, Bottom.CORAL, Bottom.ROCK, Bottom.WEED
]
const STUB_DEPTH_M: float = 50.0  # no region loaded
const OUTSIDE_DEPTH_M: float = 60.0  # outside the loaded region: 60 m of sand
const DEPTH_OFFSET_M: float = 10.0  # the image stores depth below LAT + this, in cm
const SHELTER_CELL_M: float = 64.0
const SWELL_DIRS: int = 16  # #118: the swell shelter image has one map per compass direction

## Test and scenario hooks: when valid, depth()/bottom() return these instead.
static var depth_override: Callable = Callable()  # func(p: Vector2) -> float
static var bottom_override: Callable = Callable()  # func(p: Vector2) -> Seabed.Bottom
## Issue #69: func(game_time: float) -> float, metres above MSL; empty = 0.
static var tide_fn: Callable = Callable()

static var region: RegionData  # the loaded region, or null
static var _w: int = 0
static var _h: int = 0
static var _px: float = 5.0
static var _origin := Vector2.ZERO  # north-west corner of pixel (0, 0)
static var _depth := PackedFloat32Array()  # metres below LAT, row-major
static var _bottom := PackedByteArray()
static var _sw: int = 0
static var _sh: int = 0
static var _shelter := PackedFloat32Array()
## Issue #118: SWELL_DIRS maps of _sw x _sh bytes, one after the other; empty = open sea.
static var _swell := PackedByteArray()
static var _datum: float = 0.0
static var _depth_be := PackedByteArray()  # the image's samples, for the shader texture
static var _depth_tex: ImageTexture
static var _shelter_tex: ImageTexture
## Loaded patches: { "rect": Rect2, "w": int, "h": int, "px": float,
## "depth": PackedFloat32Array (below LAT), "bottom": PackedByteArray }.
static var _patches: Array[Dictionary] = []
static var _patch_bounds := Rect2()  # union of the patch rectangles (a quick reject)


## Reads r's three images and its seabed patches (with_patches false: the region's images only,
## for the region-scale bakes). Prints an error and stays unloaded when one is missing.
static func load_region(r: RegionData, with_patches: bool = true) -> void:
	unload()
	var png: Dictionary = Png16.decode(FileAccess.get_file_as_bytes(r.depth_path))
	var bottom_img: Image = _load_png(r.bottom_path)
	var shelter_img: Image = _load_png(r.shelter_path)
	if png.is_empty() or bottom_img == null or shelter_img == null:
		push_error("Seabed: region %s images missing or unreadable" % r.id)
		return
	bottom_img.convert(Image.FORMAT_L8)
	shelter_img.convert(Image.FORMAT_L8)
	set_maps(
		r,
		int(png["w"]),
		int(png["h"]),
		png["samples"],
		bottom_img.get_data(),
		shelter_img.get_width(),
		shelter_img.get_height(),
		shelter_img.get_data()
	)
	if r.swell_shelter_path != "":
		var swell_img: Image = _load_png(r.swell_shelter_path)
		if swell_img == null:
			push_warning("Seabed: region %s has no swell shelter: run tools/bake_swell.gd" % r.id)
		else:
			swell_img.convert(Image.FORMAT_L8)
			set_swell_shelter(swell_img.get_data())
	if with_patches:
		for sp: SeabedPatch in r.patches:
			_load_patch(sp)


## Reads one patch's images (a missing one warns; the region's images apply there).
static func _load_patch(sp: SeabedPatch) -> void:
	var png: Dictionary = Png16.decode(FileAccess.get_file_as_bytes(sp.depth_path))
	var bottom_img: Image = _load_png(sp.bottom_path)
	if png.is_empty() or bottom_img == null:
		push_warning("Seabed: patch %s images missing: run tools/bake_region.gd" % sp.id)
		return
	bottom_img.convert(Image.FORMAT_L8)
	add_patch(sp.rect, sp.px_m, int(png["w"]), int(png["h"]), png["samples"], bottom_img.get_data())


## Installs a patch directly (the bake tool and tests): depth_be as in set_maps, bottom one code
## per pixel, pixel (0, 0) at rect's north-west corner.
static func add_patch(
	r: Rect2, px: float, w: int, h: int, depth_be: PackedByteArray, bottom: PackedByteArray
) -> void:
	var d := PackedFloat32Array()
	d.resize(w * h)
	for i: int in w * h:
		d[i] = float((depth_be[i * 2] << 8) | depth_be[i * 2 + 1]) * 0.01 - DEPTH_OFFSET_M
	_patches.append({"rect": r, "w": w, "h": h, "px": px, "depth": d, "bottom": bottom})
	_patch_bounds = r if _patches.size() == 1 else _patch_bounds.merge(r)


## The loaded patch rectangles (the sea floor mesh builds them finer).
static func patch_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for pt: Dictionary in _patches:
		out.append(pt["rect"])
	return out


## The loaded patches' maps ({ "rect", "w", "h", "px", "depth" (below LAT), "bottom" }; the
## sea floor shader, #106). A copy of the list: a reload may replace it meanwhile.
static func patch_maps() -> Array[Dictionary]:
	return _patches.duplicate()


## The loaded patch holding p, or {} (outside every patch).
static func _patch_at(p: Vector2) -> Dictionary:
	if _patches.is_empty() or not _patch_bounds.has_point(p):
		return {}
	for pt: Dictionary in _patches:
		if (pt["rect"] as Rect2).has_point(p):
			return pt
	return {}


## An 8-bit PNG read as bytes (the region images are imported as "keep": exported as is).
static func _load_png(path: String) -> Image:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var img := Image.new()
	return img if img.load_png_from_buffer(bytes) == OK else null


## Installs maps directly (the bake tool and tests). depth_be: big-endian 16-bit samples as
## stored in the image; bottom: one code per pixel; shelter: one byte per cell.
static func set_maps(
	r: RegionData,
	w: int,
	h: int,
	depth_be: PackedByteArray,
	bottom: PackedByteArray,
	sw: int,
	sh: int,
	shelter: PackedByteArray
) -> void:
	region = r
	_w = w
	_h = h
	_px = r.px_m
	_origin = r.rect().position
	_datum = r.datum_m()
	_depth_be = depth_be
	_depth.resize(w * h)
	for i: int in w * h:
		_depth[i] = float((depth_be[i * 2] << 8) | depth_be[i * 2 + 1]) * 0.01 - DEPTH_OFFSET_M
	_bottom = bottom
	_sw = sw
	_sh = sh
	_shelter.resize(sw * sh)
	for i: int in sw * sh:
		_shelter[i] = shelter[i] / 255.0
	_swell = PackedByteArray()
	_depth_tex = null
	_shelter_tex = null
	_patches = []
	_patch_bounds = Rect2()


## Installs the swell shelter (#118) after set_maps(): SWELL_DIRS maps of the shelter cells.
static func set_swell_shelter(bytes: PackedByteArray) -> void:
	if bytes.size() != _sw * _sh * SWELL_DIRS:
		push_error("Seabed: swell shelter of the wrong size: run tools/bake_swell.gd")
		return
	_swell = bytes


static func unload() -> void:
	_swell = PackedByteArray()
	region = null
	_w = 0
	_h = 0
	_sw = 0
	_sh = 0
	_depth = PackedFloat32Array()
	_bottom = PackedByteArray()
	_shelter = PackedFloat32Array()
	_depth_be = PackedByteArray()
	_datum = 0.0
	_depth_tex = null
	_shelter_tex = null
	_patches = []
	_patch_bounds = Rect2()


static func has_region() -> bool:
	return _w > 0


## Σ tide amplitudes of the loaded region (LAT is this far below MSL).
static func datum_m() -> float:
	return _datum


## Tide height above MSL now (0 until #69 sets tide_fn).
static func tide_m() -> float:
	if not tide_fn.is_valid():
		return 0.0
	# The Clock autoload, looked up at run time so the bake tool (-s, no autoloads) compiles.
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var clock: Node = tree.root.get_node_or_null(^"Clock") if tree != null else null
	var t: float = float(clock.get(&"game_time")) if clock != null else 0.0
	return float(tide_fn.call(t))


## Metres of water under the current still-water surface at world (x, z); negative on land.
static func depth(p: Vector2) -> float:
	if depth_override.is_valid():
		return float(depth_override.call(p))
	if _w == 0:
		return STUB_DEPTH_M
	return depth_below_lat(p) + _datum + tide_m()


## Charted depth (below lowest astronomical tide), bilinear between pixel centres.
static func depth_below_lat(p: Vector2) -> float:
	if _w == 0:
		return STUB_DEPTH_M - _datum
	if not _patches.is_empty() and _patch_bounds.has_point(p):
		var pt: Dictionary = _patch_at(p)
		if not pt.is_empty():
			return _patch_depth(pt, p)
	return _base_depth_below_lat(p)


## depth_below_lat from the region's image alone (patches ignored).
static func _base_depth_below_lat(p: Vector2) -> float:
	# Local copies: another World may load or clear the Seabed while a mesh thread reads here.
	var w: int = _w
	var h: int = _h
	var depth: PackedFloat32Array = _depth
	var px: float = _px
	var fx: float = (p.x - _origin.x) / px - 0.5
	var fy: float = (p.y - _origin.y) / px - 0.5
	if fx < -0.5 or fy < -0.5 or fx > w - 0.5 or fy > h - 0.5:
		return OUTSIDE_DEPTH_M - _datum
	if depth.size() < w * h or w <= 0 or h <= 0:  # cleared while a mesh thread still reads
		return OUTSIDE_DEPTH_M - _datum
	var x0: int = clampi(floori(fx), 0, w - 1)
	var y0: int = clampi(floori(fy), 0, h - 1)
	var x1: int = mini(x0 + 1, w - 1)
	var y1: int = mini(y0 + 1, h - 1)
	var tx: float = clampf(fx - x0, 0.0, 1.0)
	var ty: float = clampf(fy - y0, 0.0, 1.0)
	var a: float = lerpf(depth[y0 * w + x0], depth[y0 * w + x1], tx)
	var b: float = lerpf(depth[y1 * w + x0], depth[y1 * w + x1], tx)
	return lerpf(a, b, ty)


## Bilinear in a patch's depth image (pixel centres; clamped at its edge pixels).
static func _patch_depth(pt: Dictionary, p: Vector2) -> float:
	var r: Rect2 = pt["rect"]
	var w: int = pt["w"]
	var h: int = pt["h"]
	var px: float = pt["px"]
	var d: PackedFloat32Array = pt["depth"]
	var fx: float = clampf((p.x - r.position.x) / px - 0.5, 0.0, w - 1.0)
	var fy: float = clampf((p.y - r.position.y) / px - 0.5, 0.0, h - 1.0)
	var x0: int = mini(floori(fx), w - 1)
	var y0: int = mini(floori(fy), h - 1)
	var x1: int = mini(x0 + 1, w - 1)
	var y1: int = mini(y0 + 1, h - 1)
	var tx: float = fx - x0
	var ty: float = fy - y0
	var a: float = lerpf(d[y0 * w + x0], d[y0 * w + x1], tx)
	var b: float = lerpf(d[y1 * w + x0], d[y1 * w + x1], tx)
	return lerpf(a, b, ty)


## Bottom type at the nearest pixel.
static func bottom(p: Vector2) -> Bottom:
	if bottom_override.is_valid():
		return bottom_override.call(p) as Bottom
	var code: int = bottom_code(p)
	return CODE_TO_BOTTOM[code] if code < CODE_TO_BOTTOM.size() else Bottom.SAND


## The bottom image's code at the nearest pixel (CODE_SAND outside or without a region).
static func bottom_code(p: Vector2) -> int:
	if _w == 0:
		return CODE_SAND
	if not _patches.is_empty() and _patch_bounds.has_point(p):
		var pt: Dictionary = _patch_at(p)
		if not pt.is_empty():
			var r: Rect2 = pt["rect"]
			var pw: int = pt["w"]
			var px: int = clampi(floori((p.x - r.position.x) / float(pt["px"])), 0, pw - 1)
			var py: int = clampi(
				floori((p.y - r.position.y) / float(pt["px"])), 0, int(pt["h"]) - 1
			)
			return (pt["bottom"] as PackedByteArray)[py * pw + px]
	var x: int = floori((p.x - _origin.x) / _px)
	var y: int = floori((p.y - _origin.y) / _px)
	if x < 0 or y < 0 or x >= _w or y >= _h:
		return CODE_SAND
	return _bottom[y * _w + x]


static func is_land(p: Vector2) -> bool:
	return bottom(p) == Bottom.LAND


## Lagoon shelter 0..1 (1 = open sea), bilinear between cell centres.
static func shelter(p: Vector2) -> float:
	if _sw == 0:
		return 1.0
	var fx: float = (p.x - _origin.x) / SHELTER_CELL_M - 0.5
	var fy: float = (p.y - _origin.y) / SHELTER_CELL_M - 0.5
	if fx < -0.5 or fy < -0.5 or fx > _sw - 0.5 or fy > _sh - 0.5:
		return 1.0
	var x0: int = clampi(floori(fx), 0, _sw - 1)
	var y0: int = clampi(floori(fy), 0, _sh - 1)
	var x1: int = mini(x0 + 1, _sw - 1)
	var y1: int = mini(y0 + 1, _sh - 1)
	var tx: float = clampf(fx - x0, 0.0, 1.0)
	var ty: float = clampf(fy - y0, 0.0, 1.0)
	var a: float = lerpf(_shelter[y0 * _sw + x0], _shelter[y0 * _sw + x1], tx)
	var b: float = lerpf(_shelter[y1 * _sw + x0], _shelter[y1 * _sw + x1], tx)
	return lerpf(a, b, ty)


## Issue #118: shelter 0..1 (1 = open sea) from long waves from compass direction dir (0 = N, 4 = E;
## SWELL_DIRS in all), bilinear between cell centres; 1 outside the region and without a map.
static func swell_shelter(p: Vector2, dir: int) -> float:
	if _swell.is_empty():
		return 1.0
	var fx: float = (p.x - _origin.x) / SHELTER_CELL_M - 0.5
	var fy: float = (p.y - _origin.y) / SHELTER_CELL_M - 0.5
	if fx < -0.5 or fy < -0.5 or fx > _sw - 0.5 or fy > _sh - 0.5:
		return 1.0
	var x0: int = clampi(floori(fx), 0, _sw - 1)
	var y0: int = clampi(floori(fy), 0, _sh - 1)
	var x1: int = mini(x0 + 1, _sw - 1)
	var y1: int = mini(y0 + 1, _sh - 1)
	var o: int = posmod(dir, SWELL_DIRS) * _sw * _sh
	var tx: float = clampf(fx - x0, 0.0, 1.0)
	var a: float = lerpf(_swell[o + y0 * _sw + x0], _swell[o + y0 * _sw + x1], tx)
	var b: float = lerpf(_swell[o + y1 * _sw + x0], _swell[o + y1 * _sw + x1], tx)
	return lerpf(a, b, clampf(fy - y0, 0.0, 1.0)) / 255.0


## Issue #118: the swell shelter of two directions for the ocean shader (R and G, one per set of
## long waves), or null without a map.
static func swell_shelter_texture(dir_a: int, dir_b: int) -> ImageTexture:
	if _swell.is_empty():
		return null
	var n: int = _sw * _sh
	var a: int = posmod(dir_a, SWELL_DIRS) * n
	var b: int = posmod(dir_b, SWELL_DIRS) * n
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i: int in n:
		bytes[i * 2] = _swell[a + i]
		bytes[i * 2 + 1] = _swell[b + i]
	return ImageTexture.create_from_image(
		Image.create_from_data(_sw, _sh, false, Image.FORMAT_RG8, bytes)
	)


## The depth image as an R16 texture for the ocean shaders (r × 655.35 = depth below LAT + 10 m).
static func depth_texture() -> ImageTexture:
	if _depth_tex == null and _w > 0:
		var le := PackedByteArray()
		le.resize(_depth_be.size())
		for i: int in range(0, _depth_be.size(), 2):
			le[i] = _depth_be[i + 1]
			le[i + 1] = _depth_be[i]
		_depth_tex = ImageTexture.create_from_image(
			Image.create_from_data(_w, _h, false, Image.FORMAT_R16, le)
		)
	return _depth_tex


static func shelter_texture() -> ImageTexture:
	if _shelter_tex == null and _sw > 0:
		var bytes := PackedByteArray()
		bytes.resize(_shelter.size())
		for i: int in _shelter.size():
			bytes[i] = roundi(_shelter[i] * 255.0)
		_shelter_tex = ImageTexture.create_from_image(
			Image.create_from_data(_sw, _sh, false, Image.FORMAT_L8, bytes)
		)
	return _shelter_tex


## The depth image size in pixels (0 x 0 without a region).
static func grid_size() -> Vector2i:
	return Vector2i(_w, _h)


## Metres per depth image pixel.
static func grid_px_m() -> float:
	return _px


## Charted depth (below LAT) per pixel, row-major from the north-west corner (the charts, 20).
static func depth_lat_grid() -> PackedFloat32Array:
	return _depth


## Bottom code per pixel, row-major (the charts, 20).
static func bottom_grid() -> PackedByteArray:
	return _bottom


## World rectangle covered by the images (x, z of the north-west corner, size).
static func rect() -> Rect2:
	return Rect2(_origin, Vector2(_w, _h) * _px)


## World rectangle of the shelter cells.
static func shelter_rect() -> Rect2:
	return Rect2(_origin, Vector2(_sw, _sh) * SHELTER_CELL_M)


static func holding_factor(b: Bottom) -> float:
	match b:
		Bottom.SAND:
			return 1.0
		Bottom.MUD:
			return 0.8
		Bottom.CORAL:
			return 0.4
		Bottom.ROCK:
			return 0.25
		Bottom.WEED:
			return 0.5
	return 0.0
