@tool
class_name IslandData
extends Resource
## The few numbers an island is built from (#50). Region files (#79) list these.

enum Type { HARBOR, CAY, HIGH, ATOLL, MARINA, ROCKY_FIR, FJORD }  # ATOLL, MARINA: 66; ROCKY_FIR, FJORD: 44

@export var id: StringName
@export var display_name: String
@export var type: Type = Type.HARBOR
@export var seed: int = 7
@export var position: Vector2  # world x, z of the island centre
@export var radius_m: float = 70.0  # 15–200 (atolls up to 600, ROCKY_FIR 1000; FJORD: half its inlet)
@export var rotation_deg: float = 0.0  # turns the whole island; the dock faces rotation + dock_angle
## (FJORD: the inlet's heading from its mouth to its head)
@export var dock_angle_deg: float = 0.0
@export var peak_height_m: float = 14.0  # 0–40 (HIGH up to 120)
@export var palm_count: int = 48  # ROCKY_FIR and FJORD: the fir count (#74)
@export var village: bool = true  # cottages and beach bar (HARBOR)
## Issue #74: extra depth (m) dredged at the T-head and in the marina basin, for a big tide (the
## T-head must keep water at the lowest tide); 0 keeps #50's depths.
@export var dredge_m: float = 0.0
## Issue #91 (ATOLL): a lighthouse on the northern motu with its keeper's hut (otherwise an
## isolated-danger mark off the most exposed point of the reef), and the three yellow practice
## marks in the lagoon (Learn lessons).
@export var lighthouse: bool = false
@export var practice_marks: bool = false
## Issue #18 (FJORD): how much the glacier calves floating ice (0 = none; 1.0 = IceConfig's base
## rate, 2.0 = twice as often). Ignored, with a warning, on any other island type.
@export var calving: float = 0.0
@export var dock_ids: Array[StringName] = []
@export var anchorage_ids: Array[StringName] = []
@export var mark_ids: Array[StringName] = []
