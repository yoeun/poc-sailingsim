class_name CourseData
extends Resource
## A Learn course (ticket 57): its lessons in the recommended order. Files: data/courses/<id>.tres.

const DIR := "res://data/courses/"
const IDS: Array[StringName] = [&"keelboat", &"coastal", &"test"]

@export var id: StringName
@export var title_key: String  # "COURSE_KEELBOAT" = "Keelboat", "COURSE_COASTAL" = "Coastal Cruising"
@export var lesson_ids: Array[StringName] = []  # in order; files data/lessons/<course>/<id>.tres
@export var hidden: bool = false  # true for the test course (shown only with the debug menu)
## Ticket 64: parent lesson id -> its child lesson ids in order (C13's emergency scenarios). The
## children's files sit beside the parent's; the parent passes when every child has passed.
@export var sub_lessons: Dictionary = {}


static func path_for(course_id: StringName) -> String:
	return DIR + String(course_id) + ".tres"


static func load_course(course_id: StringName) -> CourseData:
	var p: String = path_for(course_id)
	if not ResourceLoader.exists(p):
		return null
	return load(p) as CourseData


## The child lesson ids of parent_id (empty for a plain lesson).
func children_of(parent_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: Variant in sub_lessons.get(parent_id, []):
		out.append(StringName(str(id)))
	return out


## The parent id of a child lesson (&"" when lesson_id is not a child here).
func parent_of(lesson_id: StringName) -> StringName:
	for p: Variant in sub_lessons.keys():
		if children_of(StringName(str(p))).has(lesson_id):
			return StringName(str(p))
	return &""


## The next lesson id after lesson_id in this course (&"" after the last).
func next_after(lesson_id: StringName) -> StringName:
	var p: StringName = parent_of(lesson_id)
	if p != &"":
		var kids: Array[StringName] = children_of(p)
		var k: int = kids.find(lesson_id)
		if k + 1 < kids.size():
			return kids[k + 1]
		lesson_id = p
	var i: int = lesson_ids.find(lesson_id)
	if i < 0 or i + 1 >= lesson_ids.size():
		return &""
	return lesson_ids[i + 1]
