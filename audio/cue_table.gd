class_name CueTable
extends Resource
## Every sound of the game by name (ticket 26): cue name -> streams, bus, volume, pitch range,
## 3D or not, caption key. Tune levels here (audio/cue_table.tres).

@export var cues: Array[CueDef] = []

var _by_name: Dictionary = {}


func get_cue(cue_name: StringName) -> CueDef:
	if _by_name.size() != cues.size():
		_by_name.clear()
		for c: CueDef in cues:
			_by_name[c.name] = c
	return _by_name.get(cue_name) as CueDef
