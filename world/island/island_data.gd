@tool
class_name IslandData
extends Resource
## The few numbers an island is built from (ticket 18). Region files (ticket 54) list these.

enum Type { HARBOR, CAY, HIGH, ATOLL, MARINA, ROCKY_FIR, FJORD }  # ATOLL, MARINA: 66; ROCKY_FIR, FJORD: 44

@export var id: StringName
@export var display_name: String
@export var type: Type = Type.HARBOR
@export var seed: int = 7
@export var position: Vector2  # world x, z of the island centre
@export var radius_m: float = 70.0  # 15–200 (atolls up to 600)
@export var rotation_deg: float = 0.0  # turns the whole island; the dock faces rotation + dock_angle
@export var dock_angle_deg: float = 0.0
@export var peak_height_m: float = 14.0  # 0–40 (HIGH up to 120)
@export var palm_count: int = 48
@export var village: bool = true  # cottages and beach bar (HARBOR)
@export var dock_ids: Array[StringName] = []
@export var anchorage_ids: Array[StringName] = []
@export var mark_ids: Array[StringName] = []
