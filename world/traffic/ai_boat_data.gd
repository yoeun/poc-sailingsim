class_name AiBoatData
extends Resource
## One AI boat of a region's fleet (ticket 36): its type and size, its home berth, its routes
## and its timetable. Routes are polylines (world x, z) from the home berth out to a stop: the
## first point is the berth, the second the point the boat reverses out to (a slip) or the
## first turn (the freighter); the last is where it stops (off a dock or at an anchorage). The
## way home is the same route backwards. tools/bake_traffic.gd writes the routes.

@export var id: StringName
@export var type: int = 0  # AiBoat.Type
@export var length_m: float = 10.0
@export var beam_m: float = 3.3
@export var draft_m: float = 1.8
@export var mass_kg: float = 5000.0  # 0 = immovable (the freighter)
@export var speed_kn: float = 6.0  # motorboats and the freighter; sloops sail the polar
@export var hull_color: Color = Color(0.95, 0.95, 0.93)
@export var trim_color: Color = Color(0.12, 0.18, 0.36)
## Home: the island and the marina slip index (MarinaShape.slips()) it lies in, or -1 for the
## cargo quay's freighter berth (MarinaShape.freighter_xf()); its world pose (baked).
@export var home_island: StringName = &""
@export var home_slip: int = -1
@export var home_pos: Vector2 = Vector2.ZERO
@export var home_heading_deg: float = 0.0
## True: the boat lies bow in and reverses out to the route's second point.
@export var reverse_out: bool = true
@export var routes: Array[PackedVector2Array] = []
@export var route_names: PackedStringArray = PackedStringArray()
## The stop at the end of a route: anchored (sloops at anchorages) or lying stopped.
@export var anchor_at_stop: bool = false
## Timetable (game hours). round_h > 0: departures every round_h from first_depart_h (the
## freighter); otherwise each trip leaves wait_h_min..wait_h_max after the boat got home.
## stop_h_min..stop_h_max at the stop. alternate: routes in turn, else a seeded random one.
@export var first_depart_h: float = 8.0
@export var round_h: float = 0.0
@export var wait_h_min: float = 1.0
@export var wait_h_max: float = 3.0
@export var stop_h_min: float = 0.2
@export var stop_h_max: float = 0.5
@export var alternate: bool = false
