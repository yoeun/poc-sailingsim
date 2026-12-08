class_name SpeciesData
extends Resource
## One wildlife species as data (tickets 28 and 29). Birds (world/wildlife/species/) use id,
## name_key, times, max_weather, group_size, length_m (wingspan), swim_speed_mps (cruising flight
## speed) and display_scale; marine life (data/species/, ticket 29) uses every field. Later fishing
## and diving reuse the same rows.

@export var id: StringName
@export var name_key: String
@export var depth_range_m: Vector2  # water depth where it lives
@export var bottoms: Array[int] = []  # Seabed.Bottom values; empty = any
## Ticket 29: one of `bottoms` must lie within this distance (turtles: coral within 500 m).
@export var bottom_within_m: float = 300.0
@export var land_distance_m: Vector2  # min, max distance from land
@export var times: PackedStringArray = ["day", "night"]
@export var max_weather: StringName = &"rain"  # never at or above the next kind
@export var group_size: Vector2i
@export var chance_per_game_h: float  # spawn chance per game hour in suitable water
@export var behaviours: PackedStringArray
@export var length_m: float
@export var swim_speed_mps: float
## Drawn this much larger than length_m so it reads from the chase camera (birds: ticket 74;
## the 12 cm reef fish: ticket 29).
@export var display_scale: float = 1.0
@export var min_boat_distance_m: float = 2.0
@export var seasons: PackedStringArray = []  # e.g. ["dry"]; empty = all year
# Room for later fishing and diving (unused in v1, keep in the data):
@export var catchable: bool = false
@export var bait: PackedStringArray = []
@export var depth_pref_m: Vector2 = Vector2.ZERO  # where it swims in the water column
