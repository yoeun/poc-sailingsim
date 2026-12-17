class_name SeaProbe
extends RefCounted
## Issue #118: 200 seeded heights, velocities and normals of the sea as it was before the big seas
## (tests/fixtures/waves/plain_sea.txt, written at 548aa93): the sea with big seas off must give
## exactly these numbers (kept as the hexadecimal bytes of 64-bit floats: JSON text rounds).

const FIXTURE: String = "res://tests/fixtures/waves/plain_sea.txt"
const N: int = 200


## [height, vx, vy, vz, nx, ny, nz] per point. Sets and restores the Waves and Seabed state.
static func sample() -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = 118
	Waves.reset_phase()
	Seabed.depth_override = func(p: Vector2) -> float: return 2.0 + absf(p.x) * 0.05
	Waves.shelter_fn = func(p: Vector2) -> float: return clampf(0.2 + absf(p.y) * 0.002, 0.0, 1.0)
	var out := PackedFloat64Array()
	for i: int in N:
		Waves.sea_scale = rng.randf_range(0.15, 7.0)
		Waves.sea_dir = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
		Waves.time = rng.randf_range(0.0, 5000.0)
		var p := Vector2(rng.randf_range(-900.0, 900.0), rng.randf_range(-900.0, 900.0))
		var h: float = Waves.height(p)
		var v: Vector3 = Waves.velocity(p)
		var n: Vector3 = Waves.normal(p)
		out.append_array([h, v.x, v.y, v.z, n.x, n.y, n.z])
	Seabed.depth_override = Callable()
	Waves.shelter_fn = Callable()
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Waves.time = 0.0
	return out.to_byte_array().hex_encode()
