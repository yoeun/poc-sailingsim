class_name BoatType
extends Resource
## One boat type (#110): every boat-specific number in one data file, data/boats/<id>.tres,
## listed in data/boats/index.tres (BoatTypes). The physics, motor, ground tackle, grounding
## probes and polar are their own resources next to it (data/boats/<id>_*.tres); the geometry
## below is in the boat's local frame unless a comment says otherwise: metres, x to starboard,
## y up from the waterline, z aft of the centre of gravity (the bow points to -Z). "Boat frame"
## values are (forward, up, starboard), as SailRig and BoatPhysics use them.

@export var id: StringName = &""
## Display name key in data/text/en.csv (BOAT_<ID>).
@export var name_key: String = ""
## Purchase price at a boatyard (#9), dollars.
@export var price: int = 0
## The hold (issue #8; Economy.hold_capacity): kg and m3 of cargo. 0 = the economy config's
## hold (data/economy.tres), which is the Sloop 32's.
@export var cargo_capacity_kg: float = 0.0
@export var cargo_capacity_m3: float = 0.0
## The livery a new boat of this type gets (#111; Livery.for_type copies it).
@export var default_livery: Livery

@export_group("Systems")
@export var physics: BoatConfig
@export var motor: MotorConfig
@export var anchor: AnchorConfig  # ground tackle and the bow roller
@export var grounding: GroundingConfig  # keel, bow and rudder probes
@export var polar: PolarTable
## AutoConfig property -> value: auto-sail tuning that differs for this boat (sail-carrying
## limits); applied over data/auto_config.tres by auto_config().
@export var auto_overrides: Dictionary = {}

@export_group("Hull")
## Stations bow to stern: z, half beam, deck height, keel line height. The first station is
## a point (half beam 0: the stem line); the last is the sloped transom.
@export var stations: Array[Vector4] = []
## Per station: flare (the hull narrows below the deck edge) and rake (lower profile points
## move aft by rake * height below the deck edge; negative on the transom slopes it).
@export var flare: Array[float] = []
@export var rake: Array[float] = []
@export var deck_y: float = 0.0  # the deck the fittings stand on
@export var cabin_size := Vector3.ZERO
## Issue #8: an optional spray dodger over the companionway and bimini over the cockpit (box
## size and centre; a zero size = none).
@export var dodger_size := Vector3.ZERO
@export var dodger_pos := Vector3.ZERO
@export var bimini_size := Vector3.ZERO
@export var bimini_pos := Vector3.ZERO
@export var cabin_pos := Vector3.ZERO
@export var cockpit_size := Vector3.ZERO  # the teak cockpit sole
@export var cockpit_pos := Vector3.ZERO
@export var keel_size := Vector3.ZERO
@export var keel_pos := Vector3.ZERO
@export var bulb_size := Vector3.ZERO
@export var bulb_pos := Vector3.ZERO
@export var rudder_z: float = 0.0  # rudder stock
@export var rudder_blade_size := Vector3.ZERO
@export var rudder_blade_pos := Vector3.ZERO  # from the stock
## Waterline outline for contact (#90, HullOutline): boat frame x forward, y starboard.
@export var outline := PackedVector2Array()
## Starboard hull side points that lie against a dock face (manual docking), boat frame as the
## outline; mirrored for port.
@export var dock_side_points := PackedVector2Array()

@export_group("Rig")
@export var mast_z: float = 0.0
@export var mast_top_y: float = 0.0
@export var spreader_share: float = 0.7  # spreaders at this share of mast_top_y
@export var boom_above_deck: float = 0.0  # gooseneck height over deck_y
@export var boom_length: float = 0.0
@export var jib_tack := Vector3.ZERO  # stemhead
@export var backstay_foot := Vector3.ZERO
@export var chainplate := Vector3.ZERO  # starboard shroud chainplate (port mirrored)
@export var head_chord: float = 0.0  # mainsail chord at the head
@export var jib_head_along: float = 0.0  # jib head along the forestay from the tack
@export var jib_foot: float = 0.0
@export var jib_clew_rise: float = 0.0
@export var pole_y: float = 0.0  # whisker pole on the mast
@export var traveller := Vector3.ZERO  # boat frame
@export var winch := Vector3.ZERO  # boat frame, starboard sheet winch (port mirrored)

@export_group("Fittings")
@export var cockpit_z := Vector2.ZERO  # fore and aft ends of the cockpit
## #6: the cockpit well (cockpit_size / cockpit_pos footprint): its teak sole this far below deck_y.
@export var cockpit_depth_m: float = 0.45
## How the boat is steered (issue #7): &"wheel" on a pedestal, or &"tiller" on the rudder head.
@export var steering: StringName = &"wheel"
@export var tiller_length_m: float = 0.0  # tiller: from the rudder head (pedestal_z) forward
@export var pedestal_z: float = 0.0  # steering pedestal (wheel just aft) or the rudder head
## #6: twin wheels this far either side of the centreline (0 = one wheel on the centreline), so the
## seated helmsman on the windward bench has a wheel in front of him; and the wheel's rim radius.
@export var wheel_x: float = 0.0
@export var wheel_r_m: float = 0.42
## First person eye, aft of pedestal_z (negative: forward of it, beside a tiller).
@export var helm_eye_behind_m: float = 0.5
@export var helm_x: float = 0.0  # helmsman's seat off the centreline (first person)
## #6: the seated helmsman's eye above the cockpit sole (below the boom, as on a real boat).
@export var helm_eye_height_m: float = 1.2
## First person telltale view (#6, R3 hold): the eye this far out to windward and aft of the
## jib's 25% telltale pair; a taller rig needs it further out to fit the 50% pair in frame.
@export var telltale_eye_out_m: float = 4.0
@export var telltale_eye_aft_m: float = 1.5
@export var flag_hoist_y: float = 0.0  # top of the ensign's hoist on the backstay
@export var pulpit_z: float = 0.0  # bow pulpit: the sidelights
@export var pulpit_deck_y: float = 0.0
@export var pulpit_height_m: float = 0.0
@export var side_light_x: float = 0.0
@export var pushpit_z: float = 0.0  # stern pulpit: the stern light
@export var pushpit_deck_y: float = 0.0
@export var pushpit_height_m: float = 0.0
@export var pushpit_half_w: float = 0.0
@export var steaming_y: float = 0.0  # steaming light on the mast's front
@export var anchor_ball := Vector3.ZERO  # in the foretriangle
@export var fender_z: Array[float] = []
@export var fender_y: float = 0.0  # fender centre above the waterline
@export var bow_cleat := Vector3.ZERO
@export var stern_cleat := Vector3.ZERO  # starboard quarter (port mirrored)
@export var companionway := Vector3.ZERO
@export var hatch := Vector3.ZERO  # forehatch (fire smoke)
@export var bow_x: float = 0.0  # the stem at the waterline (the outline's bow), boat frame
@export var bow_point_x: float = 0.0  # boat frame: the bow mooring lines and lessons measure from
## Where the boat's sounds come from: &"bow", &"mid", &"stern", &"cabin", &"main", &"jib".
@export var sound_points: Dictionary = {}

@export_group("Water effects")
@export var spray_bow_z: float = 0.0  # where the bow spray starts (Waves sampled there)
@export var spray_bow_y: float = 0.0
@export var wake_base_width_m: float = 0.0
@export var exhaust := Vector3.ZERO  # exhaust port, port quarter
@export var prop_foam_z: float = 0.0  # where the prop wash foam starts


## The auto-sail settings for this boat: base, then auto_overrides.
func auto_config(base: AutoConfig) -> AutoConfig:
	if auto_overrides.is_empty():
		return base
	var out: AutoConfig = base.duplicate() as AutoConfig
	for k: Variant in auto_overrides:
		out.set(StringName(str(k)), auto_overrides[k])
	return out


func mast_x() -> float:
	return -mast_z


func gooseneck_y() -> float:
	return deck_y + boom_above_deck


func stem_z() -> float:
	return stations[0].x


func transom_z() -> float:
	return stations[stations.size() - 1].x


## The hull's half beam at boat-local z (+ aft), from the stations.
func half_beam(z: float) -> float:
	var st: Array[Vector4] = stations
	if z <= st[0].x:
		return st[0].y
	for i: int in range(1, st.size()):
		if z <= st[i].x:
			return lerpf(st[i - 1].y, st[i].y, (z - st[i - 1].x) / (st[i].x - st[i - 1].x))
	return st[st.size() - 1].y


## Berth needs (#9): length overall, beam and draft, metres.
func berth_length_m() -> float:
	return physics.loa_m


func berth_beam_m() -> float:
	return physics.beam_m


func berth_draft_m() -> float:
	return physics.draft_m
