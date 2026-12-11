@tool
class_name DockData
extends Resource
## One dock (#50): a T-dock, or a marina's cargo quay, fuel dock or visitor slips (ticket
## #91). The island builder fills the berths, the approach point and the entrance at load.

@export var id: StringName
@export var island_id: StringName
@export var position: Vector2  # T-head centre
@export var heading_deg: float  # direction the pier points from shore to sea
@export var services: PackedStringArray = ["cargo"]  # "cargo", "fuel", "repair", "market"
@export var market_id: StringName
# filled by the builder at load:
var berths: Array[Transform3D] = []  # one per side of the T-head; −Z = bow
## Issue #8: per berth (as `berths`) the biggest boat it takes: Vector3(length overall, beam,
## draft) in metres. A missing entry or a zero component = no limit.
var berth_max: Array[Vector3] = []
var approach_point: Vector2  # 30 m off the T-head along heading (marina: off the berth line)
## Marina docks (#91): 60 m outside the breakwater gap, on the entrance line; the docking
## path (#55) comes in through it. Vector2.INF for a T-dock.
var entrance_point: Vector2 = Vector2.INF


## Issue #8: berth i takes a boat this size (docking only offers berths that do).
func berth_fits(i: int, loa_m: float, beam_m: float, draft_m: float) -> bool:
	if i < 0 or i >= berth_max.size():
		return true
	var m: Vector3 = berth_max[i]
	return (
		(m.x <= 0.0 or loa_m <= m.x + 1e-6)
		and (m.y <= 0.0 or beam_m <= m.y + 1e-6)
		and (m.z <= 0.0 or draft_m <= m.z + 1e-6)
	)
