class_name HullOutline
extends RefCounted
## The hull's waterline outline for contact (ticket 65): 12 points in the boat frame, x forward
## of the centre of gravity and y to starboard, metres. Other boats scale it to their length.

const _STARBOARD: Array[Vector2] = [
	Vector2(3.6, 0.95),
	Vector2(2.0, 1.55),
	Vector2(0.0, 1.78),
	Vector2(-2.4, 1.65),
	Vector2(-4.4, 1.35),
]
const _BOW_X: float = 4.87
const _STERN_X: float = -4.87


## The design sloop: bow, the starboard side aft, stern, the port side forward.
static func sloop32() -> PackedVector2Array:
	var out := PackedVector2Array([Vector2(_BOW_X, 0.0)])
	for p: Vector2 in _STARBOARD:
		out.append(p)
	out.append(Vector2(_STERN_X, 0.0))
	for i: int in range(_STARBOARD.size() - 1, -1, -1):
		out.append(Vector2(_STARBOARD[i].x, -_STARBOARD[i].y))
	return out


## `src` scaled uniformly so its bow-to-stern length is length_m.
static func scaled(src: PackedVector2Array, length_m: float) -> PackedVector2Array:
	var lo: float = INF
	var hi: float = -INF
	for p: Vector2 in src:
		lo = minf(lo, p.x)
		hi = maxf(hi, p.x)
	var k: float = length_m / maxf(hi - lo, 1e-6)
	var out := PackedVector2Array()
	for p: Vector2 in src:
		out.append(p * k)
	return out


## The outline with each edge split into `parts` equal pieces (the vertices first, in order).
static func subdivided(src: PackedVector2Array, parts: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in src.size():
		var a: Vector2 = src[i]
		var b: Vector2 = src[(i + 1) % src.size()]
		for k: int in maxi(parts, 1):
			out.append(a.lerp(b, float(k) / float(maxi(parts, 1))))
	return out


## Largest distance of an outline point from the origin (a bounding circle), metres.
static func radius(src: PackedVector2Array) -> float:
	var r: float = 0.0
	for p: Vector2 in src:
		r = maxf(r, p.length())
	return r


## The point on the closed polygon's boundary nearest q, and whether q is inside:
## Vector3(x, y, 1 inside / 0 outside). The polygon must be convex (any winding).
static func closest_on_boundary(poly: PackedVector2Array, q: Vector2) -> Vector3:
	var n: int = poly.size()
	var best: Vector2 = poly[0]
	var best_d2: float = INF
	var pos_side: bool = false
	var neg_side: bool = false
	for i: int in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var ab: Vector2 = b - a
		var cr: float = ab.cross(q - a)
		if cr > 0.0:
			pos_side = true
		elif cr < 0.0:
			neg_side = true
		var t: float = clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-12), 0.0, 1.0)
		var c: Vector2 = a + ab * t
		var d2: float = c.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			best = c
	var inside: bool = not (pos_side and neg_side)
	return Vector3(best.x, best.y, 1.0 if inside else 0.0)
