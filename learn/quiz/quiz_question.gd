class_name QuizQuestion
extends Resource
## One multiple-choice question (ticket 63). Four options; option 0 is the right answer (the
## quiz shuffles them when shown). Every text is a key in data/text/quiz_en.csv.

@export var id: StringName
@export var tags: Array[StringName] = []
@export var stem_key: String
@export var option_keys: Array[String] = []  # exactly 4; index 0 is the right answer
@export var explain_key: String  # one or two sentences: why the right answer is right
## &"", &"boat_part", &"chart", &"lights", &"knot", &"mark", &"day_shape"
@export var image_kind: StringName = &""
@export var image_arg: StringName = &""  # part id, chart spot id, lights config, knot id, mark kind
@export var source: String = ""  # "COLREGs Rule 35(c)", "46 CFR 25.30", "seamanship"
## Generated questions carry their text already translated (forecast numbers, bearings): when
## set, they are shown instead of tr(stem_key) / tr(option_keys[i]) / tr(explain_key).
@export var stem_text: String = ""
@export var option_texts: Array[String] = []
@export var explain_text: String = ""


func stem() -> String:
	return stem_text if stem_text != "" else tr(stem_key)


func option(i: int) -> String:
	if i < option_texts.size() and option_texts[i] != "":
		return option_texts[i]
	return tr(option_keys[i]) if i < option_keys.size() else ""


func option_count() -> int:
	return maxi(option_keys.size(), option_texts.size())


func explain() -> String:
	return explain_text if explain_text != "" else tr(explain_key)


func has_tag(any_of: Array) -> bool:
	for t: Variant in any_of:
		if tags.has(StringName(t)):
			return true
	return false
