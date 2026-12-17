class_name CurrentField
extends RefCounted
## Tidal currents (#69): a map baked once per region (tools/bake_currents.gd) of the
## current at peak flood, m/s (x east, z south), scaled by Tide.norm_rate: the ebb reverses it
## and slack water stops it. Waves.current reads it (RegionLoader sets Waves.current_fn), and
## boat physics already subtracts Waves.current from the water-relative velocity (#36).
##
## Image layout: cells_x × cells_y, RG float, R = x, G = z component; cell (0, 0) is the
## north-west corner. CELL_M is finer than the 64 m the ticket first named: a pass jet is only
## σ = 25 m across, and a 64 m grid read bilinearly loses up to half of it at the centreline.

const CELL_M := 8.0
const PASS_KEYS: Array[String] = ["mps", "sigma_m", "along_m"]

var cells_x: int = 0
var cells_y: int = 0
var _origin := Vector2.ZERO  # north-west corner of cell (0, 0)
var _data := PackedFloat32Array()  # (y × cells_x + x) × 2: x, z
var _rate_t: float = NAN  # the last time current() asked for, and its tide factor
var _rate: float = 0.0
var _rate_rev: int = -1


## Reads the baked map at path for region. False (and an empty map) when it is missing.
func load(path: String, region: RegionData) -> bool:
	_data = PackedFloat32Array()
	cells_x = 0
	cells_y = 0
	var img: Image = WindMap.read_image(path)
	if img == null or region == null:
		return false
	var cx: int = roundi(region.size_m.x / CELL_M)
	var cy: int = roundi(region.size_m.y / CELL_M)
	if img.get_width() != cx or img.get_height() != cy:
		push_error(
			(
				"CurrentField: %s is %dx%d, expected %dx%d"
				% [path, img.get_width(), img.get_height(), cx, cy]
			)
		)
		return false
	img.convert(Image.FORMAT_RGF)
	set_grid(cx, cy, region.rect().position, img.get_data().to_float32_array())
	return true


## Installs a map directly (bake tool and tests): data in this class's layout.
func set_grid(cx: int, cy: int, origin: Vector2, data: PackedFloat32Array) -> void:
	cells_x = cx
	cells_y = cy
	_origin = origin
	_data = data


func is_loaded() -> bool:
	return cells_x > 0


## The current at peak flood at p (m/s, x, z), bilinear between cell centres; zero outside.
func field(p: Vector2) -> Vector2:
	if cells_x == 0:
		return Vector2.ZERO
	var fx: float = (p.x - _origin.x) / CELL_M - 0.5
	var fy: float = (p.y - _origin.y) / CELL_M - 0.5
	if fx < -0.5 or fy < -0.5 or fx > cells_x - 0.5 or fy > cells_y - 0.5:
		return Vector2.ZERO
	var x0: int = clampi(floori(fx), 0, cells_x - 1)
	var y0: int = clampi(floori(fy), 0, cells_y - 1)
	var x1: int = mini(x0 + 1, cells_x - 1)
	var y1: int = mini(y0 + 1, cells_y - 1)
	var tx: float = clampf(fx - x0, 0.0, 1.0)
	var ty: float = clampf(fy - y0, 0.0, 1.0)
	var a: Vector2 = _cell(x0, y0).lerp(_cell(x1, y0), tx)
	var b: Vector2 = _cell(x0, y1).lerp(_cell(x1, y1), tx)
	return a.lerp(b, ty)


## The current at p at game time t: field(p) × Tide.norm_rate(t).
func current(p: Vector2, t: float) -> Vector2:
	if t != _rate_t or Tide.revision != _rate_rev:
		_rate_t = t
		_rate_rev = Tide.revision
		_rate = Tide.norm_rate(t)
	return field(p) * _rate


func _cell(x: int, y: int) -> Vector2:
	var i: int = (y * cells_x + x) * 2
	return Vector2(_data[i], _data[i + 1])


## This class's layout as an image (the bake tool saves it).
static func to_image(data: PackedFloat32Array, cx: int, cy: int) -> Image:
	return Image.create_from_data(cx, cy, false, Image.FORMAT_RGF, data.to_byte_array())


## The region's atoll passes: [{ "island": StringName, "centre": Vector2 (world x, z, on the
## reef ring), "into": Vector2 (unit, the flood direction: from the sea into the lagoon) }].
static func atoll_passes(r: RegionData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: IslandData in r.islands:
		if d.type != IslandData.Type.ATOLL:
			continue
		var s := IslandShapes.shape(d) as IslandShapes.AtollShape
		var rr: float = s.radius_at(s.pass_phi)
		var mid: float = rr + (s.REEF_OUT - s.REEF_IN) * 0.5
		var c: Vector3 = s.world * Vector3(s.pass_dir.x * mid, 0.0, s.pass_dir.y * mid)
		var o: Vector3 = s.world.basis * Vector3(s.pass_dir.x, 0.0, s.pass_dir.y)
		(
			out
			. append(
				{
					"island": d.id,
					"centre": Vector2(c.x, c.z),
					"into": -Vector2(o.x, o.z).normalized(),
				}
			)
		)
	return out


## Issue #73: the region's own pass jets (RegionData.current_passes: narrows, fjord mouths), in
## atoll_passes' layout, plus any of PASS_KEYS the entry gives (#74: "mps", "sigma_m",
## "along_m" replace the region's current_pass_* numbers for that jet; a wide, slow one makes
## a channel current).
static func region_passes(r: RegionData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in r.current_passes:
		var a: float = deg_to_rad(float(e.get("into_deg", 0.0)))
		var ps: Dictionary = {
			"island": &"",
			"centre": e.get("centre", Vector2.ZERO),
			"into": Vector2(sin(a), -cos(a)),
		}
		for k: String in PASS_KEYS:  # #74: a jet's own speed and size
			if e.has(k):
				ps[k] = float(e[k])
		out.append(ps)
	return out


## True inside an atoll's lagoon (inside the reef flat's inner edge).
static func in_lagoon(r: RegionData, p: Vector2) -> bool:
	for d: IslandData in r.islands:
		if d.type != IslandData.Type.ATOLL:
			continue
		if p.distance_to(d.position) > d.radius_m * 1.2 + 100.0:
			continue
		var s := IslandShapes.shape(d) as IslandShapes.AtollShape
		var l: Vector2 = s.to_local(p)
		if l.length() - s.radius_at(atan2(l.y, l.x)) < -s.REEF_IN:
			return true
	return false
