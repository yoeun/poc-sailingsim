class_name Livery
extends Resource
## The player's boat livery (ticket 87): hull (topsides), boot stripe, sheer stripe, cove line,
## sail cloth, sail cover (the main's cover and the furled jib's UV strip) colours, and the boat's
## name on the transom with its lettering colour. Colours come from the palette
## (data/liveries/palette.tres, LiveryPalette); ticket 90 changes them at a boatyard.
## PlayerBoat.apply_livery() paints it at any time; the save keeps it (SaveGame "livery").

const NAME_MAX: int = 16

static var _bad_chars: RegEx

@export var hull := Color(0.957, 0.945, 0.918)
@export var boot_stripe := Color(0.1, 0.16, 0.34)
@export var sheer_stripe := Color(0.1, 0.16, 0.34)
@export var cove_line := Color(0.1, 0.16, 0.34)
@export var sail_cloth := Color(0.957, 0.945, 0.918)
@export var sail_cover := Color(0.1, 0.16, 0.34)
## Lettering of the name on the transom (any palette colour).
@export var name_color := Color(0.1, 0.16, 0.34)
## The boat's name: at most NAME_MAX letters, digits, spaces, '-' and "'" (clean_name).
@export var name: String = ""


## The default livery of a boat type (its default_livery, else these defaults), a copy.
static func for_type(t: BoatType) -> Livery:
	if t != null and t.default_livery != null:
		return t.default_livery.duplicate() as Livery
	return Livery.new()


## s with every character but letters, digits, spaces, '-' and "'" removed, runs of spaces
## folded, trimmed and cut to NAME_MAX characters.
static func clean_name(s: String) -> String:
	if _bad_chars == null:
		_bad_chars = RegEx.create_from_string("[^\\p{L}\\p{N} '\\-]")
	var out: String = _bad_chars.sub(s, "", true)
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges().left(NAME_MAX).strip_edges()


## Whether s is a valid name as typed (clean_name leaves it unchanged and it is not empty).
static func is_valid_name(s: String) -> bool:
	return s != "" and clean_name(s) == s


## These colours with another name (presets keep the boat's name).
func with_name(boat_name: String) -> Livery:
	var out: Livery = duplicate() as Livery
	out.name = clean_name(boat_name)
	return out


func to_dict() -> Dictionary:
	var out: Dictionary = {"name": name}
	for k: StringName in _color_keys():
		var c: Color = get(k)
		out[String(k)] = [c.r, c.g, c.b]
	return out


## A livery from a to_dict(); missing or malformed fields keep the type's default.
static func from_dict(d: Dictionary, t: BoatType = null) -> Livery:
	var out: Livery = for_type(t)
	for k: StringName in _color_keys():
		var v: Variant = d.get(String(k))
		if v is Array and (v as Array).size() >= 3:
			var a: Array = v
			out.set(k, Color(float(a[0]), float(a[1]), float(a[2])))
	if d.has("name"):
		out.name = clean_name(str(d["name"]))
	return out


func equals(o: Livery) -> bool:
	return o != null and to_dict() == o.to_dict()


static func _color_keys() -> Array[StringName]:
	return [
		&"hull",
		&"boot_stripe",
		&"sheer_stripe",
		&"cove_line",
		&"sail_cloth",
		&"sail_cover",
		&"name_color",
	]
