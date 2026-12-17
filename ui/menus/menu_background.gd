class_name MenuBackground
extends Node
## The main menu's background (#76, "attract" mode): a World in the index's first region at
## sunset (seed "1234", Partly cloudy, the clock held at 17:30), the boat sailing itself round
## Little Cay at 600 m, the HUD hidden, ambience only, no saving, no messages, no input to the
## boat, and a slow camera orbit (one turn per 120 s, pitch 0.22, 40 m out).

const WORLD_SCENE := "res://world/world.tscn"
const SEED_TEXT := "1234"
const WEATHER: StringName = &"partly_cloudy"
const START_H: float = 17.5
const ISLAND_ID: StringName = &"cay_a"  # Little Cay
const ROUTE_RADIUS_M: float = 420.0  # #114: Port Calder is 940 m from Little Cay now
const ROUTE_POINTS: int = 8
const START_SPEED_MPS: float = 3.0
const ORBIT_S: float = 120.0  # one camera turn
const ORBIT_PITCH: float = 0.22
const ORBIT_DISTANCE_M: float = 40.0

var world: Node
var route: Array[Vector2] = []
var center: Vector2 = Vector2.ZERO


func _ready() -> void:
	build()


## Builds the attract World (call once; _ready does).
func build() -> void:
	Game.set_seed(SEED_TEXT)
	Game.mode = &"cruise"
	Game.pending_load = {}
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.warp_factor = 1  # #16
	Clock.set_start(1, START_H)
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("attract", true)
	world.set("region_path", RegionIndex.path_for(RegionIndex.default_id()))
	add_child(world)
	var wx: Weather = world.get("weather") as Weather
	if wx != null:
		wx.set_kind_now(WEATHER)
		wx.locked = true
	(world.call("hud") as CanvasLayer).visible = false
	(world.call("pause_menu") as PauseMenu).disabled = true
	var audio: AudioDirector = world.get("audio") as AudioDirector
	if audio != null:
		audio.ambience_only = true
	_start_route()
	_setup_camera()


## Auto-sail loops ROUTE_POINTS marks on a circle round Little Cay; the boat starts on it.
func _start_route() -> void:
	var boat: PlayerBoat = world.call("boat")
	center = Vector2.ZERO
	for isl: Island in world.get("islands"):
		if isl.data != null and isl.data.id == ISLAND_ID:
			center = isl.data.position
	route.clear()
	for i: int in ROUTE_POINTS:
		var a: float = TAU * float(i) / float(ROUTE_POINTS)
		route.append(center + Vector2(sin(a), -cos(a)) * ROUTE_RADIUS_M)
	var p: BoatPhysics = boat.physics
	p.pos = route[0]
	var d: Vector2 = route[1] - route[0]
	p.heading = wrapf(atan2(d.x, -d.y), 0.0, TAU)
	p.u = START_SPEED_MPS
	boat.snap_visual()
	boat.controls.input_enabled = false
	boat.motor.input_enabled = false
	var ap: Autopilot = boat.autopilot
	if not ap.enabled:
		ap.toggle()
	var loop: Array[Vector2] = route.slice(1)
	loop.append(route[0])
	ap.set_route(loop, true)


func _setup_camera() -> void:
	var rig: CameraRig = world.get_node("CameraRig") as CameraRig
	rig.set_view_mode(CameraRig.ViewMode.NORTH_UP)  # the orbit turns on its own, not with the boat
	rig.set_process_unhandled_input(false)  # no mouse orbit or zoom under the menu
	_hold_camera(rig)


## Pitch and distance of the orbit (held every frame: nothing else may move them).
static func _hold_camera(rig: CameraRig) -> void:
	rig.pitch = ORBIT_PITCH
	var t: float = (ORBIT_PITCH - CameraRig.MIN_PITCH) / (CameraRig.MAX_PITCH - CameraRig.MIN_PITCH)
	rig.zoom_scale = ORBIT_DISTANCE_M / lerpf(CameraRig.ARC_NEAR, CameraRig.ARC_FAR, t)


## The camera orbit (a visual, real seconds).
func _process(delta: float) -> void:
	if world == null:
		return
	var rig: CameraRig = world.get_node("CameraRig") as CameraRig
	rig.yaw_offset = wrapf(rig.yaw_offset + TAU * delta / ORBIT_S, -PI, PI)
	_hold_camera(rig)


## The light stays at sunset however long the menu is open.
func _physics_process(_delta: float) -> void:
	Clock.game_time = START_H * 3600.0
