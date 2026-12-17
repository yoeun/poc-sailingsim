extends Node
## Issue #18: makes tests/reference/world_record.json. Run it on the commit to record (a scratch
## copy of it), with tests/helpers/world_record.gd copied in:
##   godot --headless --path <copy> tools/world_record.tscn -- <out.json>
## The file holds, per region id, the samples of WorldRecord.run.
##
## WHEN to re-record: tests/test_ice_world.gd compares a World with no ice (the Calder Islands,
## and the Northern Sound without World.ice) with this file bit for bit, so it fails after ANY
## deliberate change to what a World does in those 1200 inner steps: the boat's physics, the wind,
## the waves, the autopilot, traffic, the clock (#10's storm beat is one). Then the file is stale,
## not the ice wrong. A failure with no such change means the ice leaks into a World without it.
##
## HOW, with the exact commands (<dir> is a new, empty folder; <base> is a commit WITHOUT the ice
## that already has the deliberate change, e.g. origin/main after #10: the file must come from
## code that has no ice, or the test would only compare the ice with itself. Do NOT use the
## branch's HEAD):
##   git archive <base> | tar -x -C <dir>
##   cp tests/helpers/world_record.gd* <dir>/tests/helpers/
##   cp tools/world_record.gd* tools/world_record.tscn <dir>/tools/
##   godot --headless --path <dir> --import
##   godot --headless --path <dir> tools/world_record.tscn -- <dir>/world_record.json
##   cp <dir>/world_record.json tests/reference/world_record.json
## (godot: /Applications/Godot.app/Contents/MacOS/Godot). Commit the new file with the change.
## If the change is not yet on main, apply it to the scratch copy by hand or record from the
## commit that has it before the ice was merged.


func _ready() -> void:
	var out_path: String = OS.get_cmdline_user_args()[0]
	var host := Node.new()
	add_child(host)
	var d: Dictionary = {}
	for id: StringName in RegionIndex.main().ids():
		d[String(id)] = Array(WorldRecord.run(host, id))
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "\t"))
	f.close()
	get_tree().quit()
