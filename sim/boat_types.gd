class_name BoatTypes
extends Resource
## The boat types (ticket 86) in boatyard order: data/boats/index.tres. A type's file is
## data/boats/<id>.tres (BoatType). This is the only code that resolves a boat type id to its
## file; everything else reads the BoatType. (`get` is Object's, so the lookup is get_type.)

const INDEX_PATH: String = "res://data/boats/index.tres"
const BOATS_DIR: String = "res://data/boats/"
const DEFAULT_ID: StringName = &"sloop32"

static var _main: BoatTypes
static var _cache: Dictionary = {}  # StringName -> BoatType

@export var ids: Array[StringName] = []


## The project's index (loaded once).
static func main() -> BoatTypes:
	if _main == null:
		_main = load(INDEX_PATH) as BoatTypes
		if _main == null:
			push_error("BoatTypes: no index at " + INDEX_PATH)
			_main = BoatTypes.new()
	return _main


## The type with this id; the default type when the index does not list it.
static func get_type(id: StringName) -> BoatType:
	if not main().ids.has(id):
		id = DEFAULT_ID
	if not _cache.has(id):
		var t := load(BOATS_DIR + String(id) + ".tres") as BoatType
		if t == null:
			push_error("BoatTypes: no boat type file for " + String(id))
			return null
		_cache[id] = t
	return _cache[id]


## Every listed type, in index order.
static func all() -> Array[BoatType]:
	var out: Array[BoatType] = []
	for id: StringName in main().ids:
		var t: BoatType = get_type(id)
		if t != null:
			out.append(t)
	return out


static func default_type() -> BoatType:
	return get_type(DEFAULT_ID)


## The type of the boat `node` belongs to: the nearest ancestor (or node) with a boat_type,
## else the default type (the display boat, tests).
static func of(node: Node) -> BoatType:
	var n: Node = node
	while n != null:
		var t: Variant = n.get(&"boat_type")
		if t is BoatType:
			return t
		n = n.get_parent()
	return default_type()


## The type a BoatPhysics belongs to (PlayerBoat sets it), else the default type.
static func of_physics(p: BoatPhysics) -> BoatType:
	if p != null and p.boat_type != null:
		return p.boat_type
	return default_type()
