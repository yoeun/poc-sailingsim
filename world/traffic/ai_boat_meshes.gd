class_name AiBoatMeshes
extends RefCounted
## Extra low-poly pieces for the AI boats (#66), in BoatMeshes' frame (-Z bow, y = 0 at
## the waterline, the 9.75 m sloop): the sloop's set sails at a fixed trim (main and jib to
## starboard; AiBoat mirrors them for the other tack) and the freighter's mast for its aft
## masthead light. Built once and shared.

const SAIL := Color(0.96, 0.95, 0.9)
const MAST := Vector3(0.0, 1.0, -1.6)  # BoatMeshes.sloop_mesh's mast foot
const MAIN_TRIM_DEG: float = 12.0
const JIB_TRIM_DEG: float = 16.0
const SHIP_MAST_Z: float = 11.8
## #11: the car and passenger ferry (28 m, house forward, open car deck aft) and the small
## fishing boat (10 m: cabin forward, mast and net drum or trawl gantry aft).
const FERRY_MESH_M: float = 28.0
const FERRY_BRIDGE_Z: float = -7.0  # the wheelhouse wings (sidelights)
const FERRY_MAST_TOP_M: float = 9.6
const FISH_MESH_M: float = 10.0
const FISH_MAST_Z: float = 0.75
const FISH_MAST_TOP_M: float = 6.8
const FISH_TOP_LAMP_Y: float = 6.4  # the upper all-round lamp; the white one is 1.5 m lower
const FISH_WHITE_LAMP_Y: float = 4.9

static var _ship: ArrayMesh
static var _sails: ArrayMesh
static var _ship_mast: ArrayMesh


## Main and jib, sheeted to starboard.
static func sails_mesh() -> ArrayMesh:
	if _sails != null:
		return _sails
	var st: SurfaceTool = LowPoly.new_st()
	var m: float = deg_to_rad(MAIN_TRIM_DEG)
	var head := MAST + Vector3(0.0, 13.2, 0.0)
	var tack := MAST + Vector3(0.0, 1.75, 0.05)
	var boom: float = 4.9
	var clew := tack + Vector3(sin(m), 0.0, cos(m)) * boom
	var mid := (head + clew) * 0.5 + Vector3(sin(m), 0.0, cos(m)) * 0.45  # a little roach
	LowPoly.tri(st, tack, head, mid, SAIL)
	LowPoly.tri(st, tack, mid, clew, SAIL)
	var j: float = deg_to_rad(JIB_TRIM_DEG)
	var jtack := Vector3(0.0, 1.25, -4.75)
	var jhead := MAST + Vector3(0.0, 11.8, -0.1)
	var foot: float = 4.6
	var jclew := jtack + Vector3(sin(j), 0.15, cos(j)) * foot
	LowPoly.tri(st, jtack, jhead, jclew, SAIL)
	_sails = st.commit()
	return _sails


## The AI coaster (34 m, BoatMeshes' frame): a sheered hull with a raised forecastle, two
## green hatch covers, a yellow derrick, a two-deck white bridge aft with window bands and bridge
## wings, a funnel with a red band and a foremast. More detail than the moored PoC freighter,
## since this one is seen up close under way.
static func ship_mesh(hull_col: Color = Color(0.62, 0.16, 0.13)) -> ArrayMesh:
	if _ship != null:
		return _ship
	var st: SurfaceTool = LowPoly.new_st()
	var white := BoatMeshes.WHITE
	var glass := BoatMeshes.GLASS
	var dark := Color(0.15, 0.15, 0.17)
	var prof: Array[PackedVector3Array] = BoatMeshes._hull(
		st, Vector4(34.0, 8.0, 3.0, 1.6), 2.6, hull_col, dark, 0.8
	)
	BoatMeshes._deck(st, prof, Color(0.40, 0.42, 0.40))
	BoatMeshes._b(st, Vector3(0, 4.0, -13.5), Vector3(6.2, 1.2, 5.0), hull_col)  # forecastle
	BoatMeshes._b(st, Vector3(0, 4.65, -13.5), Vector3(6.0, 0.1, 4.8), Color(0.40, 0.42, 0.40))
	for z: float in [-7.5, -0.5]:  # hatch covers
		BoatMeshes._b(st, Vector3(0, 3.6, z), Vector3(5.8, 0.8, 6.0), Color(0.25, 0.45, 0.30))
		for k: float in [-2.0, 0.0, 2.0]:
			BoatMeshes._b(
				st, Vector3(0, 4.02, z + k), Vector3(5.9, 0.06, 0.12), Color(0.18, 0.35, 0.22)
			)
	# Bridge: a lower accommodation deck, the wheelhouse with its wings, window bands.
	BoatMeshes._b(st, Vector3(0, 4.6, 12.5), Vector3(7.0, 2.6, 6.0), white)
	BoatMeshes._b(st, Vector3(0, 7.1, 11.8), Vector3(6.0, 2.4, 4.4), white)
	BoatMeshes._b(st, Vector3(0, 8.05, 11.8), Vector3(9.2, 0.25, 2.2), white)  # bridge wings
	BoatMeshes._b(st, Vector3(0, 7.5, 9.57), Vector3(5.6, 0.9, 0.06), glass)  # wheelhouse front
	for x: float in [-3.02, 3.02]:
		BoatMeshes._b(st, Vector3(x, 7.5, 11.8), Vector3(0.06, 0.8, 3.6), glass)
		BoatMeshes._b(st, Vector3(x * 1.17, 4.9, 12.5), Vector3(0.06, 0.6, 5.0), glass)
	BoatMeshes._b(st, Vector3(0, 8.45, 11.8), Vector3(6.2, 0.15, 4.6), white)  # wheelhouse roof
	# Funnel: dark top, red band, white body.
	BoatMeshes._b(st, Vector3(0, 9.6, 14.3), Vector3(1.8, 2.0, 1.8), white)
	BoatMeshes._b(st, Vector3(0, 10.4, 14.3), Vector3(1.85, 0.5, 1.85), Color(0.75, 0.12, 0.1))
	BoatMeshes._b(st, Vector3(0, 10.85, 14.3), Vector3(1.85, 0.3, 1.85), dark)
	var derrick := Color(0.95, 0.75, 0.15)
	LowPoly.prism(st, Vector3(0, 3.2, 3.0), Vector3(0, 14.0, 3.0), 0.25, 0.18, 6, derrick)
	LowPoly.prism(st, Vector3(0, 4.0, 3.0), Vector3(0, 11.0, -8.0), 0.15, 0.1, 6, derrick)
	LowPoly.prism(st, Vector3(0, 4.6, -13.0), Vector3(0, 9.0, -13.0), 0.12, 0.08, 6, white)
	_ship = st.commit()
	return _ship


## The freighter's signal mast over its bridge, up to top_m.
static func ship_mast_mesh(top_m: float) -> ArrayMesh:
	if _ship_mast != null:
		return _ship_mast
	var st: SurfaceTool = LowPoly.new_st()
	var foot := Vector3(0.0, 8.5, SHIP_MAST_Z)
	LowPoly.prism(st, foot, Vector3(0.0, top_m, SHIP_MAST_Z), 0.14, 0.09, 6, BoatMeshes.WHITE)
	LowPoly.prism(
		st,
		Vector3(-1.2, top_m - 1.6, SHIP_MAST_Z),
		Vector3(1.2, top_m - 1.6, SHIP_MAST_Z),
		0.06,
		0.06,
		4,
		BoatMeshes.WHITE
	)
	_ship_mast = st.commit()
	return _ship_mast


## The Northern Sound ferry (#11), 28 m, BoatMeshes' frame: a dark sheered hull, a white passenger
## house and wheelhouse forward with window bands and bridge wings, an open car deck aft with
## bulwarks and four cars, a bow-door line, a funnel with a coloured band and a mast.
static func ferry_mesh(hull_col: Color, trim_col: Color) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var white := BoatMeshes.WHITE
	var glass := BoatMeshes.GLASS
	var dark := Color(0.15, 0.15, 0.17)
	var deck := Color(0.38, 0.40, 0.40)
	var prof: Array[PackedVector3Array] = BoatMeshes._hull(
		st, Vector4(FERRY_MESH_M, 8.5, 2.2, 0.9), 1.6, hull_col, dark, 0.75
	)
	BoatMeshes._deck(st, prof, deck)
	# Passenger house forward (z -13 to -2): two decks, window bands, the wheelhouse on top.
	BoatMeshes._b(st, Vector3(0, 3.4, -7.5), Vector3(7.6, 2.4, 11.0), white)
	BoatMeshes._b(st, Vector3(0, 3.7, -7.5), Vector3(7.7, 0.7, 11.1), trim_col)  # stripe
	BoatMeshes._b(st, Vector3(0, 5.5, -7.0), Vector3(6.6, 1.4, 8.0), white)
	for x: float in [-3.82, 3.82]:
		BoatMeshes._b(st, Vector3(x, 3.5, -7.5), Vector3(0.06, 0.7, 9.6), glass)
	for x: float in [-3.32, 3.32]:
		BoatMeshes._b(st, Vector3(x, 5.6, -7.0), Vector3(0.06, 0.8, 6.6), glass)
	BoatMeshes._b(st, Vector3(0, 5.6, -11.03), Vector3(6.0, 0.8, 0.06), glass)  # wheelhouse front
	BoatMeshes._b(st, Vector3(0, 6.3, -7.0), Vector3(9.2, 0.18, 2.0), white)  # bridge wings
	BoatMeshes._b(st, Vector3(0, 6.35, -7.0), Vector3(6.8, 0.16, 8.2), white)  # roof
	# Open car deck aft: low bulwarks, four cars, an aft ramp line.
	for x: float in [-4.1, 4.1]:
		BoatMeshes._b(st, Vector3(x, 2.85, 5.5), Vector3(0.18, 0.8, 16.0), hull_col)
	BoatMeshes._b(st, Vector3(0, 2.85, 13.6), Vector3(8.0, 0.8, 0.18), hull_col)
	var cars: Array[Color] = [
		Color(0.70, 0.12, 0.10),
		Color(0.82, 0.82, 0.80),
		Color(0.12, 0.25, 0.50),
		Color(0.25, 0.28, 0.30),
	]
	var i: int = 0
	for z: float in [1.2, 6.2, 11.0]:
		for x: float in [-1.9, 1.9]:
			if i >= 6:
				break
			var c: Color = cars[i % cars.size()]
			BoatMeshes._b(st, Vector3(x, 3.2, z), Vector3(1.8, 0.75, 4.0), c)
			BoatMeshes._b(st, Vector3(x, 3.85, z + 0.2), Vector3(1.6, 0.55, 2.2), glass)
			i += 1
	# Funnel behind the house and the mast on the wheelhouse roof.
	BoatMeshes._b(st, Vector3(0, 7.3, -1.0), Vector3(2.0, 2.0, 2.6), white)
	BoatMeshes._b(st, Vector3(0, 7.6, -1.0), Vector3(2.05, 0.5, 2.65), trim_col)
	BoatMeshes._b(st, Vector3(0, 8.4, -1.0), Vector3(2.05, 0.3, 2.65), dark)
	LowPoly.prism(
		st, Vector3(0, 6.4, -8.0), Vector3(0, FERRY_MAST_TOP_M, -8.0), 0.12, 0.08, 6, white
	)
	return st.commit()


## A small fishing boat (#11), 10 m: a hull in hull_col with a stripe in trim_col, the wheelhouse
## forward, a mast aft of it, and either two trolling poles and a net drum aft (gillnetter or
## troller) or an A-frame gantry over the stern (trawl).
static func fishing_mesh(hull_col: Color, trim_col: Color, trawl: bool) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var white := BoatMeshes.WHITE
	var glass := BoatMeshes.GLASS
	var spar := BoatMeshes.SPAR
	var prof: Array[PackedVector3Array] = BoatMeshes._hull(
		st, Vector4(FISH_MESH_M, 3.5, 1.0, 0.5), 0.7, hull_col, BoatMeshes.ANTIFOUL, 0.8
	)
	BoatMeshes._deck(st, prof, Color(0.45, 0.47, 0.45))
	BoatMeshes._b(st, Vector3(0, 0.78, 0), Vector3(3.45, 0.14, FISH_MESH_M * 0.8), trim_col)
	BoatMeshes._b(st, Vector3(0, 1.95, -1.9), Vector3(2.6, 1.9, 3.0), white)  # wheelhouse
	BoatMeshes._b(st, Vector3(0, 2.95, -1.9), Vector3(2.8, 0.12, 3.2), trim_col)  # roof
	BoatMeshes._b(st, Vector3(0, 2.1, -3.42), Vector3(2.3, 0.8, 0.06), glass)
	for x: float in [-1.32, 1.32]:
		BoatMeshes._b(st, Vector3(x, 2.1, -1.9), Vector3(0.06, 0.7, 2.2), glass)
	LowPoly.prism(
		st,
		Vector3(0, 1.0, FISH_MAST_Z),
		Vector3(0, FISH_MAST_TOP_M, FISH_MAST_Z),
		0.1,
		0.06,
		6,
		spar
	)
	if trawl:
		for x: float in [-1.3, 1.3]:
			LowPoly.prism(st, Vector3(x, 1.0, 3.8), Vector3(x * 0.25, 4.2, 3.8), 0.1, 0.08, 5, spar)
		LowPoly.prism(st, Vector3(-0.4, 4.2, 3.8), Vector3(0.4, 4.2, 3.8), 0.09, 0.09, 5, spar)
		BoatMeshes._b(st, Vector3(0, 1.45, 2.2), Vector3(1.8, 0.7, 1.4), Color(0.8, 0.45, 0.1))
	else:
		for x: float in [-1.0, 1.0]:  # trolling poles, angled out
			var tip := Vector3(x * 3.6, 5.2, FISH_MAST_Z + 0.2)
			LowPoly.prism(st, Vector3(x * 0.5, 2.0, FISH_MAST_Z), tip, 0.07, 0.04, 5, spar)
		LowPoly.prism(
			st,
			Vector3(-1.0, 1.6, 3.3),
			Vector3(1.0, 1.6, 3.3),
			0.65,
			0.65,
			8,
			Color(0.8, 0.45, 0.1)
		)
	return st.commit()


## The day shape of a vessel engaged in fishing (Rule 26): two black cones, apexes together,
## up the mast. Enlarged to read at a distance.
static func fishing_day_shape() -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var black := Color(0.05, 0.05, 0.06)
	var y: float = FISH_MAST_TOP_M + 0.25
	var z: float = FISH_MAST_Z
	var r: float = 0.4
	LowPoly.prism(st, Vector3(0, y, z), Vector3(0, y + 0.5, z), r, 0.0, 8, black, false, true)
	LowPoly.prism(st, Vector3(0, y + 0.5, z), Vector3(0, y + 1.0, z), 0.0, r, 8, black, true)
	return st.commit()
