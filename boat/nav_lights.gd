class_name NavLights
extends Node3D
## The boat's navigation lights (#62, COLREGs for a sailboat under 20 m): red port and
## green starboard sidelights on the bow pulpit (each from dead ahead to 22.5 deg abaft the
## beam), a white stern light on the stern pulpit (135 deg centred astern), a white steaming
## light on the front of the mast while motoring (225 deg forward) and only an all-round white
## anchor light at the masthead while anchored or moored. On from sunset to sunrise and in
## Stormy or Hurricane weather; off by day, when docked and when the battery is off (#85:
## each lamp also needs its own breaker: sidelights and stern `nav_lights`, steaming
## `steaming_light`, anchor `anchor_light`).
## Child of PlayerBoat (boat local: starboard +X, up +Y, forward -Z); also builds the bow and
## stern pulpit rails the lamps sit on.

## FISHING (#11, Rule 26, AI boats only): a vessel engaged in fishing making way shows the
## sidelights and stern light under two all-round lights, the top one red (fishing gear) or green
## (trawling) over a white one.
enum Mode { OFF, SAILING, MOTORING, ANCHORED, FISHING }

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
const MAST_FRONT_M: float = 0.12
## The steaming light's glow is drawn this far toward the camera, so the furled jib on the
## forestay (2 m ahead of it at 7 m) does not hide it from dead ahead.
const STEAMING_TOWARD_CAM_M: float = 2.5
## ... and the sidelights' this far, so the jib's foot near the tack does not hide the leeward
## one from abeam.
const SIDE_TOWARD_CAM_M: float = 1.2
const ANCHOR_ABOVE_MAST_M: float = 0.12  # the all-round anchor light on the masthead
const RAIL_RADIUS_M: float = 0.018
const RAIL_COLOR := Color(0.78, 0.79, 0.8)
## Issue #85: the breaker each lamp hangs on.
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
var systems: BoatSystems  # #85 (PlayerBoat sets it); null = always powered
var moored: bool = false  # on a mooring buoy (#55, #83 set it)
var docked: bool = false  # Events.docked / cast_off: shore power, all off
var with_omni: bool = false  # the real lights (High preset only)

var _lamps: Dictionary = {}  # StringName -> NavLight


func _ready() -> void:
	var preset := StringName(str(Settings.get_value("graphics", "preset", String(DEFAULT_PRESET))))
	with_omni = preset == HIGH_PRESET
	var t: BoatType = BoatTypes.of(self)  # #110: pulpits, mast and lights per boat type
	_build_rails(t)
	var side_y: float = t.pulpit_deck_y + t.pulpit_height_m
	var stern_y: float = t.pushpit_deck_y + t.pushpit_height_m
	var mast_z: float = t.mast_z
	var side := Vector3(t.side_light_x, side_y, t.pulpit_z)
	_add(&"port", side * Vector3(-1, 1, 1), RED, -SIDE_HALF_DEG, SIDE_HALF_DEG, SIDE_TOWARD_CAM_M)
	_add(&"starboard", side, GREEN, SIDE_HALF_DEG, SIDE_HALF_DEG, SIDE_TOWARD_CAM_M)
	_add(&"stern", Vector3(0.0, stern_y, t.pushpit_z + 0.05), WHITE, 180.0, STERN_HALF_DEG)
	var steam_pos := Vector3(0.0, t.steaming_y, mast_z - MAST_FRONT_M)
	_add(&"steaming", steam_pos, WHITE, 0.0, STEAMING_HALF_DEG, STEAMING_TOWARD_CAM_M)
	_add(&"anchor", Vector3(0.0, t.mast_top_y + ANCHOR_ABOVE_MAST_M, mast_z), WHITE, 0.0, 180.0)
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


## Night (the sun below the horizon), heavy weather or restricted visibility (#87's fog,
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
		Mode.FISHING:
			return [&"port", &"starboard", &"stern", &"fish_top", &"fish_white"]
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


## Issue #85: the lamp's breaker is on (and the battery); true without BoatSystems.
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


## Issue #85's battery switch (on without BoatSystems).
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
func _build_rails(t: BoatType) -> void:
	var pz: float = t.pulpit_z
	var pdeck: float = t.pulpit_deck_y
	var sx: float = t.side_light_x
	var top_y: float = pdeck + t.pulpit_height_m - 0.1
	var bow_tip := Vector3(0.0, top_y, pz - 0.45)
	for s: float in [-1.0, 1.0]:
		var foot := Vector3(s * 0.55, pdeck - 0.05, pz + 0.35)
		var corner := Vector3(s * 0.5, top_y, pz + 0.3)
		_tube(foot, corner)
		_tube(corner, Vector3(s * sx, top_y, pz))
		_tube(Vector3(s * sx, top_y, pz), bow_tip)
		_tube(Vector3(s * sx, pdeck + 0.05, pz), Vector3(s * sx, top_y, pz))
	var sz: float = t.pushpit_z
	var sdeck: float = t.pushpit_deck_y
	var rail_y: float = sdeck + t.pushpit_height_m - 0.1
	var w: float = t.pushpit_half_w
	_tube(Vector3(-w, rail_y, sz), Vector3(w, rail_y, sz))
	for x: float in [-w, -w * 0.35, w * 0.35, w]:
		_tube(Vector3(x, sdeck - 0.05, sz - 0.05), Vector3(x, rail_y, sz))
	for s: float in [-1.0, 1.0]:
		_tube(Vector3(s * w, rail_y, sz), Vector3(s * (w + 0.25), rail_y, sz - 0.9))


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
