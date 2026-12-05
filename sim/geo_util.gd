class_name GeoUtil
extends RefCounted
## Local equirectangular conversion between world (x, z) metres and latitude/longitude.

const M_PER_DEG_LAT: float = 110574.0
const M_PER_DEG_LON_EQ: float = 111320.0

static var origin_lat_deg: float = 15.0
static var origin_lon_deg: float = -61.0


## Returns (lat_deg, lon_deg) for world point p = (x, z).
## Vector2 is single precision (about 1e-6 deg, 0.1 m): fine for display.
## Use to_lat_deg / to_lon_deg when full precision matters.
static func to_latlon(p: Vector2) -> Vector2:
	return Vector2(to_lat_deg(p), to_lon_deg(p))


## Latitude in degrees (double precision) of world point p = (x, z).
static func to_lat_deg(p: Vector2) -> float:
	return origin_lat_deg - p.y / M_PER_DEG_LAT


## Longitude in degrees (double precision) of world point p = (x, z).
static func to_lon_deg(p: Vector2) -> float:
	return origin_lon_deg + p.x / (M_PER_DEG_LON_EQ * cos(deg_to_rad(origin_lat_deg)))


static func from_latlon(lat_deg: float, lon_deg: float) -> Vector2:
	var x: float = (lon_deg - origin_lon_deg) * M_PER_DEG_LON_EQ * cos(deg_to_rad(origin_lat_deg))
	var z: float = -(lat_deg - origin_lat_deg) * M_PER_DEG_LAT
	return Vector2(x, z)
