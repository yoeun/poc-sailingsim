class_name FftSpectrum
extends RefCounted
## CPU copy of the GodotOceanWaves spectrum (addons/ocean_waves/shaders/compute/
## spectrum_compute.glsl, ticket 45): the same hash, Gaussian, TMA spectrum and Hasselmann
## spreading, so the CPU knows every cell's complex amplitude the GPU FFT starts from.
## Cell id (ix, iy) in 0..M-1 has spectral wave vector k = (id - M/2) * 2 pi / tile.

const G := 9.81
const MASK := 0xFFFFFFFF
const INV_INT_MAX := 1.0 / 2147483648.0  # GLSL float(0x7FFFFFFF) rounds to 2^31


## Spectrum parameters of one cascade, as the GPU push constants get them.
class Params:
	extends RefCounted
	var seed := Vector2i.ZERO
	var tile_m: float = 300.0
	var map_size: int = 256
	var wind_mps: float = 7.0
	var fetch_m: float = 100e3
	var depth_m: float = 200.0
	var swell: float = 0.8
	var detail: float = 1.0
	var spread: float = 0.2
	var angle: float = 0.0
	var alpha: float = 0.0
	var omega_p: float = 0.0

	func _init(wind: float = 7.0, fetch: float = 100e3) -> void:
		wind_mps = wind
		fetch_m = fetch
		alpha = FftSpectrum.jonswap_alpha(wind, fetch)
		omega_p = FftSpectrum.jonswap_peak(wind, fetch)


static func jonswap_alpha(wind_mps: float, fetch_m: float) -> float:
	return 0.076 * pow(wind_mps * wind_mps / (fetch_m * G), 0.22)


static func jonswap_peak(wind_mps: float, fetch_m: float) -> float:
	return 22.0 * pow(G * G / (wind_mps * fetch_m), 1.0 / 3.0)


## (a * b) mod 2^32 without overflowing 64-bit ints.
static func mul32(a: int, b: int) -> int:
	var lo: int = (a * (b & 0xFFFF)) & MASK
	var hi: int = ((a * (b >> 16)) & 0xFFFF) << 16
	return (lo + hi) & MASK


## The shader's hash(uvec2): two uniform numbers in [0, 1].
static func hash2(x: int, y: int) -> Vector2:
	var ux: int = x & MASK
	var uy: int = y & MASK
	var h: int = (uy + 374761393 + mul32(ux, 3266489917)) & MASK
	h = mul32(2246822519, h ^ (h >> 15))
	h = mul32(3266489917, h ^ (h >> 13))
	var n: int = h ^ (h >> 16)
	var n2: int = mul32(n, 48271)
	return Vector2(float((n >> 1) & 0x7FFFFFFF), float((n2 >> 1) & 0x7FFFFFFF)) * INV_INT_MAX


## Box-Muller: a pair of standard normal numbers.
static func gaussian(u: Vector2) -> Vector2:
	var r: float = sqrt(-2.0 * log(maxf(u.x, 1e-12)))
	var th: float = TAU * u.y
	return Vector2(r * cos(th), r * sin(th))


## (omega, d omega / d k) for wave number k in water of depth d.
static func dispersion(k: float, depth: float) -> Vector2:
	var a: float = k * depth
	var b: float = tanh(a)
	var w: float = sqrt(G * k * b)
	return Vector2(w, 0.5 * G * (b + a * (1.0 - b * b)) / w)


static func _lh_norm(s: float) -> float:
	var a: float = sqrt(s)
	if s < 0.4:
		return 0.5 / PI + s * (0.220636 + s * (-0.109 + s * 0.090))
	return (a * 0.5 + (1.0 / a) * 0.0625) / sqrt(PI)


static func _hasselmann(w: float, p: Params, theta: float) -> float:
	var r: float = w / p.omega_p
	var s: float
	if w <= p.omega_p:
		s = 6.97 * pow(absf(r), 4.06)
	else:
		s = 9.77 * pow(absf(r), -2.33 - 1.45 * (p.wind_mps * p.omega_p / G - 1.17))
	var s_xi: float = 16.0 * tanh(p.omega_p / w) * p.swell * p.swell
	var ss: float = s + s_xi
	return _lh_norm(ss) * pow(absf(cos((theta - p.angle) * 0.5)), 2.0 * ss)


static func _tma(w: float, p: Params) -> float:
	var sigma: float = 0.07 if w <= p.omega_p else 0.09
	var dw: float = w - p.omega_p
	var r: float = exp(-dw * dw / (2.0 * sigma * sigma * p.omega_p * p.omega_p))
	var jonswap: float = (
		(p.alpha * G * G) / pow(w, 5.0) * exp(-1.25 * pow(p.omega_p / w, 4.0)) * pow(3.3, r)
	)
	var w_h: float = minf(w * sqrt(p.depth_m / G), 2.0)
	var att: float = 0.5 * w_h * w_h if w_h <= 1.0 else 1.0 - 0.5 * (2.0 - w_h) * (2.0 - w_h)
	return jonswap * att


## Complex amplitude (re, im) of cell (ix, iy): get_spectrum_amplitude() in the shader.
static func amplitude(ix: int, iy: int, p: Params) -> Vector2:
	var dk: float = TAU / p.tile_m
	var half: float = p.map_size * 0.5
	var kx: float = (ix - half) * dk
	var ky: float = (iy - half) * dk
	var k: float = sqrt(kx * kx + ky * ky) + 1e-6
	var theta: float = atan2(kx, ky)
	var disp: Vector2 = dispersion(k, p.depth_m)
	var w: float = disp.x
	var w_norm: float = disp.y / k * dk * dk
	var s: float = _tma(w, p)
	if s <= 0.0:
		return Vector2.ZERO
	var d: float = (
		lerpf(0.5 / PI, _hasselmann(w, p, theta), 1.0 - p.spread)
		* exp(-(1.0 - p.detail) * (1.0 - p.detail) * k * k)
	)
	var g: Vector2 = gaussian(hash2(ix + p.seed.x, iy + p.seed.y))
	return g * sqrt(2.0 * s * d * w_norm)
