class_name SaveVars
extends RefCounted
## JSON-safe copy of an object's plain script variables (#57), so a loaded game continues
## bit for bit: the timers, filters and rates a system's to_dict() leaves out are kept too.
## Values are decoded by the live variable's type, so the file stays plain JSON:
## - enums (typed `var x: Some.Enum`) as their names, never as ints;
## - ints as numbers, or as text beyond 2^53 (JSON numbers are doubles);
## - floats as numbers (the writer uses full precision); inf, -inf and nan as text;
## - vectors and colours as arrays; packed arrays as arrays;
## - Arrays and Dictionaries through JSON.from_native (type-tagged, lossless);
## - a RandomNumberGenerator as {"seed", "state"} text.
## Objects, Callables and containers holding them are not state and are skipped.

const INT_SAFE: int = 9007199254740992  # 2^53
## Never copied: what the session or the harness decides, not the saved game.
const SKIP: Array[String] = ["paused", "start_set", "visuals", "visuals_on"]

static var _enum_cache: Dictionary = {}  # enum class name -> {value: NAME}


## The object's plain script variables, encoded.
## skip: more variable names to leave out.
static func capture(o: Object, skip: Array[String] = []) -> Dictionary:
	var out: Dictionary = {}
	var own_skip: Array = _own_skip(o)
	for p: Dictionary in o.get_property_list():
		if not (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var name: String = p["name"]
		if SKIP.has(name) or skip.has(name) or own_skip.has(name):
			continue
		var value: Variant = o.get(name)
		if value is RandomNumberGenerator:
			var r: RandomNumberGenerator = value
			out[name] = {"seed": str(r.seed), "state": str(r.state)}
			continue
		if not _plain(value):
			continue
		out[name] = encode(value, p)
	return out


## Sets the variables captured by capture() (only those that still exist with a plain type).
static func apply(o: Object, d: Dictionary) -> void:
	var props: Dictionary = {}
	for p: Dictionary in o.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			props[p["name"]] = p
	var own_skip: Array = _own_skip(o)
	for name: String in d:
		if not props.has(name) or SKIP.has(name) or own_skip.has(name):
			continue
		var live: Variant = o.get(name)
		if live is RandomNumberGenerator:
			var r: RandomNumberGenerator = live
			var e: Dictionary = d[name]
			r.seed = str(e.get("seed", str(r.seed))).to_int()
			r.state = str(e.get("state", str(r.state))).to_int()
			continue
		if not _plain(live):
			continue
		o.set(name, decode(d[name], live, props[name]))


## Issue #16: the names in the object's own `EXACT_SKIP` constant (session state such as
## Clock's warp factor and day rate) are never copied or restored either.
static func _own_skip(o: Object) -> Array:
	var s: Script = o.get_script() as Script
	if s == null:
		return []
	return s.get_script_constant_map().get("EXACT_SKIP", []) as Array


## The value as JSON-safe data (p: its property info, for enums).
static func encode(value: Variant, p: Dictionary = {}) -> Variant:
	match typeof(value):
		TYPE_INT:
			if is_enum(p):
				return enum_name(p, value)
			return value if absi(value) <= INT_SAFE else str(value)
		TYPE_FLOAT:
			if is_nan(value):
				return "nan"
			if is_inf(value):
				return "inf" if value > 0.0 else "-inf"
			return value
		TYPE_STRING_NAME:
			return String(value)
		TYPE_VECTOR2:
			return [value.x, value.y]
		TYPE_VECTOR3:
			return [value.x, value.y, value.z]
		TYPE_VECTOR4:
			return [value.x, value.y, value.z, value.w]
		TYPE_COLOR:
			return [value.r, value.g, value.b, value.a]
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY:
			return Array(value).map(func(x: Variant) -> Variant: return encode(x))
		TYPE_PACKED_VECTOR2_ARRAY:
			return Array(value).map(func(x: Vector2) -> Array: return [x.x, x.y])
		TYPE_BOOL, TYPE_STRING:
			return value
	return JSON.from_native(value)  # Arrays, Dictionaries, other packed arrays


## Decodes v to the type of `live` (the variable's current value).
static func decode(v: Variant, live: Variant, p: Dictionary = {}) -> Variant:
	match typeof(live):
		TYPE_BOOL:
			return bool(v)
		TYPE_INT:
			if is_enum(p) and v is String:
				return enum_value(p, v)
			return str(v).to_int() if v is String else int(v)
		TYPE_FLOAT:
			return to_float(v)
		TYPE_STRING:
			return str(v)
		TYPE_STRING_NAME:
			return StringName(str(v))
		TYPE_VECTOR2:
			return Vector2(_f(v, 0), _f(v, 1))
		TYPE_VECTOR3:
			return Vector3(_f(v, 0), _f(v, 1), _f(v, 2))
		TYPE_VECTOR4:
			return Vector4(_f(v, 0), _f(v, 1), _f(v, 2), _f(v, 3))
		TYPE_COLOR:
			return Color(_f(v, 0), _f(v, 1), _f(v, 2), _f(v, 3))
		TYPE_PACKED_FLOAT32_ARRAY:
			return PackedFloat32Array((v as Array).map(to_float))
		TYPE_PACKED_FLOAT64_ARRAY:
			return PackedFloat64Array((v as Array).map(to_float))
		TYPE_PACKED_INT32_ARRAY:
			return PackedInt32Array((v as Array).map(func(x: Variant) -> int: return int(x)))
		TYPE_PACKED_VECTOR2_ARRAY:
			var out := PackedVector2Array()
			for e: Variant in v:
				out.append(Vector2(_f(e, 0), _f(e, 1)))
			return out
		TYPE_ARRAY:
			var a: Array = live.duplicate()
			a.clear()
			a.assign(JSON.to_native(v))
			return a
	return JSON.to_native(v)


static func to_float(v: Variant) -> float:
	if v == null:
		return NAN
	if v is String:
		match String(v):
			"inf":
				return INF
			"-inf":
				return -INF
			"nan":
				return NAN
		return String(v).to_float()
	return float(v)


static func _f(v: Variant, i: int) -> float:
	var a: Array = v as Array
	return to_float(a[i]) if a != null and i < a.size() else 0.0


## An enum value saved as its name (or as an int by older code): its index in `keys`
## (Some.Enum.keys()), or `fallback` when unknown.
static func enum_index(keys: Array, v: Variant, fallback: int = 0) -> int:
	if v is String or v is StringName:
		var i: int = keys.find(str(v))
		return i if i >= 0 else fallback
	if v is int or v is float:
		return int(v)
	return fallback


## Is this property a typed enum variable?
static func is_enum(p: Dictionary) -> bool:
	return (
		not p.is_empty()
		and int(p.get("type", TYPE_NIL)) == TYPE_INT
		and int(p.get("hint", 0)) == PROPERTY_HINT_ENUM
		and (int(p.get("usage", 0)) & PROPERTY_USAGE_CLASS_IS_ENUM) != 0
	)


## value -> NAME of the property's enum, from the declaring script's constants (the hint string
## holds prettified names: "No Wind" for NO_WIND). Cached by the enum's class name.
static func _enum_map(p: Dictionary) -> Dictionary:
	var cn: String = str(p.get("class_name", ""))
	if _enum_cache.has(cn):
		return _enum_cache[cn]
	var out: Dictionary = {}
	var dot: int = cn.rfind(".")
	var script: Script = _script_for(cn.substr(0, dot)) if dot > 0 else null
	if script != null:
		var e: Variant = script.get_script_constant_map().get(cn.substr(dot + 1))
		if e is Dictionary:
			for k: String in e:
				out[int(e[k])] = k
	if out.is_empty():
		out = _hint_map(p)
	_enum_cache[cn] = out
	return out


## The script of a global class name or a script path.
static func _script_for(owner: String) -> Script:
	if owner.begins_with("res://"):
		return load(owner) as Script
	for c: Dictionary in ProjectSettings.get_global_class_list():
		if str(c["class"]) == owner:
			return load(str(c["path"])) as Script
	return null


## "A:0,B:1" -> {0: "A", 1: "B"}
static func _hint_map(p: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var i: int = 0
	for part: String in str(p.get("hint_string", "")).split(","):
		var kv: PackedStringArray = part.split(":")
		if kv.size() == 2:
			i = kv[1].to_int()
		out[i] = kv[0].strip_edges()
		i += 1
	return out


static func enum_name(p: Dictionary, value: int) -> String:
	return str(_enum_map(p).get(value, str(value)))


static func enum_value(p: Dictionary, name: String) -> int:
	var m: Dictionary = _enum_map(p)
	for k: int in m:
		if m[k] == name:
			return k
	return name.to_int()


## The object's typed enum variables: name -> property info.
static func enum_props(o: Object) -> Dictionary:
	var out: Dictionary = {}
	for p: Dictionary in o.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and is_enum(p):
			out[p["name"]] = p
	return out


## A system's to_dict() keys that hold one of its enum variables (`state`, or `_turn` saved as
## `turn`), turned from ints into names in place. Lets older to_dict() code stay as it is.
static func enums_to_names(o: Object, d: Dictionary) -> void:
	var props: Dictionary = enum_props(o)
	for key: Variant in d.keys():
		var p: Dictionary = _enum_prop(props, str(key))
		if not p.is_empty() and typeof(d[key]) == TYPE_INT:
			d[key] = enum_name(p, d[key])


## The reverse of enums_to_names, before from_dict().
static func names_to_enums(o: Object, d: Dictionary) -> void:
	var props: Dictionary = enum_props(o)
	for key: Variant in d.keys():
		var p: Dictionary = _enum_prop(props, str(key))
		if not p.is_empty() and d[key] is String:
			d[key] = enum_value(p, d[key])


static func _enum_prop(props: Dictionary, key: String) -> Dictionary:
	if props.has(key):
		return props[key]
	if props.has("_" + key):
		return props["_" + key]
	return {}


## Plain data: no objects or callables, also inside containers.
static func _plain(value: Variant) -> bool:
	match typeof(value):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID, TYPE_NIL:
			return false
		TYPE_ARRAY:
			var a: Array = value
			if a.is_typed() and a.get_typed_builtin() == TYPE_OBJECT:
				return false
			for e: Variant in a:
				if not _plain(e):
					return false
		TYPE_DICTIONARY:
			var dd: Dictionary = value
			if (
				dd.get_typed_key_builtin() == TYPE_OBJECT
				or dd.get_typed_value_builtin() == TYPE_OBJECT
			):
				return false
			for k: Variant in value:
				if not _plain(k) or not _plain(value[k]):
					return false
	return true
