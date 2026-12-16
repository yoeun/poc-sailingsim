class_name GerstnerBackend
extends WaveBackend
## The #34 sea: a few Gerstner waves from WaterConfig.components. The ocean shader
## (shaders/ocean.gdshader) uses the same formula, so what you see is what the hull floats on.

const G := 9.81
const HEIGHT_STEPS := 5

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
	):
		return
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
		_comps.append(w)
		var k: float = TAU / w.w
		_dx.append(w.x)
		_dy.append(w.y)
		_amp.append(w.z)
		_wl.append(w.w)
		_k.append(k)
		_omega.append(sqrt(G * k))
		_hcap.append(c.steepness / (4.0 * k))


func displacement(p: Vector2, t: float) -> Vector3:
	_ensure_cache()
	return _disp(p, t)


## displacement() without the cache check (callers check once).
func _disp(p: Vector2, t: float) -> Vector3:
	var shelter: float = Waves.shelter_at(p)
	var depth: float = Seabed.depth(p)
	var ox: float = 0.0
	var oy: float = 0.0
	var oz: float = 0.0
	for i in _comps.size():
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


func rest_point(p: Vector2, t: float) -> Vector2:
	_ensure_cache()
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
	return _disp(_rest(p, t), t).y


## Issue #117: one rest-point solve, then the height and the analytic slope of the displaced surface
## in one loop (the tangents and the normal as gerstner_vertex in ocean.gdshader).
func height_slope(p: Vector2, t: float) -> Vector3:
	_ensure_cache()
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
	for i in _comps.size():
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
	var shelter: float = Waves.shelter_at(p)
	var depth: float = Seabed.depth(p)
	var out := Vector3.ZERO
	for i in _comps.size():
		var a: float = _amp[i] * shelter * Waves.shallow_factor(depth, _wl[i])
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
