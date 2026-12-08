extends Node3D
## The visible sea. Holds the active wave backend's render node (Waves.render_node(), ticket 45)
## and hands it the camera point to follow.

const TIDE_SEND_M: float = 0.002

@export var grid_cells: int = 200  # per side; settings presets use 100/150/200/150 (ticket 52)
@export var size_m: float = 600.0
@export var far_radius_m: float = 20000.0

var follow_target: Node3D:  # camera rig look point
	set(value):
		follow_target = value
		if _view != null:
			_view.set("follow_target", value)

var _view: Node3D
var _region_params: Dictionary = {}
var _tide_sent: float = 0.0  # the tide_m the shaders have (ticket 39)


func _ready() -> void:
	grid_cells = int(Settings.get_value("graphics", "ocean_grid", grid_cells))
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)
	_view = Waves.render_node()
	_view.name = "View"
	for prop: String in ["grid_cells", "size_m", "far_radius_m"]:
		if prop in _view:
			_view.set(prop, get(prop))
	_view.set("follow_target", follow_target)
	add_child(_view)
	var haze := HorizonHaze.new()
	haze.name = "HorizonHaze"
	add_child(haze)
	if not _region_params.is_empty():
		set_region_maps(_region_params)


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.disconnect(_on_settings_changed)


## Settings graphics/ocean_grid (ticket 52): the near grid's cells per side, rebuilt live.
func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if section != "graphics":
		return
	var n: int = clampi(int(Settings.get_value("graphics", "ocean_grid", grid_cells)), 16, 400)
	if n == grid_cells:
		return
	grid_cells = n
	if _view != null and _view.has_method(&"set_grid_cells"):
		_view.call(&"set_grid_cells", n)


## Depth and shelter maps of the loaded region (RegionLoader.ocean_params(), ticket 54).
func set_region_maps(params: Dictionary) -> void:
	_region_params = params
	_tide_sent = float(params.get("tide_m", 0.0))
	if _view != null and _view.has_method(&"set_region_maps"):
		_view.call(&"set_region_maps", params)


## Ticket 39: the shaders' tide (shallow colours and see-through follow the water over the
## bottom). The backends lift the meshes by Waves.tide_m themselves.
func _process(_delta: float) -> void:
	if _region_params.is_empty() or absf(Waves.tide_m - _tide_sent) < TIDE_SEND_M:
		return
	_tide_sent = Waves.tide_m
	_region_params["tide_m"] = _tide_sent
	if _view != null and _view.has_method(&"set_region_maps"):
		_view.call(&"set_region_maps", {"tide_m": _tide_sent})
