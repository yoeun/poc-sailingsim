class_name WindMap
extends RefCounted
## Island wind effects (ticket 22): a map baked once per region (tools/bake_wind.gd) of speed
## factor, direction offset and lee weight for 16 wind directions, read through Wind.extra_fields
## so every wind reader (boat, auto-sail, HUD, chart wind lines, sea state) sees the shadows,
## the speed-ups around headlands and gaps, and the slow eddies in the lee.
##
## Image layout: width = cells_x × DIRS, height = cells_y, RGB float. Direction k (wind FROM
## k × 22.5°) fills columns k × cells_x … (k + 1) × cells_x − 1. R = speed factor (0.4–1.2),
## G = direction offset (rad, ± 0.2), B = lee weight 0–1. Cell (0, 0) is the north-west corner.

const CELL_M := 64.0
const DIRS := 16  # every 22.5°, index 0 = wind FROM north (0°), clockwise
const EDDY_DEG := 10.0
const EDDY_SCALE_M := 200.0
const EDDY_DRIFT := 0.02  # noise units per second
const EDDY_SEED_OFFSET := 10
const SLOT_RAD := TAU / DIRS

var cells_x: int = 0
var cells_y: int = 0
var _origin := Vector2.ZERO  # north-west corner of cell (0, 0)
var _data := PackedFloat32Array()  # ((k × cells_y + y) × cells_x + x) × 3: factor, offset, lee
var _noise := FastNoiseLite.new()
var _eddy_rad: float = deg_to_rad(EDDY_DEG)


func _init() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0


## The eddy noise seed: Game.rng_seed(Game.RNG_WIND) + EDDY_SEED_OFFSET (RegionLoader sets it).
func set_seed(wind_seed: int) -> void:
	_noise.seed = wind_seed + EDDY_SEED_OFFSET


## Reads the baked map at path for region. False (and an empty map) when it is missing.
func load(path: String, region: RegionData) -> bool:
	_data = PackedFloat32Array()
	cells_x = 0
	cells_y = 0
	var img: Image = read_image(path)
	if img == null or region == null:
		return false
	var cx: int = roundi(region.size_m.x / CELL_M)
	var cy: int = roundi(region.size_m.y / CELL_M)
	if img.get_width() != cx * DIRS or img.get_height() != cy:
		push_error(
			(
				"WindMap: %s is %dx%d, expected %dx%d"
				% [path, img.get_width(), img.get_height(), cx * DIRS, cy]
			)
		)
		return false
	img.convert(Image.FORMAT_RGBF)
	var raw: PackedFloat32Array = img.get_data().to_float32_array()
	set_grid(cx, cy, region.rect().position, _reorder(raw, cx, cy))
	return true


## Installs a map directly (bake tool and tests): data in this class's layout.
func set_grid(cx: int, cy: int, origin: Vector2, data: PackedFloat32Array) -> void:
	cells_x = cx
	cells_y = cy
	_origin = origin
	_data = data


func is_loaded() -> bool:
	return cells_x > 0


## The baked image (imported as an Image resource; the raw EXR as a fallback in the editor).
static func read_image(path: String) -> Image:
	if path == "":
		return null
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Image:
			return (res as Image).duplicate() as Image
		if res is Texture2D:
			return (res as Texture2D).get_image()
	if FileAccess.file_exists(path):
		return Image.load_from_file(path)
	return null


## (speed factor, direction offset rad, lee weight 0..1) at p for wind from from_rad, blended
## between the two nearest direction slots and bilinear in space. Outside the map: (1, 0, 0).
func sample(p: Vector2, from_rad: float) -> Vector3:
	if cells_x == 0:
		return Vector3(1.0, 0.0, 0.0)
	var fx: float = (p.x - _origin.x) / CELL_M - 0.5
	var fy: float = (p.y - _origin.y) / CELL_M - 0.5
	if fx < -0.5 or fy < -0.5 or fx > cells_x - 0.5 or fy > cells_y - 0.5:
		return Vector3(1.0, 0.0, 0.0)
	var fk: float = wrapf(from_rad, 0.0, TAU) / SLOT_RAD
	var k0: int = floori(fk) % DIRS
	var k1: int = (k0 + 1) % DIRS
	var a: float = fk - floorf(fk)
	var x0: int = clampi(floori(fx), 0, cells_x - 1)
	var y0: int = clampi(floori(fy), 0, cells_y - 1)
	var x1: int = mini(x0 + 1, cells_x - 1)
	var y1: int = mini(y0 + 1, cells_y - 1)
	var tx: float = clampf(fx - x0, 0.0, 1.0)
	var ty: float = clampf(fy - y0, 0.0, 1.0)
	var w00: float = (1.0 - tx) * (1.0 - ty)
	var w10: float = tx * (1.0 - ty)
	var w01: float = (1.0 - tx) * ty
	var w11: float = tx * ty
	var b0: int = k0 * cells_y
	var out: Vector3 = (
		_cell(b0, x0, y0) * w00
		+ _cell(b0, x1, y0) * w10
		+ _cell(b0, x0, y1) * w01
		+ _cell(b0, x1, y1) * w11
	)
	if a > 0.0:
		var b1: int = k1 * cells_y
		var o1: Vector3 = (
			_cell(b1, x0, y0) * w00
			+ _cell(b1, x1, y0) * w10
			+ _cell(b1, x0, y1) * w01
			+ _cell(b1, x1, y1) * w11
		)
		out = out.lerp(o1, a)
	return out


## The Wind.extra_fields Callable: bends and scales the incoming air velocity v at p.
func field(p: Vector2, t: float, v: Vector2) -> Vector2:
	if cells_x == 0 or v == Vector2.ZERO:
		return v
	var from: float = atan2(-v.x, v.y)
	var s: Vector3 = sample(p, from)
	var eddy: float = 0.0
	if s.z > 0.0:
		eddy = (
			_eddy_rad
			* s.z
			* _noise.get_noise_2d(p.x / EDDY_SCALE_M + t * EDDY_DRIFT, p.y / EDDY_SCALE_M)
		)
	return v.rotated(s.y + eddy) * s.x


func _cell(base: int, x: int, y: int) -> Vector3:
	var i: int = ((base + y) * cells_x + x) * 3
	return Vector3(_data[i], _data[i + 1], _data[i + 2])


## Image rows (x across all directions) to this class's layout (direction-major).
static func _reorder(raw: PackedFloat32Array, cx: int, cy: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var w: int = cx * DIRS
	for k: int in DIRS:
		for y: int in cy:
			var src: int = (y * w + k * cx) * 3
			out.append_array(raw.slice(src, src + cx * 3))
	return out


## This class's layout to image rows (the bake tool writes the image from it).
static func to_image(data: PackedFloat32Array, cx: int, cy: int) -> Image:
	var raw := PackedFloat32Array()
	raw.resize(cx * cy * DIRS * 3)
	var w: int = cx * DIRS
	for k: int in DIRS:
		for y: int in cy:
			var dst: int = (y * w + k * cx) * 3
			var src: int = ((k * cy + y) * cx) * 3
			for i: int in cx * 3:
				raw[dst + i] = data[src + i]
	return Image.create_from_data(w, cy, false, Image.FORMAT_RGBF, raw.to_byte_array())
