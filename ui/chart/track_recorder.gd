class_name TrackRecorder
extends RefCounted
## The boat's recent track for the charts (ticket 20): a point every SPACING_M, the last MAX_M of
## track kept. World owns one and updates it every physics tick; a new game or a tow clears it.

const SPACING_M := 20.0
const MAX_M := 9260.0  # last 5 nm

var points: PackedVector2Array = PackedVector2Array()
var length_m: float = 0.0  # along the kept points


## Appends pos when it is SPACING_M from the last point; drops the oldest points beyond MAX_M.
func update(pos: Vector2) -> void:
	var n: int = points.size()
	if n == 0:
		points.append(pos)
		return
	var step: float = points[n - 1].distance_to(pos)
	if step < SPACING_M:
		return
	points.append(pos)
	length_m += step
	var drop: int = 0
	while length_m > MAX_M and drop < points.size() - 2:
		var first: float = points[drop].distance_to(points[drop + 1])
		if length_m - first < MAX_M:
			break
		length_m -= first
		drop += 1
	if drop > 0:
		points = points.slice(drop)


func clear() -> void:
	points = PackedVector2Array()
	length_m = 0.0


## Ticket 25: the track as [x, z] pairs.
func to_dict() -> Dictionary:
	var pts: Array = []
	for p: Vector2 in points:
		pts.append([p.x, p.y])
	return {"points": pts, "length_m": length_m}


func from_dict(d: Dictionary) -> void:
	points = PackedVector2Array()
	for e: Variant in d.get("points", []):
		var a: Array = e
		points.append(Vector2(float(a[0]), float(a[1])))
	length_m = float(d.get("length_m", 0.0))
