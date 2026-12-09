class_name NavLights
extends Node3D
## The boat's navigation lights (ticket 30, COLREGs for a sailboat under 20 m): red port and
## green starboard sidelights on the bow pulpit (each from dead ahead to 22.5 deg abaft the
## beam), a white stern light on the stern pulpit (135 deg centred astern), a white steaming
## light on the front of the mast while motoring (225 deg forward) and only an all-round white
## anchor light at the masthead while anchored or moored. On from sunset to sunrise and in
## Stormy or Hurricane weather; off by day, when docked and when the battery is off (ticket 60:
## each lamp also needs its own breaker: sidelights and stern `nav_lights`, steaming
## `steaming_light`, anchor `anchor_light`).
## Child of PlayerBoat (boat local: starboard +X, up +Y, forward -Z); also builds the bow and
## stern pulpit rails the lamps sit on.

enum Mode { OFF, SAILING, MOTORING, ANCHORED }

const NIGHT_ELEV_DEG: float = 0.0  # sunset to sunrise
const SIDE_HALF_DEG: float = 56.25  # 112.5 deg arcs
const STERN_HALF_DEG: float = 67.5  # 135 deg
const STEAMING_HALF_DEG: float = 112.5  # 225 deg
const RED := Color("#ff2a1a")
const GREEN := Color("#2aff4a")
const WHITE := Color("#fff4d6")
const HIGH_PRESET: StringName = &"high"
const DEFAULT_PRESET: StringName = &"medium"
## Mounts on the hull (HullMesh stations: deck 1.1 m at z -4.2, 0.95 m at the transom).
const PULPIT_Z: float = -4.15
const PULPIT_DECK_Y: float = 1.1
const PULPIT_HEIGHT_M: float = 0.9  # sidelights 0.9 m above the deck
const SIDE_X: float = 0.22
const PUSHPIT_Z: float = 4.6
const PUSHPIT_DECK_Y: float = 0.93
const PUSHPIT_HEIGHT_M: float = 0.75
const PUSHPIT_HALF_W: float = 0.9
const STEAMING_Y: float = 7.0
const MAST_FRONT_M: float = 0.12
## The steaming light's glow is drawn this far toward the camera, so the furled jib on the
## forestay (2 m ahead of it at 7 m) does not hide it from dead ahead.
const STEAMING_TOWARD_CAM_M: float = 2.5
## ... and the sidelights' this far, so the jib's foot near the tack does not hide the leeward
## one from abeam.
const SIDE_TOWARD_CAM_M: float = 1.2
const ANCHOR_Y: float = HullMesh.MAST_TOP_Y + 0.12
const RAIL_RADIUS_M: float = 0.018
const RAIL_COLOR := Color(0.78, 0.79, 0.8)
## Ticket 60: the breaker each lamp hangs on.
const BREAKER: Dictionary = {
	&"port": &"nav_lights",
	&"starboard": &"nav_lights",
	&"stern": &"nav_lights",
	&"steaming": &"steaming_light",
	&"anchor": &"anchor_light",
}

var mode: Mode = Mode.OFF
var motor: Motor
var anchor: Anchor
var systems: BoatSystems  # ticket 60 (PlayerBoat sets it); null = always powered
var moored: bool = false  # on a mooring buoy (tickets 23, 58 set it)
var docked: bool = false  # Events.docked / cast_off: shore power, all off
var with_omni: bool = false  # the real lights (High preset only)

var _lamps: Dictionary = {}  # StringName -> NavLight


func _ready() -> void:
	var preset := StringName(str(Settings.get_value("graphics", "preset", String(DEFAULT_PRESET))))
	with_omni = preset == HIGH_PRESET
	_build_rails()
	var side_y: float = PULPIT_DECK_Y + PULPIT_HEIGHT_M
	var stern_y: float = PUSHPIT_DECK_Y + PUSHPIT_HEIGHT_M
	var mast_z: float = HullMesh.MAST_Z
	var side := Vector3(SIDE_X, side_y, PULPIT_Z)
	_add(&"port", side * Vector3(-1, 1, 1), RED, -SIDE_HALF_DEG, SIDE_HALF_DEG, SIDE_TOWARD_CAM_M)
	_add(&"starboard", side, GREEN, SIDE_HALF_DEG, SIDE_HALF_DEG, SIDE_TOWARD_CAM_M)
	_add(&"stern", Vector3(0.0, stern_y, PUSHPIT_Z + 0.05), WHITE, 180.0, STERN_HALF_DEG)
	var steam_pos := Vector3(0.0, STEAMING_Y, mast_z - MAST_FRONT_M)
	_add(&"steaming", steam_pos, WHITE, 0.0, STEAMING_HALF_DEG, STEAMING_TOWARD_CAM_M)
	_add(&"anchor", Vector3(0.0, ANCHOR_Y, mast_z), WHITE, 0.0, 180.0)
	if not Events.docked.is_connected(_on_docked):
		Events.docked.connect(_on_docked)
	if not Events.cast_off.is_connected(_on_cast_off):
		Events.cast_off.connect(_on_cast_off)
	refresh()


func _exit_tree() -> void:
	if Events.docked.is_connected(_on_docked):
		Events.docked.disconnect(_on_docked)
	if Events.cast_off.is_connected(_on_cast_off):
		Events.cast_off.disconnect(_on_cast_off)


func _process(_delta: float) -> void:
	refresh()


## Night (the sun below the horizon), heavy weather or restricted visibility (ticket 62's fog,
## Rule 20(c)), the battery on, and not docked.
func lights_on() -> bool:
	if docked or not _battery_on():
		return false
	if SunCalc.elevation_deg(Clock.game_time) < NIGHT_ELEV_DEG:
		return true
	return Weather.main != null and (Weather.main.is_stormy() or Weather.main.in_fog())


## The mode the lights show now (OFF when they are off).
func current_mode() -> Mode:
	if not lights_on():
		return Mode.OFF
	if moored or _anchored():
		return Mode.ANCHORED
	if motor != null and motor.state == Motor.State.RUNNING:
		return Mode.MOTORING
	return Mode.SAILING


## Ids of the lamps lit in this mode.
static func lamps_for(m: Mode) -> Array[StringName]:
	match m:
		Mode.SAILING:
			return [&"port", &"starboard", &"stern"]
		Mode.MOTORING:
			return [&"port", &"starboard", &"stern", &"steaming"]
		Mode.ANCHORED:
			return [&"anchor"]
	return []


## Which lamps an observer in this world direction from the boat sees.
func visible_from(dir_from_boat: Vector3) -> Array[StringName]:
	var out: Array[StringName] = []
	var m: Mode = current_mode()
	if m == Mode.OFF:
		return out
	var local: Vector3 = global_transform.basis.orthonormalized().inverse() * dir_from_boat
	var rel_deg: float = rad_to_deg(atan2(local.x, -local.z))
	for id: StringName in lamps_for(m):
		var lamp: NavLight = _lamps[id]
		if powered(id) and lamp.covers(rel_deg):
			out.append(id)
	return out


func lamp(id: StringName) -> NavLight:
	return _lamps.get(id) as NavLight


## Updates the mode and which lamps are lit.
func refresh() -> void:
	mode = current_mode()
	var on: Array[StringName] = lamps_for(mode)
	for id: StringName in _lamps:
		(_lamps[id] as NavLight).lit = id in on and powered(id)


## Ticket 60: the lamp's breaker is on (and the battery); true without BoatSystems.
func powered(id: StringName) -> bool:
	return systems == null or systems.powered(BREAKER.get(id, &"nav_lights"))


func _anchored() -> bool:
	if anchor == null:
		return false
	match anchor.state:
		Anchor.State.SET:
			return true
		Anchor.State.DROPPING, Anchor.State.RAISING:
			return anchor.rode_out > 0.0
	return false


func _on_docked(_dock_id: StringName) -> void:
	docked = true


func _on_cast_off() -> void:
	docked = false


## Ticket 60's battery switch (on without BoatSystems).
func _battery_on() -> bool:
	return systems == null or systems.battery_on


func _add(
	id: StringName,
	pos: Vector3,
	col: Color,
	center: float,
	half: float,
	toward_cam: float = NavLight.TOWARD_CAM_M
) -> void:
	var l := NavLight.new()
	l.toward_cam_m = toward_cam
	add_child(l.setup(id, pos, col, center, half, with_omni))
	_lamps[id] = l


## Bow pulpit (a hoop over the bow the sidelights sit on) and stern pulpit (a rail across the
## stern carrying the stern light).
func _build_rails() -> void:
	var top_y: float = PULPIT_DECK_Y + PULPIT_HEIGHT_M - 0.1
	var bow_tip := Vector3(0.0, top_y, PULPIT_Z - 0.45)
	for s: float in [-1.0, 1.0]:
		var foot := Vector3(s * 0.55, PULPIT_DECK_Y - 0.05, PULPIT_Z + 0.35)
		var corner := Vector3(s * 0.5, top_y, PULPIT_Z + 0.3)
		_tube(foot, corner)
		_tube(corner, Vector3(s * SIDE_X, top_y, PULPIT_Z))
		_tube(Vector3(s * SIDE_X, top_y, PULPIT_Z), bow_tip)
		_tube(
			Vector3(s * SIDE_X, PULPIT_DECK_Y + 0.05, PULPIT_Z),
			Vector3(s * SIDE_X, top_y, PULPIT_Z)
		)
	var rail_y: float = PUSHPIT_DECK_Y + PUSHPIT_HEIGHT_M - 0.1
	var w: float = PUSHPIT_HALF_W
	_tube(Vector3(-w, rail_y, PUSHPIT_Z), Vector3(w, rail_y, PUSHPIT_Z))
	for x: float in [-w, -w * 0.35, w * 0.35, w]:
		_tube(Vector3(x, PUSHPIT_DECK_Y - 0.05, PUSHPIT_Z - 0.05), Vector3(x, rail_y, PUSHPIT_Z))
	for s: float in [-1.0, 1.0]:
		_tube(Vector3(s * w, rail_y, PUSHPIT_Z), Vector3(s * (w + 0.25), rail_y, PUSHPIT_Z - 0.9))


func _tube(a: Vector3, b: Vector3) -> void:
	var len: float = a.distance_to(b)
	if len < 1e-3:
		return
	var c := CylinderMesh.new()
	c.top_radius = RAIL_RADIUS_M
	c.bottom_radius = RAIL_RADIUS_M
	c.height = len
	c.radial_segments = 4
	c.rings = 1
	var mi: MeshInstance3D = HullMesh.flat(c, RAIL_COLOR, (a + b) * 0.5)
	var up: Vector3 = (b - a) / len
	var side: Vector3 = (
		up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	)
	mi.basis = Basis(side, up, side.cross(up))
	mi.name = "Rail"
	add_child(mi)
