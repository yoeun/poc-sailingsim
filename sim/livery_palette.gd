class_name LiveryPalette
extends Resource
## The livery colours (ticket 87): data/liveries/palette.tres. Every colour has an id (its text
## key is LIVERY_COLOR_<ID> in data/text/en.csv, for the boatyard, ticket 90); each livery slot
## lists the ids it may use (stripes and the name: any palette colour). `presets` are whole
## colour schemes (their names are empty: a preset keeps the boat's name), cycled by the F2
## debug menu and the livery quality scenario.

const PATH: String = "res://data/liveries/palette.tres"

static var _main: LiveryPalette

## Colour id -> Color.
@export var colors: Dictionary = {}
@export var hull_ids: Array[StringName] = []
@export var sail_cloth_ids: Array[StringName] = []
@export var sail_cover_ids: Array[StringName] = []
@export var presets: Array[Livery] = []


static func main() -> LiveryPalette:
	if _main == null:
		_main = load(PATH) as LiveryPalette
		if _main == null:
			push_error("LiveryPalette: no palette at " + PATH)
			_main = LiveryPalette.new()
	return _main


func color(id: StringName) -> Color:
	return colors.get(id, Color.MAGENTA)


## Stripes and the name's lettering: every palette colour.
func stripe_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: Variant in colors:
		out.append(StringName(str(k)))
	return out


## Preset i (wrapped) with the boat's name.
func preset(i: int, boat_name: String) -> Livery:
	if presets.is_empty():
		return Livery.new().with_name(boat_name)
	return presets[posmod(i, presets.size())].with_name(boat_name)


## The id of a palette colour equal to c, or &"" when c is not in the palette.
func id_of(c: Color) -> StringName:
	for k: Variant in colors:
		if (colors[k] as Color).is_equal_approx(c):
			return StringName(str(k))
	return &""
