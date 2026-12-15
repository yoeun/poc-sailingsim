class_name BoatPreview
extends SubViewportContainer
## The boatyard's turntable (#9): a boat type in a livery, turning slowly in a small 3D view of
## its own (its own World3D, a transparent background, one light). The hull, rig and sails are
## the game's own (HullMesh, SailRig), the sails drawn once on a close reach like the quiz picture
## (PartTags). show_boat() swaps the type and the livery at any time; the colours and the name
## can change while it turns (set_livery).

const VIEW_PX := Vector2i(300, 200)
const FOV_DEG: float = 32.0
const SPIN_RAD_S: float = 0.6
const START_YAW: float = 0.6  # a three-quarter view of the starboard bow
const FIT: float = 1.18  # margin around the boat

## Turns the boat (false: it holds still at `yaw`; the quality stills).
var spin: bool = true
var yaw: float = START_YAW

var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _model: Model
var _type: BoatType
var _livery: Livery


## The boat's root: BoatTypes.of(node) finds boat_type on it (SailRig reads the type that way).
class Model:
	extends Node3D
	var boat_type: BoatType


func _init() -> void:
	stretch = true
	custom_minimum_size = Vector2(VIEW_PX)
	_viewport = SubViewport.new()
	_viewport.name = "View"
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.size = VIEW_PX
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.86)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-40.0), deg_to_rad(-35.0), 0.0)
	sun.light_energy = 1.1
	_viewport.add_child(sun)
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	_viewport.add_child(_pivot)
	_camera = Camera3D.new()
	_camera.name = "Camera"
	_camera.fov = FOV_DEG
	_viewport.add_child(_camera)


func _ready() -> void:
	if _type != null:
		_rebuild()


func _process(delta: float) -> void:
	if spin:
		yaw = wrapf(yaw + SPIN_RAD_S * delta, 0.0, TAU)
	_pivot.rotation.y = yaw


## The type being shown (null before show_boat).
func shown_type() -> BoatType:
	return _type


## Shows boat type t in livery l (null = the type's default livery).
func show_boat(t: BoatType, l: Livery = null) -> void:
	var same: bool = _type != null and t != null and _type.id == t.id
	_type = t
	_livery = l if l != null else Livery.for_type(t)
	if is_inside_tree():
		if same and _model != null:
			set_livery(_livery)
		else:
			_rebuild()


## Repaints the shown boat (colours, sail cloth and cover, the name) without rebuilding it.
func set_livery(l: Livery) -> void:
	_livery = l
	if _model == null:
		return
	var hull := _model.get_node_or_null(^"Hull") as MeshInstance3D
	if hull != null:
		HullMesh.paint(hull, l)
	var rig := _model.get_node_or_null(^"SailRig") as SailRig
	if rig != null:
		rig.cloth = l.sail_cloth
		rig.cover = l.sail_cover
		_draw_sails(rig)


func _rebuild() -> void:
	if _model != null:
		_pivot.remove_child(_model)
		_model.free()
	_model = Model.new()
	_model.name = "Boat"
	_model.boat_type = _type
	_pivot.add_child(_model)
	var made: Dictionary = HullMesh.build(_model, _type)
	var hull: MeshInstance3D = made["hull"]
	hull.name = "Hull"
	var boom: Node3D = made["boom"]
	boom.rotation.y = PartTags.BOOM_ANGLE
	var rig := SailRig.new()
	rig.name = "SailRig"
	rig.close_override = false
	_model.add_child(rig)  # _ready builds its meshes
	rig.set_process(false)
	set_livery(_livery)
	_frame()


## The camera frames the whole boat, mast included.
func _frame() -> void:
	var loa: float = _type.physics.loa_m if _type.physics.loa_m > 0.0 else 10.0
	var h: float = maxf(_type.mast_top_y, 4.0)
	var t: float = tan(deg_to_rad(FOV_DEG) * 0.5)
	var aspect: float = float(VIEW_PX.x) / float(VIEW_PX.y)
	var dist: float = maxf(h * FIT / (2.0 * t) + loa * 0.3, loa * FIT / (2.0 * t * aspect))
	var look := Vector3(0.0, h * 0.4, 0.0)
	_camera.position = look + Vector3(0.0, h * 0.18, dist)
	_camera.look_at_from_position(_camera.position, look, Vector3.UP)


func _draw_sails(rig: SailRig) -> void:
	var p := BoatPhysics.new(_type.physics)
	p.boat_type = _type
	p.awa = deg_to_rad(-55.0)
	p.aws = 5.0
	p.main_aoa = deg_to_rad(12.0)
	p.jib_aoa = deg_to_rad(12.0)
	p.main_hoist = 1.0
	p.jib_furl = 1.0
	rig.update(p, null, PartTags.BOOM_ANGLE, PartTags.JIB_ANGLE)
