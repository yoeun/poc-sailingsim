## Shared Gerstner wave model, and the only way the rest of the game asks
## about the water: height(), velocity() and normal().
## The ocean shader and the boat physics both read these values, so what you
## see is what the hull floats on. Keep gerstner() in sync with
## shaders/ocean.gdshader.
extends RefCounted

const G := 9.81

## Each wave: x, y = travel direction (world x, z), z = amplitude (m), w = wavelength (m).
static var waves: Array[Vector4] = [
	Vector4(1.0, 0.0, 0.35, 34.0),
	Vector4(0.8, 0.6, 0.20, 19.0),
	Vector4(0.6, -0.8, 0.12, 11.0),
	Vector4(0.3, 0.95, 0.07, 9.0),
]
static var steepness := 0.55
static var time := 0.0

## Shared sea state: the one setting a future ocean (GodotOceanWaves, Swell)
## would also read. sea_dir is where the waves travel (world x, z),
## sea_scale multiplies wave height (1.0 = moderate sea for ~14 kn of wind).
static var sea_dir := Vector2(0, 1)
static var sea_scale := 1.0


static func displacement(p: Vector2) -> Vector3:
	var out := Vector3.ZERO
	for w: Vector4 in waves:
		if w.z <= 0.0001:
			continue
		var d := Vector2(w.x, w.y).normalized()
		var k := TAU / w.w
		var c := sqrt(G / k)
		var f := k * (d.dot(p) - c * time)
		var h := minf(steepness / (k * 4.0), w.z)
		out += Vector3(d.x * h * cos(f), w.z * sin(f), d.y * h * cos(f))
	return out


## Water height at a world x, z point. Gerstner waves move points sideways, so
## step back a few times to find the surface point that ends up above p.
static func height(p: Vector2) -> float:
	var q := p
	for i in 3:
		var dsp := displacement(q)
		q = p - Vector2(dsp.x, dsp.z)
	return displacement(q).y


## Water particle velocity at the surface (m/s, world x, y, z): the orbital
## motion of the waves. Hull, keel and rudder forces can use the boat's speed
## relative to this. Swap the ocean (GodotOceanWaves, Swell) behind these
## functions and nothing else needs to change.
static func velocity(p: Vector2) -> Vector3:
	var out := Vector3.ZERO
	for w: Vector4 in waves:
		if w.z <= 0.0001:
			continue
		var d := Vector2(w.x, w.y).normalized()
		var k := TAU / w.w
		var omega := sqrt(G * k)
		var f := k * d.dot(p) - omega * time
		var h := minf(steepness / (k * 4.0), w.z)
		# Time derivative of displacement() at a fixed rest point.
		out += Vector3(d.x * h * omega * sin(f), -w.z * omega * cos(f), d.y * h * omega * sin(f))
	return out


## Surface normal from the height field (central differences).
static func normal(p: Vector2, eps := 0.5) -> Vector3:
	var hx := height(p + Vector2(eps, 0.0)) - height(p - Vector2(eps, 0.0))
	var hz := height(p + Vector2(0.0, eps)) - height(p - Vector2(0.0, eps))
	return Vector3(-hx, 2.0 * eps, -hz).normalized()
