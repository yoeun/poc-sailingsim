class_name FftBackend
extends WaveBackend
## FFT ocean (ticket 45): GodotOceanWaves' JONSWAP/TMA spectrum, inverse-FFT'd on the GPU for
## the picture (water/fft_ocean.gd). Physics never waits for the GPU: this class rebuilds the
## same spectrum on the CPU (FftSpectrum) and sums its largest cells as moving waves.
##
## The spectrum is made with its mean direction fixed; the picture and the CPU both turn the
## tile to Waves.sea_dir instead of rebuilding. Its wind snaps to WaterConfig.fft_wind_bins and
## its height is scaled so Hs follows sea_scale exactly as the Gerstner sea's does.

const SEED_OFFSET: int = 808  # Game.rng_seed() offset for the wave spectrum
const BIN_HYSTERESIS: float = 0.05  # log-ratio margin before snapping to another wind bin

var spectrum_version: int = 0  # bumps on every spectrum rebuild (the GPU regenerates then)
var cascades: Array[FftSpectrum.Params] = []
var cpu_fraction: float = 1.0  # share of the band's variance the CPU components carry
var bin_wind_mps: float = 0.0

var _seed: int = -1
var _ck_cfg: WaterConfig
var _ck_values: Array = []
var _norm: float = 1.0  # metres per spectrum unit, so Hs follows sea_scale
var _hs_spec: float = 1.0  # Hs (m) of the unscaled spectrum (all cascades, CPU band)
var _rot_dir := Vector2(NAN, NAN)
var _rot_scale: float = NAN
# CPU components, unscaled, in the tile frame: (kx, kz) world-tile, omega, phase, amp, length
var _t_kx := PackedFloat64Array()
var _t_kz := PackedFloat64Array()
var _omega := PackedFloat64Array()
var _phase := PackedFloat64Array()
var _amp0 := PackedFloat64Array()
var _wl := PackedFloat64Array()
# the same turned to world: k, unit k, scaled amplitude
var _kx := PackedFloat64Array()
var _kz := PackedFloat64Array()
var _ux := PackedFloat64Array()
var _uz := PackedFloat64Array()
var _amp := PackedFloat64Array()
var _comps: Array[Vector4] = []
var _full: Array[PackedFloat64Array] = []  # full_cascade() cells
var _full_version: int = -1


func _init() -> void:
	_ensure()


## Angle (rad) that turns world (x, z) into the spectrum tile's frame (the shader's tile_rot).
static func tile_angle(sea_dir: Vector2) -> float:
	return PI - atan2(sea_dir.y, sea_dir.x)


## Hs (m) of the Gerstner sea at sea_scale: the target this sea is scaled to.
static func target_hs(c: WaterConfig, scale: float) -> float:
	var s: float = 0.0
	for comp: Vector3 in c.components:
		s += comp.y * comp.y * 0.5
	return 4.0 * sqrt(s) * scale * c.amp_scale


## Deep-water wavelength (m) of angular frequency omega.
static func peak_wavelength(omega: float) -> float:
	return TAU * FftSpectrum.G / (omega * omega)


## Wind (m/s) whose sea the current sea_scale stands for.
static func sea_wind(c: WaterConfig, scale: float) -> float:
	return c.ref_wind_mps * pow(maxf(scale, 1e-6), 1.0 / c.wind_exponent)


## Metres per spectrum unit (the displacement scale on top of each cascade's own).
func norm() -> float:
	_ensure()
	return _norm


## Rebuilds what changed: the spectrum (seed, config or wind bin) and the world-turned cache.
## Cheap when nothing changed (it runs on every query).
func _ensure() -> void:
	var c: WaterConfig = Waves.cfg()
	if _seed < 0 or c != _ck_cfg or not _same_config(c):
		_seed = _game_seed() + SEED_OFFSET
		_ck_cfg = c
		_ck_values = _config_values(c)
		bin_wind_mps = 0.0
	if Waves.sea_scale != _rot_scale or Waves.sea_dir != _rot_dir or bin_wind_mps <= 0.0:
		var want: float = _pick_bin(c, sea_wind(c, Waves.sea_scale))
		if want != bin_wind_mps:
			bin_wind_mps = want
			_rebuild(c)
		_rot_dir = Waves.sea_dir
		_rot_scale = Waves.sea_scale
		_norm = target_hs(c, Waves.sea_scale) / maxf(_hs_spec, 1e-9)
		_turn()


## The CPU waves carry the whole band's energy (cpu_fraction of it in their own cells), so
## the physics sea has the same Hs as the picture.
func _cpu_gain() -> float:
	return 1.0 / sqrt(maxf(cpu_fraction, 1e-6))


## Re-reads the game seed (once a tick from update_sea_state; tests call it after a change).
func refresh_seed() -> void:
	var seed: int = _game_seed() + SEED_OFFSET
	if seed != _seed:
		_seed = seed
		bin_wind_mps = 0.0
	_ensure()


func _game_seed() -> int:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var game: Node = tree.root.get_node_or_null(^"Game")
		if game != null:
			return int(game.get("seed"))
	return 1234


func _config_values(c: WaterConfig) -> Array:
	return [
		c.fft_map_size,
		c.fft_tile_per_peak,
		c.fft_displacement_scale,
		c.fft_fetch_km,
		c.fft_depth_m,
		c.fft_swell,
		c.fft_detail,
		c.fft_spread,
		c.fft_cpu_components,
		c.fft_cpu_band,
		c.fft_wind_bins,
		c.components,
		c.amp_scale,
	]


func _same_config(c: WaterConfig) -> bool:
	var v: Array = _ck_values
	return (
		v[0] == c.fft_map_size
		and v[1] == c.fft_tile_per_peak
		and v[2] == c.fft_displacement_scale
		and v[3] == c.fft_fetch_km
		and v[4] == c.fft_depth_m
		and v[5] == c.fft_swell
		and v[6] == c.fft_detail
		and v[7] == c.fft_spread
		and v[8] == c.fft_cpu_components
		and v[9] == c.fft_cpu_band
		and v[10] == c.fft_wind_bins
		and v[11] == c.components
		and v[12] == c.amp_scale
	)


## Nearest bin by log ratio, keeping the current one unless another is clearly nearer.
func _pick_bin(c: WaterConfig, wind: float) -> float:
	var best: float = c.fft_wind_bins[0]
	for b: float in c.fft_wind_bins:
		if absf(log(wind / b)) < absf(log(wind / best)):
			best = b
	if bin_wind_mps > 0.0 and best != bin_wind_mps and c.fft_wind_bins.has(bin_wind_mps):
		if absf(log(wind / bin_wind_mps)) < absf(log(wind / best)) + BIN_HYSTERESIS:
			return bin_wind_mps
	return best


## Spectrum parameters for every cascade (the GPU uses exactly these).
func _make_cascades(c: WaterConfig) -> void:
	cascades.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	for i in c.fft_tile_per_peak.size():
		var p := FftSpectrum.Params.new(bin_wind_mps, c.fft_fetch_km * 1000.0)
		p.seed = Vector2i(rng.randi_range(0, 10000), rng.randi_range(0, 10000))
		p.tile_m = c.fft_tile_per_peak[i] * peak_wavelength(p.omega_p)
		p.map_size = c.fft_map_size
		p.depth_m = c.fft_depth_m
		p.swell = c.fft_swell
		p.detail = c.fft_detail
		p.spread = c.fft_spread
		cascades.append(p)


## Evaluates every cell up to fft_cpu_band times the peak frequency in every cascade, keeps
## the largest fft_cpu_components as waves, and measures the band's Hs.
func _rebuild(c: WaterConfig) -> void:
	_make_cascades(c)
	spectrum_version += 1
	var cells: Array[Vector4] = []  # amp, phase, kx_tile, kz_tile (amp includes cascade scale)
	var total_var: float = 0.0
	for ci in cascades.size():
		var p: FftSpectrum.Params = cascades[ci]
		var ds: float = (
			c.fft_displacement_scale[ci] if ci < c.fft_displacement_scale.size() else 1.0
		)
		if ds <= 0.0:
			continue
		var dk: float = TAU / p.tile_m
		var w_cut: float = c.fft_cpu_band * p.omega_p
		var k_cut: float = w_cut * w_cut / FftSpectrum.G
		var r: int = mini(int(ceil(k_cut / dk)), p.map_size / 2 - 1)
		var half: int = p.map_size / 2
		for iy in range(half - r, half + r + 1):
			for ix in range(half - r, half + r + 1):
				if ix == half and iy == half:
					continue
				var a: Vector2 = FftSpectrum.amplitude(ix, iy, p)
				var amp: float = 2.0 * a.length() * ds
				if amp <= 0.0:
					continue
				total_var += amp * amp * 0.5
				# The GPU FFT leaves the output transposed: tile x pairs with spectral y.
				cells.append(Vector4(amp, a.angle(), (iy - half) * dk, (ix - half) * dk))
	cells.sort_custom(func(u: Vector4, v: Vector4) -> bool: return u.x > v.x)
	_hs_spec = 4.0 * sqrt(total_var)
	_t_kx.clear()
	_t_kz.clear()
	_omega.clear()
	_phase.clear()
	_amp0.clear()
	_wl.clear()
	var kept_var: float = 0.0
	for i in mini(c.fft_cpu_components, cells.size()):
		var w: Vector4 = cells[i]
		var k: float = Vector2(w.z, w.w).length()
		_t_kx.append(w.z)
		_t_kz.append(w.w)
		_omega.append(FftSpectrum.dispersion(k, c.fft_depth_m).x)
		_phase.append(w.y)
		_amp0.append(w.x)
		_wl.append(TAU / k)
		kept_var += w.x * w.x * 0.5
	cpu_fraction = kept_var / maxf(total_var, 1e-12)


## Turns the tile-frame components to world by the sea direction and applies the height scale.
func _turn() -> void:
	var beta: float = tile_angle(Waves.sea_dir)
	var gain: float = _cpu_gain()
	var cb: float = cos(beta)
	var sb: float = sin(beta)
	var n: int = _t_kx.size()
	_kx.resize(n)
	_kz.resize(n)
	_ux.resize(n)
	_uz.resize(n)
	_amp.resize(n)
	_comps = []
	for i in n:
		# tile = R(beta) world, so k . x_tile = (R^T k) . x_world
		var kx: float = cb * _t_kx[i] + sb * _t_kz[i]
		var kz: float = -sb * _t_kx[i] + cb * _t_kz[i]
		var k: float = sqrt(kx * kx + kz * kz)
		_kx[i] = kx
		_kz[i] = kz
		_ux[i] = kx / k
		_uz[i] = kz / k
		_amp[i] = _amp0[i] * _norm * gain
		# phase k.x + omega t: the crest travels along -k
		_comps.append(Vector4(-kx / k, -kz / k, _amp[i], _wl[i]))


func components() -> Array[Vector4]:
	_ensure()
	return _comps


func significant_height() -> float:
	return target_hs(Waves.cfg(), Waves.sea_scale)


func displacement(p: Vector2, t: float) -> Vector3:
	_ensure()
	return _disp(p, t)


func _disp(p: Vector2, t: float) -> Vector3:
	var shelter: float = Waves.shelter_at(p)
	var depth: float = Seabed.depth(p)
	var ox: float = 0.0
	var oy: float = 0.0
	var oz: float = 0.0
	for i in _amp.size():
		var wl: float = _wl[i]
		var a: float = _amp[i] * shelter
		if depth < wl * 0.5:
			a *= tanh(TAU / wl * maxf(depth, 0.0))
		if a <= 0.0:
			continue
		var f: float = _kx[i] * p.x + _kz[i] * p.y + _omega[i] * t + _phase[i]
		var s: float = a * sin(f)
		ox -= _ux[i] * s
		oy += a * cos(f)
		oz -= _uz[i] * s
	return Vector3(ox, oy, oz)


func rest_point(p: Vector2, t: float) -> Vector2:
	_ensure()
	return _rest(p, t)


func _rest(p: Vector2, t: float) -> Vector2:
	var q: Vector2 = p
	for i in Waves.cfg().fft_height_steps:
		var dsp: Vector3 = _disp(q, t)
		q = Vector2(p.x - dsp.x, p.y - dsp.z)
	return q


func height(p: Vector2, t: float) -> float:
	_ensure()
	return _disp(_rest(p, t), t).y


func velocity(p: Vector2, t: float) -> Vector3:
	_ensure()
	var shelter: float = Waves.shelter_at(p)
	var depth: float = Seabed.depth(p)
	var out := Vector3.ZERO
	for i in _amp.size():
		var a: float = _amp[i] * shelter * Waves.shallow_factor(depth, _wl[i])
		if a <= 0.0:
			continue
		var om: float = _omega[i]
		var f: float = _kx[i] * p.x + _kz[i] * p.y + om * t + _phase[i]
		var c: float = a * om * cos(f)
		out += Vector3(-_ux[i] * c, -a * om * sin(f), -_uz[i] * c)
	return out


func update_sea_state(dt: float, wind_mps: float, wind_from: float) -> void:
	super(dt, wind_mps, wind_from)
	refresh_seed()


func render_node() -> Node3D:
	return FftOcean.new(self)


## Exact sum of every cell of every cascade at rest point p (what the GPU FFT computes), for
## tests and the GPU readback check. Slow: M^2 cells per cascade (cached per spectrum).
func full_displacement(p: Vector2, t: float) -> Vector3:
	_ensure()
	var c: WaterConfig = Waves.cfg()
	var beta: float = tile_angle(Waves.sea_dir)
	var xt: Vector2 = p.rotated(beta)
	var out := Vector3.ZERO
	for ci in cascades.size():
		var ds: float = (
			c.fft_displacement_scale[ci] if ci < c.fft_displacement_scale.size() else 1.0
		)
		if ds > 0.0:
			out += full_cascade(ci, xt, t) * ds * _norm
	var h := Vector2(out.x, out.z).rotated(-beta)
	return Vector3(h.x, out.y, h.y)


## One cascade's exact field at tile-frame point xt, unscaled, in the tile frame. Every cell
## k contributes h(k) e^(i k.x) with h(k) = A(k) e^(i w t) + conj(A(-k)) e^(-i w t), -k taken
## as the GPU takes it; tile x pairs with spectral y (the GPU FFT output is transposed).
func full_cascade(ci: int, xt: Vector2, t: float) -> Vector3:
	if _full_version != spectrum_version:
		_build_full()
	var cells: PackedFloat64Array = _full[ci]
	var out := Vector3.ZERO
	var i: int = 0
	while i < cells.size():
		var om: float = cells[i + 6] * t
		var ec: float = cos(om)
		var es: float = sin(om)
		var hr: float = cells[i] * ec - cells[i + 1] * es + cells[i + 2] * ec - cells[i + 3] * es
		var hi: float = cells[i] * es + cells[i + 1] * ec - cells[i + 2] * es - cells[i + 3] * ec
		var f: float = cells[i + 4] * xt.x + cells[i + 5] * xt.y
		var cf: float = cos(f)
		var sf: float = sin(f)
		var re: float = hr * cf - hi * sf
		var im: float = hr * sf + hi * cf
		var k: float = cells[i + 7]
		out += Vector3(-im * cells[i + 4] / k, re, -im * cells[i + 5] / k)
		i += 8
	return out


## Per cascade, every non-zero cell: A.re, A.im, A(-k).re, A(-k).im, k tile x, k tile z,
## omega, |k|.
func _build_full() -> void:
	_full.clear()
	for p: FftSpectrum.Params in cascades:
		var m: int = p.map_size
		var half: int = m / 2
		var dk: float = TAU / p.tile_m
		var cells := PackedFloat64Array()
		for iy in m:
			for ix in m:
				var a: Vector2 = FftSpectrum.amplitude(ix, iy, p)
				var b: Vector2 = FftSpectrum.amplitude((m - ix) % m, (m - iy) % m, p)
				if a == Vector2.ZERO and b == Vector2.ZERO:
					continue
				var kx: float = (ix - half) * dk
				var ky: float = (iy - half) * dk
				var k: float = sqrt(kx * kx + ky * ky) + 1e-6
				var om: float = FftSpectrum.dispersion(k, p.depth_m).x
				cells.append_array([a.x, a.y, b.x, b.y, ky, kx, om, k])
		_full.append(cells)
	_full_version = spectrum_version
