class_name AiBoatMeshes
extends RefCounted
## Extra low-poly pieces for the AI boats (ticket 36), in BoatMeshes' frame (-Z bow, y = 0 at
## the waterline, the 9.75 m sloop): the sloop's set sails at a fixed trim (main and jib to
## starboard; AiBoat mirrors them for the other tack) and the freighter's mast for its aft
## masthead light. Built once and shared.

const SAIL := Color(0.96, 0.95, 0.9)
const MAST := Vector3(0.0, 1.0, -1.6)  # BoatMeshes.sloop_mesh's mast foot
const MAIN_TRIM_DEG: float = 12.0
const JIB_TRIM_DEG: float = 16.0
const SHIP_MAST_Z: float = 11.8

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
