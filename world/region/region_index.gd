class_name RegionIndex
extends Resource
## The regions a Cruise game can start in (ticket 43), in picker order: data/regions/index.tres.
## Each entry: { "id": StringName, "name_key": String, "description_key": String,
## "unlocked": bool }. A region's file is data/regions/<id>.tres and its baked images live in
## data/regions/<id>/ (docs/making-a-region.md). This is the only code that resolves a region id
## to its file; everything else reads RegionData.

const INDEX_PATH: String = "res://data/regions/index.tres"
const REGIONS_DIR: String = "res://data/regions/"

static var _main: RegionIndex
## Ticket 44 (until ticket 51's new game screen): the region a World loads when nothing else
## chose one, set by the F2 debug menu or a `-- --region=<id>` command line argument; empty =
## the default.
static var play_id: StringName = &""
static var _args_read: bool = false

@export var regions: Array[Dictionary] = []


## The project's index (loaded once).
static func main() -> RegionIndex:
	if _main == null:
		_main = load(INDEX_PATH) as RegionIndex
		if _main == null:
			push_error("RegionIndex: no index at " + INDEX_PATH)
			_main = RegionIndex.new()
	return _main


## The region file of id.
static func path_for(id: StringName) -> String:
	return REGIONS_DIR + String(id) + ".tres"


## The first region in the index: where the game (and every test or tool given no id) sails.
static func default_id() -> StringName:
	var ids: Array[StringName] = main().ids()
	return ids[0] if not ids.is_empty() else &""


static func default_path() -> String:
	var id: StringName = default_id()
	return path_for(id) if id != &"" else ""


## Where a World sails by default: play_id (or --region=<id>) when the index lists it, else
## default_path().
static func play_path() -> String:
	if not _args_read:
		_args_read = true
		for a: String in OS.get_cmdline_user_args():
			if a.begins_with("--region=") and play_id == &"":
				play_id = StringName(a.trim_prefix("--region="))
	if play_id != &"" and main().ids().has(play_id):
		return path_for(play_id)
	return default_path()


## Region ids in picker order.
func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in regions:
		out.append(StringName(e.get("id", "")))
	return out


## The entry for id, or {} when the index does not list it.
func entry(id: StringName) -> Dictionary:
	for e: Dictionary in regions:
		if StringName(e.get("id", "")) == id:
			return e
	return {}


## Region ids the player can pick (unlocked ones), in picker order.
func unlocked_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in regions:
		if bool(e.get("unlocked", true)):
			out.append(StringName(e.get("id", "")))
	return out


## Translated name and one-line description of id (the picker and the loading screen).
func display_name(id: StringName) -> String:
	return tr(String(entry(id).get("name_key", String(id))))


func description(id: StringName) -> String:
	return tr(String(entry(id).get("description_key", "")))
