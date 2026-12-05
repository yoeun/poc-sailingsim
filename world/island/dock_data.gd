@tool
class_name DockData
extends Resource
## One dock (ticket 18). The island builder fills the berths and the approach point at load.

@export var id: StringName
@export var island_id: StringName
@export var position: Vector2  # T-head centre
@export var heading_deg: float  # direction the pier points from shore to sea
@export var services: PackedStringArray = ["cargo"]  # "cargo", "fuel", "repair", "market"
@export var market_id: StringName
# filled by the builder at load:
var berths: Array[Transform3D] = []  # one per side of the T-head; −Z = bow
var approach_point: Vector2  # 30 m off the T-head along heading
