class_name TrafficFleet
extends Resource
## A region's AI fleet (ticket 36): RegionData.traffic points at one (data/traffic/<id>.tres).

@export var boats: Array[AiBoatData] = []
## Channel polygons (world x, z) where the freighter counts as a ship confined to a channel
## (Rule 9): the marina approach, 150 m wide along its mark line (tools/bake_traffic.gd).
@export var channels: Array[PackedVector2Array] = []
