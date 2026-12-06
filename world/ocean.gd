extends Node3D
## The visible sea. Holds the active wave backend's render node (Waves.render_node(), ticket 45)
## and hands it the camera point to follow.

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


func _ready() -> void:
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


## Depth and shelter maps of the loaded region (RegionLoader.ocean_params(), ticket 54).
func set_region_maps(params: Dictionary) -> void:
	_region_params = params
	if _view != null and _view.has_method(&"set_region_maps"):
		_view.call(&"set_region_maps", params)
