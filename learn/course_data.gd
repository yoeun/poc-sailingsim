class_name CourseData
extends Resource
## A Learn course (ticket 57): its lessons in the recommended order. Files: data/courses/<id>.tres.

const DIR := "res://data/courses/"
const IDS: Array[StringName] = [&"keelboat", &"coastal", &"test"]

@export var id: StringName
@export var title_key: String  # "COURSE_KEELBOAT" = "Keelboat", "COURSE_COASTAL" = "Coastal Cruising"
@export var lesson_ids: Array[StringName] = []  # in order; files data/lessons/<course>/<id>.tres
@export var hidden: bool = false  # true for the test course (shown only with the debug menu)


static func path_for(course_id: StringName) -> String:
	return DIR + String(course_id) + ".tres"


static func load_course(course_id: StringName) -> CourseData:
	var p: String = path_for(course_id)
	if not ResourceLoader.exists(p):
		return null
	return load(p) as CourseData


## The next lesson id after lesson_id in this course (&"" after the last).
func next_after(lesson_id: StringName) -> StringName:
	var i: int = lesson_ids.find(lesson_id)
	if i < 0 or i + 1 >= lesson_ids.size():
		return &""
	return lesson_ids[i + 1]
