class_name Seabed
extends RefCounted
## Seabed query API. Stub until ticket 54 supplies real region data behind this exact API.

enum Bottom { SAND, MUD, CORAL, ROCK, WEED, LAND }

const STUB_DEPTH_M: float = 50.0

## Test and scenario hooks: when valid, depth()/bottom() return these instead.
static var depth_override: Callable = Callable()  # func(p: Vector2) -> float
static var bottom_override: Callable = Callable()  # func(p: Vector2) -> Seabed.Bottom


## Metres of water below mean sea level at world (x, z).
static func depth(p: Vector2) -> float:
	if depth_override.is_valid():
		return float(depth_override.call(p))
	return STUB_DEPTH_M


static func bottom(p: Vector2) -> Bottom:
	if bottom_override.is_valid():
		return bottom_override.call(p) as Bottom
	return Bottom.SAND


static func holding_factor(b: Bottom) -> float:
	match b:
		Bottom.SAND:
			return 1.0
		Bottom.MUD:
			return 0.8
		Bottom.CORAL:
			return 0.4
		Bottom.ROCK:
			return 0.25
		Bottom.WEED:
			return 0.5
	return 0.0
