class_name GerstnerBackend
extends WaveBackend
## The #34 sea: a few Gerstner waves from WaterConfig.components. The ocean shader
## (shaders/ocean.gdshader) uses the same formula, so what you see is what the hull floats on.
## Issue #118: with Waves.swell set, its long waves follow the wind waves in the same sum. Their
## crests move the water sideways by metres, so the rest point then comes from Newton steps on the
## surface's own slopes (_sum); without them every query runs the code from before, bit for bit.

const G := 9.81
const HEIGHT_STEPS := 5
const NEWTON_STEPS := 3  # with long waves

# per-component cache (_ensure_cache)
var _ck_cfg: WaterConfig
var _ck_scale: float = NAN
var _ck_dir: Vector2 = Vector2.ZERO
var _ck_amp: float = NAN
var _ck_len: float = NAN
var _ck_steep: float = NAN
var _ck_comps: Array[Vector3] = []
var _comps: Array[Vector4] = []
var _dx: PackedFloat64Array = PackedFloat64Array()
var _dy: PackedFloat64Array = PackedFloat64Array()
var _amp: PackedFloat64Array = PackedFloat64Array()
var _wl: PackedFloat64Array = PackedFloat64Array()
var _k: PackedFloat64Array = PackedFloat64Array()
var _omega: PackedFloat64Array = PackedFloat64Array()
var _hcap: PackedFloat64Array = PackedFloat64Array()
var _sp_f0: PackedFloat64Array = PackedFloat64Array()  # surface_prepare: phase at t, mod TAU
var _sp_t: float = NAN  # the wave clock of the last surface_prepare
var _n_wind: int = 0  # components before the long waves
var _ck_swell: Swell
var _ck_version: int = -1
var _swell: Swell  # Waves.swell while its waves have height, else null
# _sum()'s results: displacement, height slopes, horizontal stretch
var _la: PackedFloat64Array = PackedFloat64Array()
var _ox: float = 0.0
var _oy: float = 0.0
var _oz: float = 0.0
var _hx: float = 0.0
var _hz: float = 0.0
var _xx: float = 0.0
var _xz: float = 0.0
var _zz: float = 0.0


func components() -> Array[Vector4]:
	_ensure_cache()
	return _comps


## Rebuilds the per-component cache when the sea state or the config changed (once a tick at
## most in play, instead of on every height or velocity query).
func _ensure_cache() -> void:
	var c: WaterConfig = Waves.cfg()
	if (
		c == _ck_cfg
		and Waves.sea_scale == _ck_scale
		and Waves.sea_dir == _ck_dir
		and c.amp_scale == _ck_amp
		and c.wavelength_scale == _ck_len
		and c.steepness == _ck_steep
		and c.components == _ck_comps
		and Waves.swell == _ck_swell
		and (_ck_swell == null or _ck_swell.version == _ck_version)
	):
		return
	_ck_swell = Waves.swell
	_ck_version = _ck_swell.version if _ck_swell != null else -1
	_swell = _ck_swell if _ck_swell != null and _ck_swell.amplitude() > 0.0 else null
	_ck_cfg = c
	_ck_scale = Waves.sea_scale
	_ck_dir = Waves.sea_dir
	_ck_amp = c.amp_scale
	_ck_len = c.wavelength_scale
	_ck_steep = c.steepness
	_ck_comps = c.components.duplicate()
	_comps = []
	_dx.clear()
	_dy.clear()
	_amp.clear()
	_wl.clear()
	_k.clear()
	_omega.clear()
	_hcap.clear()
	var len_mul: float = sqrt(Waves.sea_scale) * c.wavelength_scale
	var amp_mul: float = Waves.sea_scale * c.amp_scale
	for comp: Vector3 in c.components:
		var d: Vector2 = Waves.sea_dir.rotated(comp.x).normalized()
		var w := Vector4(d.x, d.y, comp.y * amp_mul, comp.z * len_mul)
		_add_component(w, c)
	_n_wind = _comps.size()
	for i: int in Swell.SETS * Swell.PER_SET:
		_add_component(_ck_swell.waves[i] if _ck_swell != null else Vector4(0, 1, 0, 1), c)


func _add_component(w: Vector4, c: WaterConfig) -> void:
	_comps.append(w)
	var k: float = TAU / w.w
	_dx.append(w.x)
	_dy.append(w.y)
	_amp.append(w.z)
	_wl.append(w.w)
	_k.append(k)
	_omega.append(sqrt(G * k))
	_hcap.append(c.steepness / (4.0 * k))


## Each component's amplitude at rest point p into _la: shelter and depth, and for the long waves
## each set's own shelter and Swell.depth_factor() (wave_amps() in ocean.gdshader).
func _local(p: Vector2) -> void:
	if _la.size() != _comps.size():
		_la.resize(_comps.size())
	var shelter: float = Waves.shelter_at(p)
	var depth: float = Seabed.depth(p)
	for i: int in _n_wind:
		_la[i] = maxf(_amp[i] * shelter * Waves.shallow_factor(depth, _wl[i]), 0.0)
	_local_long(p, depth)


func _local_long(p: Vector2, depth: float) -> void:
	var total: float = 0.0
	for s: int in Swell.SETS:
		var i0: int = _n_wind + s * Swell.PER_SET
		var sh: float = 0.0
		if _swell != null and _amp[i0] > 0.0:
			sh = Waves.swell_shelter_at(p, _swell.dirs[s])
		for i: int in range(i0, i0 + Swell.PER_SET):
			_la[i] = _amp[i] * sh
			total += _la[i]
	if total <= 0.0:
		return
	var f: float = _swell.depth_factor(total, depth)
	for i: int in range(_n_wind, _la.size()):
		_la[i] *= f


func local_amps(p: Vector2) -> PackedFloat64Array:
	_ensure_cache()
	_local(p)
	return _la.duplicate()


## The displaced surface at rest point q with every wave: _ox.._zz (as height_slope()).
func _sum(q: Vector2, t: float) -> void:
	_local(q)
	_accumulate(q, t)


## _sum() with the amplitudes in _la as they are (_local or surface_at_in set them).
func _accumulate(q: Vector2, t: float) -> void:
	_ox = 0.0
	_oy = 0.0
	_oz = 0.0
	_hx = 0.0
	_hz = 0.0
	_xx = 0.0
	_xz = 0.0
	_zz = 0.0
	for i: int in _la.size():
		var a: float = _la[i]
		if a <= 0.0:
			continue
		var dx: float = _dx[i]
		var dz: float = _dy[i]
		var k: float = _k[i]
		var f: float = k * (dx * q.x + dz * q.y) - _omega[i] * t + Waves.phase(i)
		var s: float = sin(f)
		var c: float = cos(f)
		var h: float = minf(_hcap[i], a)
		_ox += dx * h * c
		_oy += a * s
		_oz += dz * h * c
		var ac: float = a * k * c
		_hx += dx * ac
		_hz += dz * ac
		var hs: float = h * k * s
		_xx += dx * dx * hs
		_xz += dx * dz * hs
		_zz += dz * dz * hs


## _rest() with long waves; leaves the surface there in _ox.._zz. `again` is false for a caller that
## has set _la itself and holds it over the steps (surface_at_in).
func _solve(p: Vector2, t: float, again: bool = true) -> Vector2:
	var q: Vector2 = p
	if again:
		_sum(q, t)
	else:
		_accumulate(q, t)
	for i: int in NEWTON_STEPS:
		var rx: float = q.x + _ox - p.x
		var rz: float = q.y + _oz - p.y
		var ja: float = 1.0 - _xx
		var jd: float = 1.0 - _zz
		var det: float = maxf(ja * jd - _xz * _xz, 0.05)
		q -= Vector2(jd * rx + _xz * rz, _xz * rx + ja * rz) / det
		if again:
			_sum(q, t)
		else:
			_accumulate(q, t)
	return q


func swell_height(p: Vector2, t: float) -> float:
	_ensure_cache()
	if _swell == null:
		return 0.0
	if _la.size() != _comps.size():
		_la.resize(_comps.size())
	var q: Vector2 = p
	var y: float = 0.0
	for step: int in 2:
		_local_long(q, Seabed.depth(q))
		var ox: float = 0.0
		var oz: float = 0.0
		y = 0.0
		for i: int in range(_n_wind, _la.size()):
			var a: float = _la[i]
			if a <= 0.0:
				continue
			var f: float = _k[i] * (_dx[i] * q.x + _dy[i] * q.y) - _omega[i] * t + Waves.phase(i)
			y += a * sin(f)
			if step == 0:
				var h: float = minf(_hcap[i], a) * cos(f)
				ox += _dx[i] * h
				oz += _dy[i] * h
		q = p - Vector2(ox, oz)
	return y


func displacement(p: Vector2, t: float) -> Vector3:
	_ensure_cache()
	if _swell != null:
		_sum(p, t)
		return Vector3(_ox, _oy, _oz)
	return _disp(p, t)


## displacement() of the wind waves alone, without the cache check (callers check once).
func _disp(p: Vector2, t: float) -> Vector3:
	var shelter: float = Waves.shelter_at(p)
	var depth: float = Seabed.depth(p)
	var ox: float = 0.0
	var oy: float = 0.0
	var oz: float = 0.0
	for i in _n_wind:
		var wl: float = _wl[i]
		var a: float = _amp[i] * shelter
		if depth < wl * 0.5:
			a *= tanh(TAU / wl * maxf(depth, 0.0))
		if a <= 0.0:
			continue
		var dx: float = _dx[i]
		var dy: float = _dy[i]
		var f: float = _k[i] * (dx * p.x + dy * p.y) - _omega[i] * t + Waves.phase(i)
		var hc: float = minf(_hcap[i], a) * cos(f)
		ox += dx * hc
		oy += a * sin(f)
		oz += dy * hc
	return Vector3(ox, oy, oz)


func surface_prepare(t: float) -> void:
	_ensure_cache()
	_sp_t = t
	var n: int = _comps.size()
	if _sp_f0.size() != n:
		_sp_f0.resize(n)
	for i in n:
		_sp_f0[i] = fposmod(-_omega[i] * t + Waves.phase(i), TAU)


func surface_omegas() -> PackedFloat64Array:
	_ensure_cache()
	return _omega


## The waves summed at p taken as the rest point (the horizontal orbit, at most a wave's own
## amplitude times its slope, is left out: Waves.height inverts it in five steps, 5 x _disp, and
## Waves.normal is four of those). Shelter and the shallow-water factor of each wave are the
## ones _disp applies, from one Seabed.depth lookup. Needs surface_prepare(t) this frame.
func surface_at(p: Vector2, response: PackedFloat64Array = PackedFloat64Array()) -> Vector4:
	return surface_at_in(p, Waves.shelter_at(p), Seabed.depth(p), response)


## surface_at with the shelter and the depth at p given (a caller that re-reads them seldom).
func surface_at_in(
	p: Vector2, shelter: float, depth: float, response: PackedFloat64Array = PackedFloat64Array()
) -> Vector4:
	if _sp_f0.size() != _comps.size() or _sp_t != Waves.time:
		surface_prepare(Waves.time)  # none yet, or the wave clock has moved since
	if _swell != null:
		return _surface_long(p, shelter, depth, response)
	var n: int = _comps.size()
	var scaled: bool = response.size() == 2 * n
	var y: float = 0.0
	var yf: float = 0.0
	var gx: float = 0.0
	var gz: float = 0.0
	for i in _comps.size():
		var wl: float = _wl[i]
		var a: float = _amp[i] * shelter
		if depth < wl * 0.5:
			a *= tanh(TAU / wl * maxf(depth, 0.0))
		if a <= 0.0:
			continue
		var dx: float = _dx[i]
		var dy: float = _dy[i]
		var k: float = _k[i]
		var f: float = k * (dx * p.x + dy * p.y) + _sp_f0[i]
		var s: float = a * sin(f)
		yf += s
		var co: float = cos(f)
		y += s * response[i] + a * co * response[n + i] if scaled else s
		var c: float = a * k * co
		gx += c * dx
		gz += c * dy
	return Vector4(y, gx, gz, yf)


## surface_at_in with the long waves (#118): their own shelter, depth limit and metres of sideways
## orbit, as height() has them. The amplitudes are those at p, held over the rest-point steps.
func _surface_long(
	p: Vector2, shelter: float, depth: float, response: PackedFloat64Array
) -> Vector4:
	var n: int = _comps.size()
	if _la.size() != n:
		_la.resize(n)
	for i: int in _n_wind:
		_la[i] = maxf(_amp[i] * shelter * Waves.shallow_factor(depth, _wl[i]), 0.0)
	_local_long(p, depth)
	var q: Vector2 = _solve(p, Waves.time, false)
	var y: float = _oy
	if response.size() == 2 * n:
		y = 0.0
		for i: int in n:
			var a: float = _la[i]
			if a <= 0.0:
				continue
			var f: float = _k[i] * (_dx[i] * q.x + _dy[i] * q.y) + _sp_f0[i]
			y += a * (sin(f) * response[i] + cos(f) * response[n + i])
	var g: Vector2 = _slope()
	return Vector4(y, g.x, g.y, _oy)


## The slope (dh/dx, dh/dz) of the displaced surface after _sum(): its normal from the two tangents,
## as gerstner_vertex in ocean.gdshader.
func _slope() -> Vector2:
	var m: Vector3 = Vector3(-_xz, _hz, 1.0 - _zz).cross(Vector3(1.0 - _xx, _hx, -_xz))
	return Vector2(-m.x / m.y, -m.z / m.y)


func rest_point(p: Vector2, t: float) -> Vector2:
	_ensure_cache()
	if _swell != null:
		return _solve(p, t)
	return _rest(p, t)


## Fixed-point steps: the rest point q with q + displacement(q).xz = p.
func _rest(p: Vector2, t: float) -> Vector2:
	var q: Vector2 = p
	for i in HEIGHT_STEPS:
		var dsp: Vector3 = _disp(q, t)
		q = Vector2(p.x - dsp.x, p.y - dsp.z)
	return q


func height(p: Vector2, t: float) -> float:
	_ensure_cache()
	if _swell != null:
		_solve(p, t)
		return _oy
	return _disp(_rest(p, t), t).y


## Issue #117: one rest-point solve, then the height and the analytic slope of the displaced surface
## in one loop (the tangents and the normal as gerstner_vertex in ocean.gdshader).
func height_slope(p: Vector2, t: float) -> Vector3:
	_ensure_cache()
	if _swell != null:
		_solve(p, t)
		var g: Vector2 = _slope()
		return Vector3(_oy, g.x, g.y)
	var q: Vector2 = _rest(p, t)
	var shelter: float = Waves.shelter_at(q)
	var depth: float = Seabed.depth(q)
	var h: float = 0.0
	# tx = (1 - xx, hx, -xz) and tz = (-xz, hz, 1 - zz): the surface's tangents along x and z
	var hx: float = 0.0
	var hz: float = 0.0
	var xx: float = 0.0
	var xz: float = 0.0
	var zz: float = 0.0
	for i in _n_wind:
		var wl: float = _wl[i]
		var a: float = _amp[i] * shelter
		if depth < wl * 0.5:
			a *= tanh(TAU / wl * maxf(depth, 0.0))
		if a <= 0.0:
			continue
		var dx: float = _dx[i]
		var dz: float = _dy[i]
		var k: float = _k[i]
		var f: float = k * (dx * q.x + dz * q.y) - _omega[i] * t + Waves.phase(i)
		var s: float = sin(f)
		var ac: float = a * k * cos(f)
		var hs: float = minf(_hcap[i], a) * k * s
		h += a * s
		hx += dx * ac
		hz += dz * ac
		xx += dx * dx * hs
		xz += dx * dz * hs
		zz += dz * dz * hs
	var n: Vector3 = Vector3(-xz, hz, 1.0 - zz).cross(Vector3(1.0 - xx, hx, -xz))
	return Vector3(h, -n.x / n.y, -n.z / n.y)


func velocity(p: Vector2, t: float) -> Vector3:
	_ensure_cache()
	_local(p)
	var out := Vector3.ZERO
	for i in _la.size():
		var a: float = _la[i]
		if a <= 0.0:
			continue
		var om: float = _omega[i]
		var f: float = _k[i] * (_dx[i] * p.x + _dy[i] * p.y) - om * t + Waves.phase(i)
		var hs: float = minf(_hcap[i], a) * om * sin(f)
		out += Vector3(_dx[i] * hs, -a * om * cos(f), _dy[i] * hs)
	return out


func render_node() -> Node3D:
	return GerstnerOcean.new()


## 4 * sqrt(sum(A^2 / 2)) of components().
func significant_height() -> float:
	var s: float = 0.0
	for w: Vector4 in components():
		s += w.z * w.z * 0.5
	return 4.0 * sqrt(s)
