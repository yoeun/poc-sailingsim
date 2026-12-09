class_name LogbookData
extends Resource
## The Cruise skills logbook's rows in screen order (ticket 42): data/logbook.tres.

const PATH := "res://data/logbook.tres"

@export var rows: Array[LogbookRow] = []


static func load_default() -> LogbookData:
	var d := load(PATH) as LogbookData
	return d if d != null else LogbookData.new()


func row(id: StringName) -> LogbookRow:
	for r: LogbookRow in rows:
		if r.id == id:
			return r
	return null
