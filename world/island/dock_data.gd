@tool
class_name DockData
extends Resource
## One dock (ticket 18): a T-dock, or a marina's cargo quay, fuel dock or visitor slips (ticket
## 66). The island builder fills the berths, the approach point and the entrance at load.

@export var id: StringName
@export var island_id: StringName
@export var position: Vector2  # T-head centre
@export var heading_deg: float  # direction the pier points from shore to sea
@export var services: PackedStringArray = ["cargo"]  # "cargo", "fuel", "repair", "market"
@export var market_id: StringName
# filled by the builder at load:
var berths: Array[Transform3D] = []  # one per side of the T-head; −Z = bow
var approach_point: Vector2  # 30 m off the T-head along heading (marina: off the berth line)
## Marina docks (ticket 66): 60 m outside the breakwater gap, on the entrance line; the docking
## path (ticket 23) comes in through it. Vector2.INF for a T-dock.
var entrance_point: Vector2 = Vector2.INF
