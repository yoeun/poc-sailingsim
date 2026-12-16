class_name AiBoatData
extends Resource
## One AI boat of a region's fleet (#66): its type and size, its home berth, its routes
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
## Issue #11 (the Northern Sound's ferry and fishing boats). name_key: the vessel's name (a text
## key; "" = unnamed). Timetable: at_dawn = each trip leaves first_depart_h hours after dawn
## (not a fixed clock hour), daily = one trip a day; day_to_h > 0 closes a round_h timetable
## for the night (the last departure of the day is at or before it); return_h (clock hours,
## x > 0) = the stop ends in that window (a fishing boat comes home in the afternoon).
@export var name_key: String = ""
@export var at_dawn: bool = false
@export var daily: bool = false
@export var day_to_h: float = 0.0
@export var return_h: Vector2 = Vector2.ZERO
## A vessel engaged in fishing: at the end of its route it works the ground, running along
## work_route (a closed loop of points, the first one the route's end) at work_kn until the stop
## ends. trawl: it tows a trawl (Rule 26: all-round green over white), else other fishing gear
## (red over white).
@export var work_route: PackedVector2Array = PackedVector2Array()
@export var work_kn: float = 3.0
@export var trawl: bool = false
## The boat keeps its route when it gives way or takes the stand-on boat's last-moment action: it
## slows (TrafficConfig.keep_route_factor) instead of turning off (the ferry).
@export var keep_route: bool = false
## The harbour fairway is one lane for this boat (#11): it leaves its berth only when no other
## boat is moving in the fairway, and, coming home, waits outside for a boat leaving through it.
@export var single_lane: bool = false
## One prolonged blast on the horn when it leaves its berth (Rule 34).
@export var horn_on_depart: bool = false
## The tidal current carries the boat (AiBoat adds Waves.current to its motion).
@export var feels_current: bool = false
