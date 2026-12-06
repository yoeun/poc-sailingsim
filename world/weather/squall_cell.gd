class_name SquallCell
extends RefCounted
## One squall cell (ticket 17): a disc of dark cloud and heavy rain that travels with the wind.
## Inside it the wind is stronger (x 1 + boost); at its leading (downwind) edge the speed jumps
## across front_m and the direction veers clockwise by `veer`, a shift that stays through the
## front half of the cell and fades out towards its centre.

const RAIN_EDGE_M: float = 100.0  # the rain and the darkness reach full strength this far in
const VEER_FULL_ALONG: float = 0.25  # the front half: veer at full from here to the leading edge
const MAX_FRONT_SHARE: float = 0.5  # the front is never wider than this share of the radius

var center: Vector2
var radius: float = 500.0
var velocity: Vector2  # m/s, the way it travels (with the wind)
var boost: float = 0.6  # wind speed + this fraction inside
var veer: float = 0.4  # radians clockwise at the leading edge
var age: float = 0.0  # seconds since it formed
var life: float = 3600.0  # seconds; it ends at this age at the latest
var front_m: float = 150.0
var warned: bool = false  # the HUD warning for this cell has been given


## (speed multiplier, veer in radians) the cell puts on the wind at p.
func factor_at(p: Vector2) -> Vector2:
	var d: Vector2 = p - center
	var r: float = d.length()
	if r >= radius:
		return Vector2(1.0, 0.0)
	var ramp: float = smoothstep(radius, radius - front_width(), r)
	var along: float = 0.0
	if velocity.length_squared() > 1e-9:
		along = d.dot(velocity.normalized()) / radius
	var front: float = smoothstep(0.0, VEER_FULL_ALONG, along)
	return Vector2(1.0 + boost * ramp, veer * ramp * front)


## The width of the leading-edge band (m): front_m, at most half the radius for a small cell.
func front_width() -> float:
	return minf(front_m, radius * MAX_FRONT_SHARE)


## 0..1 inside the cell: 0 outside, 1 more than RAIN_EDGE_M in (rain and darkness follow it).
func inside_at(p: Vector2) -> float:
	return smoothstep(radius, maxf(radius - RAIN_EDGE_M, 0.0), p.distance_to(center))


func to_dict() -> Dictionary:
	return {
		"center": [center.x, center.y],
		"radius": radius,
		"velocity": [velocity.x, velocity.y],
		"boost": boost,
		"veer": veer,
		"age": age,
		"life": life,
		"front_m": front_m,
		"warned": warned,
	}


static func from_dict(d: Dictionary) -> SquallCell:
	var c := SquallCell.new()
	var ce: Array = d.get("center", [0.0, 0.0])
	c.center = Vector2(float(ce[0]), float(ce[1]))
	c.radius = float(d.get("radius", c.radius))
	var v: Array = d.get("velocity", [0.0, 0.0])
	c.velocity = Vector2(float(v[0]), float(v[1]))
	c.boost = float(d.get("boost", c.boost))
	c.veer = float(d.get("veer", c.veer))
	c.age = float(d.get("age", 0.0))
	c.life = float(d.get("life", c.life))
	c.front_m = float(d.get("front_m", c.front_m))
	c.warned = bool(d.get("warned", false))
	return c
