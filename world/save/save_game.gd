class_name SaveGame
extends RefCounted
## The Cruise save format (#57): JSON, one file per save. World registers every system in a
## fixed order when it loads; capture() calls each one's to_dict() in that order and apply()
## calls from_dict() in the same order. A system registered with exact = true also keeps every
## plain script variable (SaveVars), so a loaded game continues bit for bit like the one saved.
## Enums are saved as their names (SaveVars.enums_to_names turns an older to_dict()'s ints into
## names). #78: write() is safe (.tmp, then the old file kept as .bak); the slots, their
## metadata ("location", read by SaveSlots.info), autosave and the loading screen live in
## SaveSlots, Autosave and WorldLoader.
##
## Versions (spec section 20): SAVE_VERSION is bumped whenever the saved fields change. Until the
## first public release there are no upgraders: read() refuses an older file ("older") and a
## newer one ("newer"). From the first public release on, every bump adds a function
## `migrate_N_to_N+1(d: Dictionary) -> Dictionary` here, and read() runs them in order from the
## file's version up to SAVE_VERSION before the version check. #111 added the first
## (migrate_2_to_3, so saves made since #110 survive); MIN_READ_VERSION is the oldest
## version a migration chain reaches from.
## Version 2 (#110): "boat_type", the player's boat type id (a file without it loads the
## default type, the Sloop 32).
## Version 3 (#111): "livery", the player's boat livery (Livery.to_dict: colours as [r, g, b]
## and the boat's name; a file without it keeps the type's default livery).
## Version 4 (#114): "layout", the region's layout_version when saved (a file without it was
## made in layout 1); apply() moves an older layout's boat into the current one (SaveRelocate).
## Version 5 (#120): the wind's "pattern" (the varied wind of Cruise); a file without it gets a
## pattern drawn for its weather's kind on load.
## Upgraders exist from #110/#111 on because Yoeun wants to keep his saves: never drop one.

const SAVE_VERSION := 5
## The oldest save_version read() upgrades (older files are refused as "older").
const MIN_READ_VERSION := 2

## Owner World of the registry (World clears it on exit only when it is still its own).
static var owner: Node = null
static var _names: Array[StringName] = []
static var _objects: Array[Object] = []
static var _exact: Array[bool] = []


## Systems register at World load, in the save order. obj has to_dict() -> Dictionary and
## from_dict(d) -> void. exact: also save its plain script variables (simulation systems).
static func register(name: StringName, obj: Object, exact: bool = false) -> void:
	var i: int = _names.find(name)
	if i >= 0:
		_objects[i] = obj
		_exact[i] = exact
		return
	_names.append(name)
	_objects.append(obj)
	_exact.append(exact)


static func clear_registry() -> void:
	_names.clear()
	_objects.clear()
	_exact.clear()
	owner = null


static func registered() -> Array[StringName]:
	return _names.duplicate()


static func system(name: StringName) -> Object:
	var i: int = _names.find(name)
	return _objects[i] if i >= 0 else null


## The whole game state as a JSON-safe Dictionary. Changes nothing.
static func capture(world: Node) -> Dictionary:
	var region: RegionData = world.get("region") as RegionData if world != null else null
	var systems: Dictionary = {}
	for i: int in _names.size():
		var o: Object = _objects[i]
		if o == null or not is_instance_valid(o):
			continue
		var d: Dictionary = (o.call("to_dict") as Dictionary).duplicate(true)
		SaveVars.enums_to_names(o, d)
		if _exact[i]:
			d["exact"] = SaveVars.capture(o)
		systems[String(_names[i])] = d
	return {
		"save_version": SAVE_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),  # file info, not game logic
		"game_mode": String(Game.mode),
		"region": String(region.id) if region != null else "",
		"layout": region.layout_version if region != null else 1,
		"seed_text": Game.seed_text,
		"location": SaveSlots.location_of(world),  # slot metadata only (#78); never applied
		"player": {},  # reserved: the playable character of the next version
		"boat_type": String(_boat_type_of(world)),
		"livery": _livery_of(world),
		"systems": systems,
	}


## Restores a capture into a World that already has the file's region loaded and every system
## built (World._ready does this for Game.pending_load).
static func apply(world: Node, d: Dictionary) -> void:
	var seed_text: String = str(d.get("seed_text", Game.seed_text))
	if seed_text != Game.seed_text:
		Game.set_seed(seed_text)
	Game.mode = StringName(str(d.get("game_mode", Game.mode)))
	var region: RegionData = world.get("region") as RegionData if world != null else null
	var relocate: bool = SaveRelocate.needed(d, region)
	if relocate:
		d = d.duplicate(true)
		SaveRelocate.mark_stale(d)
	var systems: Dictionary = d.get("systems", {})
	for i: int in _names.size():
		var key: String = String(_names[i])
		var o: Object = _objects[i]
		if not systems.has(key) or o == null or not is_instance_valid(o):
			continue
		var s: Dictionary = (systems[key] as Dictionary).duplicate(true)
		var exact: Dictionary = s.get("exact", {})
		s.erase("exact")
		SaveVars.names_to_enums(o, s)
		o.call("from_dict", s)
		if _exact[i] and not exact.is_empty():
			SaveVars.apply(o, exact)
	var boat: Variant = world.call("boat") if world != null and world.has_method("boat") else null
	if boat is PlayerBoat and d.get("livery") is Dictionary:
		var pb: PlayerBoat = boat
		pb.apply_livery(Livery.from_dict(d["livery"], pb.boat_type))
	if relocate:
		SaveRelocate.apply(world, d)
	if world != null and world.has_method("after_load"):
		world.call("after_load")


## The player's boat type id in a save (#110); the default type when it has none.
static func boat_type_id(d: Dictionary) -> StringName:
	var id: String = str(d.get("boat_type", ""))
	return StringName(id) if id != "" else BoatTypes.DEFAULT_ID


static func _boat_type_of(world: Node) -> StringName:
	var boat: Variant = world.call("boat") if world != null and world.has_method("boat") else null
	if boat is PlayerBoat and (boat as PlayerBoat).boat_type != null:
		return (boat as PlayerBoat).boat_type.id
	return BoatTypes.DEFAULT_ID


static func _livery_of(world: Node) -> Dictionary:
	var boat: Variant = world.call("boat") if world != null and world.has_method("boat") else null
	if boat is PlayerBoat and (boat as PlayerBoat).livery != null:
		return (boat as PlayerBoat).livery.to_dict()
	return {}


## The region file a World must load for this save ("" = open water).
static func region_path(d: Dictionary) -> String:
	var id: String = str(d.get("region", ""))
	return RegionIndex.path_for(StringName(id)) if id != "" else ""


## Safe write (#78, spec I25): the JSON goes to <path>.tmp (flushed), then the existing
## <path> becomes <path>.bak (replacing the old .bak), then the .tmp becomes <path>. A crash at
## any point leaves the previous save loadable (SaveSlots.load_dict falls back to the .bak).
## Full-precision floats, so a read gives the same values back.
static func write(path: String, d: Dictionary) -> Error:
	var dir: String = path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var e: Error = DirAccess.make_dir_recursive_absolute(dir)
		if e != OK:
			return e
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(d, "\t", false, true))
	f.flush()
	var werr: Error = f.get_error()
	f.close()
	if werr != OK:
		return werr
	if FileAccess.file_exists(path):
		var berr: Error = replace_file(path, path + ".bak")
		if berr != OK:
			return berr
	return replace_file(tmp, path)


## Renames from to to, replacing an existing to.
static func replace_file(from: String, to: String) -> Error:
	var e: Error = DirAccess.rename_absolute(from, to)
	if e != OK and FileAccess.file_exists(to):
		DirAccess.remove_absolute(to)
		e = DirAccess.rename_absolute(from, to)
	return e


## The save, or {"error": "missing" | "corrupt" | "older" | "newer"}.
static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "missing"}
	var text: String = FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {"error": "corrupt"}
	var d: Dictionary = json.data
	if not d.has("save_version") or not d.has("systems"):
		return {"error": "corrupt"}
	d = migrate(d)
	var v: String = check_version(d)
	if v != "":
		return {"error": v}
	return d


## d upgraded from its save_version to SAVE_VERSION, one migrate_N_to_N+1 at a time (from
## MIN_READ_VERSION on; anything older is left for check_version to refuse).
static func migrate(d: Dictionary) -> Dictionary:
	var v: int = int(d.get("save_version", 0))
	if v < MIN_READ_VERSION:
		return d
	if int(d.get("save_version", 0)) == 2:
		d = migrate_2_to_3(d)
	if int(d.get("save_version", 0)) == 3:
		d = migrate_3_to_4(d)
	if int(d.get("save_version", 0)) == 4:
		d = migrate_4_to_5(d)
	return d


## Version 2 -> 3 (#111): no "livery"; the boat keeps its type's default livery.
static func migrate_2_to_3(d: Dictionary) -> Dictionary:
	var out: Dictionary = d.duplicate(true)
	out["save_version"] = 3
	return out


## Version 3 -> 4 (#114): no "layout" means the layout before #114 (1); apply() then
## relocates the boat (SaveRelocate).
static func migrate_3_to_4(d: Dictionary) -> Dictionary:
	var out: Dictionary = d.duplicate(true)
	if not out.has("layout"):
		out["layout"] = 1
	out["save_version"] = 4
	return out


## Version 4 -> 5 (#120): only the version changes; a missing wind pattern is drawn on load.
static func migrate_4_to_5(d: Dictionary) -> Dictionary:
	var out: Dictionary = d.duplicate(true)
	out["save_version"] = 5
	return out


## "" when this build reads the file, else "older" or "newer".
static func check_version(d: Dictionary) -> String:
	var v: int = int(d.get("save_version", 0))
	if v < SAVE_VERSION:
		return "older"
	if v > SAVE_VERSION:
		return "newer"
	return ""


## The text the menu shows under a slot that cannot load (#78 greys the slot with it).
static func error_text(error: String) -> String:
	match error:
		"older":
			return TranslationServer.translate("SAVE_OLDER")
		"newer":
			return TranslationServer.translate("SAVE_NEWER")
		"missing":
			return TranslationServer.translate("SAVE_MISSING")
		"damaged":
			return TranslationServer.translate("SAVE_DAMAGED")
	return TranslationServer.translate("SAVE_CORRUPT")
