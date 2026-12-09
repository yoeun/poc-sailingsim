class_name SeaDetail
extends RefCounted
## Shading-only detail for the Gerstner sea (ticket 83): a tiling ripple slope texture the shader
## samples at several non-commensurate scales and angles (no lattice), and the local wind field
## around the camera for gust cat's-paws, read through the Wind API (gusts, island lee and
## acceleration, squall fronts). Never touches Waves heights.
##
## The wind field is two textures: a 1D profile of the gust layer along the base wind (Wind.gust_at
## only depends on the distance along the wind, so the shader slides it downwind between samples)
## and a coarse 2D grid of the local speed factor |v(p)| / (base x (1 + gust)) (islands, squalls),
## filled a few samples per frame.

const RIPPLE_SIZE: int = 256
const RIPPLE_FEATURES: float = 8.0  # noise features across one tile

static var _ripple: ImageTexture
static var _ripple_img: Image

var cfg: WaterConfig
var cells: int = 24  # 2D grid cells per side (lower presets use fewer)

var profile_tex: ImageTexture
var factor_tex: ImageTexture
var profile_img: Image  # what the textures hold (tests read these)
var factor_img: Image
var origin: Vector2 = Vector2.ZERO  # centre of the field (x, z)
var wind_to: Vector2 = Vector2(0.0, 1.0)  # unit, the direction the base wind goes
var base_mps: float = 0.0
var t0: float = 0.0  # Clock.sim_time of the profile
var ready: bool = false  # both textures hold a full pass

var _factors := PackedFloat32Array()
var _pass_origin: Vector2 = Vector2.ZERO
var _next: int = 0


func _init(config: WaterConfig, cells_per_side: int) -> void:
	cfg = config
	cells = maxi(cells_per_side, 2)
	_factors.resize(cells * cells)
	_factors.fill(1.0)
	var prof := Image.create(cfg.gust_profile_n, 1, false, Image.FORMAT_RH)
	prof.fill(Color(0, 0, 0))
	profile_tex = ImageTexture.create_from_image(prof)
	profile_img = prof
	var fac := Image.create(cells, cells, false, Image.FORMAT_RH)
	fac.fill(Color(1, 0, 0))
	factor_tex = ImageTexture.create_from_image(fac)
	factor_img = fac
	_next = cells * cells  # first tick starts a pass


## Tiling ripple slopes: R, G = d(height)/dx, d(height)/dz in 0..1 (0.5 = flat), normalised to
## the largest slope; mipmapped (averaged slopes = slopes of the averaged surface, so distance
## flattens it instead of shimmering). Built once, deterministic.
static func ripple_texture() -> ImageTexture:
	if _ripple != null:
		return _ripple
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = 83
	n.frequency = RIPPLE_FEATURES / float(RIPPLE_SIZE)
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 3
	var h: Image = n.get_seamless_image(RIPPLE_SIZE, RIPPLE_SIZE)
	var s: int = RIPPLE_SIZE
	var hv := PackedFloat32Array()
	hv.resize(s * s)
	for y: int in s:
		for x: int in s:
			hv[y * s + x] = h.get_pixel(x, y).r
	var dx := PackedFloat32Array()
	var dz := PackedFloat32Array()
	dx.resize(s * s)
	dz.resize(s * s)
	var m: float = 1e-6
	for y: int in s:
		for x: int in s:
			var gx: float = hv[y * s + (x + 1) % s] - hv[y * s + (x - 1 + s) % s]
			var gz: float = hv[((y + 1) % s) * s + x] - hv[((y - 1 + s) % s) * s + x]
			dx[y * s + x] = gx
			dz[y * s + x] = gz
			m = maxf(m, maxf(absf(gx), absf(gz)))
	var img := Image.create(s, s, false, Image.FORMAT_RG8)
	for y: int in s:
		for x: int in s:
			var i: int = y * s + x
			img.set_pixel(x, y, Color(0.5 + 0.5 * dx[i] / m, 0.5 + 0.5 * dz[i] / m, 0.0))
	img.generate_mipmaps()
	_ripple_img = img
	_ripple = ImageTexture.create_from_image(img)
	return _ripple


## The ripple texture's image (built with it).
static func ripple_image() -> Image:
	ripple_texture()
	return _ripple_img


## Advances the wind field sampling: a few 2D samples per call; when a pass is complete the
## textures are refreshed around the centre the pass started at. Returns true when the textures
## changed (the caller then sends the uniforms).
func tick(wind: Wind, center: Vector2, now: float) -> bool:
	if wind == null:
		return false
	var total: int = cells * cells
	if _next >= total:
		var cell: float = cfg.gust_field_m / float(cells)
		_pass_origin = Vector2(roundf(center.x / cell) * cell, roundf(center.y / cell) * cell)
		_next = 0
	var per: int = maxi(cfg.gust_samples_per_frame, 1)
	var end: int = mini(_next + per, total)
	while _next < end:
		var cx: int = _next % cells
		var cy: int = floori(float(_next) / float(cells))
		_factors[_next] = _factor_at(wind, _cell_point(_pass_origin, cx, cy))
		_next += 1
	if _next < total:
		return false
	_publish(wind, now)
	return true


## Local speed factor over the base wind and its gust: island lee (< 1), acceleration and squall
## fronts (> 1). 1 in (almost) no wind.
func _factor_at(wind: Wind, p: Vector2) -> float:
	if wind.base_speed < cfg.gust_min_base_mps:
		return 1.0
	var plain: float = wind.base_speed * (1.0 + wind.gust_at(p))
	return clampf(wind.velocity_at(p).length() / maxf(plain, 0.1), 0.0, 4.0)


func _cell_point(o: Vector2, cx: int, cy: int) -> Vector2:
	var cell: float = cfg.gust_field_m / float(cells)
	return (
		o
		+ Vector2((float(cx) + 0.5) * cell, (float(cy) + 0.5) * cell)
		- Vector2.ONE * (0.5 * cfg.gust_field_m)
	)


func _publish(wind: Wind, now: float) -> void:
	origin = _pass_origin
	base_mps = wind.base_speed
	var a: float = wind.base_from + PI
	wind_to = Vector2(sin(a), -cos(a))
	t0 = now
	var fac := Image.create(cells, cells, false, Image.FORMAT_RH)
	for i: int in cells * cells:
		fac.set_pixel(i % cells, floori(float(i) / float(cells)), Color(_factors[i], 0, 0))
	factor_tex.update(fac)
	factor_img = fac
	var n: int = cfg.gust_profile_n
	var prof := Image.create(n, 1, false, Image.FORMAT_RH)
	var length: float = cfg.gust_field_m * 1.5  # covers the square's diagonal
	for i: int in n:
		var s: float = (float(i) + 0.5) / float(n) * length - 0.5 * length
		var g: float = (
			wind.gust_at(origin + wind_to * s) if base_mps >= cfg.gust_min_base_mps else 0.0
		)
		prof.set_pixel(i, 0, Color(g, 0, 0))
	profile_tex.update(prof)
	profile_img = prof
	ready = true


## Profile length along the wind (m).
func profile_length() -> float:
	return cfg.gust_field_m * 1.5
