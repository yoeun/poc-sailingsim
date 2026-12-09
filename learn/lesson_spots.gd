class_name LessonSpots
extends Resource
## Named lesson start positions in the lessons' region, the Calder Islands (ticket 64):
## data/lessons/spots.tres.
## id -> { "pos": Vector2 (world x, z), "heading_deg": float }; the lee shore line also has
## "a" and "b" (two points 1 km apart on Mount Ashby's 5 m contour). tests/test_lesson_spots.gd
## checks every spot's constraint. Lesson files name a spot in LessonData.start_spot.

const PATH := "res://data/lessons/spots.tres"

static var _cache: LessonSpots

@export var spots: Dictionary = {}


## The spot's dictionary ({} when unknown).
static func get_spot(id: StringName) -> Dictionary:
	if _cache == null:
		_cache = load(PATH) as LessonSpots
	if _cache == null:
		return {}
	return _cache.spots.get(String(id), _cache.spots.get(id, {})) as Dictionary


static func pos(id: StringName) -> Vector2:
	return get_spot(id).get("pos", Vector2.ZERO) as Vector2


static func heading_deg(id: StringName) -> float:
	return float(get_spot(id).get("heading_deg", 0.0))
