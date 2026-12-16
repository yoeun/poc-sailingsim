class_name AiLights
extends Node3D
## An AI boat's navigation lights (#66, reusing #62's NavLight lamps and
## NavLights.lamps_for): sloops under sail sidelights and stern light, under power the steaming
## light too, at anchor the all-round white; motorboats the power set; the freighter two
## masthead lights (forward lower, aft higher), sidelights and stern light. On from sunset to
## sunrise and in heavy weather; off while docked. No real light sources (cheap). Child of
## AiBoat's visual root (boat local: forward -Z, starboard +X, y = 0 at the waterline).

const MIN_PX: float = 5.0
const ENERGY: float = 2.5

var lit_ids: Array[StringName] = []  # lamps lit now (tests)

var _lamps: Dictionary = {}  # StringName -> NavLight
var _ship: bool = false


## Builds the lamps for a boat of this type and length. trawl (#11): a fishing boat's top lamp
## is green (trawling) instead of red (other fishing gear).
func build(type: int, length_m: float, trawl: bool = false) -> void:
	if type == AiBoat.Type.FERRY or type == AiBoat.Type.FISHING:
		_build_work_boat(type, length_m, trawl)
		return
	var k: float = length_m / 10.0
	var half: float = length_m * 0.5
	_ship = type == AiBoat.Type.FREIGHTER
	var red := NavLights.RED
	var green := NavLights.GREEN
	var white := NavLights.WHITE
	var side_y: float = 1.9 * k if type == AiBoat.Type.SLOOP else 2.6 * k
	var side_z: float = -half + 0.6 * k
	var side_x: float = 0.6 * k
	if _ship:  # on the bridge wings
		side_x = 4.5
		side_y = 8.4
		side_z = 11.8
	var stern_y: float = 1.5 * k if not _ship else 4.0
	var sh: float = NavLights.SIDE_HALF_DEG
	_add(&"port", Vector3(-side_x, side_y, side_z), red, -sh, sh)
	_add(&"starboard", Vector3(side_x, side_y, side_z), green, sh, sh)
	_add(&"stern", Vector3(0.0, stern_y, half - 0.2), white, 180.0, NavLights.STERN_HALF_DEG)
	var steam_half: float = NavLights.STEAMING_HALF_DEG
	if _ship:
		# Forward on the derrick top, aft (higher) on the mast over the bridge (AiBoat builds it).
		_add(&"masthead_fwd", Vector3(0.0, 14.2, 3.0), white, 0.0, steam_half)
		_add(
			&"masthead_aft",
			Vector3(0.0, AiBoat.SHIP_MAST_TOP_M + 0.15, 11.8),
			white,
			0.0,
			steam_half
		)
	elif type == AiBoat.Type.SLOOP:
		_add(&"steaming", Vector3(0.0, 7.0 * k, -1.75 * k), white, 0.0, steam_half)
		_add(&"anchor", Vector3(0.0, 14.6 * k, -1.6 * k), white, 0.0, 180.0)
	else:
		_add(&"steaming", Vector3(0.0, 3.9 * k, 1.8 * k), white, 0.0, steam_half)
		_add(&"anchor", Vector3(0.0, 3.9 * k, 1.8 * k), white, 0.0, 180.0)


## The ferry (a power-driven vessel under 50 m: sidelights on the wheelhouse wings, one masthead
## light, a stern light) and a fishing boat (the same set on a small cabin, and, fishing, the
## all-round top lamp over a white one up the mast aft of the cabin).
func _build_work_boat(type: int, length_m: float, trawl: bool) -> void:
	var red := NavLights.RED
	var green := NavLights.GREEN
	var white := NavLights.WHITE
	var sh: float = NavLights.SIDE_HALF_DEG
	var steam_half: float = NavLights.STEAMING_HALF_DEG
	if type == AiBoat.Type.FERRY:
		var z: float = AiBoatMeshes.FERRY_BRIDGE_Z
		_add(&"port", Vector3(-4.4, 6.5, z), red, -sh, sh)
		_add(&"starboard", Vector3(4.4, 6.5, z), green, sh, sh)
		_add(
			&"stern",
			Vector3(0.0, 3.4, length_m * 0.5 - 0.2),
			white,
			180.0,
			NavLights.STERN_HALF_DEG
		)
		var mast := Vector3(0.0, AiBoatMeshes.FERRY_MAST_TOP_M + 0.1, -8.0)
		_add(&"steaming", mast, white, 0.0, steam_half)
		_add(&"anchor", mast, white, 0.0, 180.0)
		return
	var k: float = length_m / AiBoatMeshes.FISH_MESH_M
	_add(&"port", Vector3(-1.45, 2.0, -1.9) * k, red, -sh, sh)
	_add(&"starboard", Vector3(1.45, 2.0, -1.9) * k, green, sh, sh)
	_add(&"stern", Vector3(0.0, 1.6, 5.0) * k, white, 180.0, NavLights.STERN_HALF_DEG)
	_add(&"steaming", Vector3(0.0, 3.3, -2.4) * k, white, 0.0, steam_half)
	_add(&"anchor", Vector3(0.0, 3.3, -2.4) * k, white, 0.0, 180.0)
	var mz: float = AiBoatMeshes.FISH_MAST_Z * k
	_add(
		&"fish_top",
		Vector3(0.0, AiBoatMeshes.FISH_TOP_LAMP_Y * k, mz),
		green if trawl else red,
		0.0,
		180.0
	)
	_add(&"fish_white", Vector3(0.0, AiBoatMeshes.FISH_WHITE_LAMP_Y * k, mz), white, 0.0, 180.0)


## Lights for this NavLights.Mode now (OFF when they are off).
func show_mode(m: NavLights.Mode) -> void:
	var ids: Array[StringName] = NavLights.lamps_for(m)
	if _ship and m != NavLights.Mode.OFF and m != NavLights.Mode.ANCHORED:
		ids = [&"port", &"starboard", &"stern", &"masthead_fwd", &"masthead_aft"]
	if ids == lit_ids:
		return
	lit_ids = ids
	for id: StringName in _lamps:
		(_lamps[id] as NavLight).lit = id in ids


func lamp(id: StringName) -> NavLight:
	return _lamps.get(id) as NavLight


## Night (the sun below the horizon), heavy weather or #87's fog (Rule 20(c)).
static func lights_time() -> bool:
	if SunCalc.elevation_deg(Clock.game_time) < NavLights.NIGHT_ELEV_DEG:
		return true
	return Weather.main != null and (Weather.main.is_stormy() or Weather.main.in_fog())


func _add(id: StringName, pos: Vector3, col: Color, center: float, half: float) -> void:
	var l := NavLight.new()
	add_child(l.setup(id, pos, col, center, half, false))
	# Seen from hundreds of metres, not from the cockpit: a bigger, brighter point than ticket
	# #62's own lamps.
	for n: Node in l.get_children():
		var mi := n as MeshInstance3D
		var mat := mi.material_override as ShaderMaterial if mi != null else null
		if mat != null:
			mat.set_shader_parameter(&"min_px", MIN_PX)
			mat.set_shader_parameter(&"energy", ENERGY)
	_lamps[id] = l
