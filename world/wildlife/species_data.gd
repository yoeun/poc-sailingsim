class_name SpeciesData
extends Resource
## One wildlife species as data (tickets 28 and 29). Defined here by ticket 28 with the fields
## ticket 29 lists; birds use id, name_key, times, max_weather, group_size, length_m (wingspan)
## and swim_speed_mps (cruising flight speed). Ticket 29 extends it.

@export var id: StringName
@export var name_key: String
@export var depth_range_m: Vector2  # water depth where it lives
@export var bottoms: Array[int] = []  # Seabed.Bottom values; empty = any
@export var land_distance_m: Vector2  # min, max distance from land
@export var times: PackedStringArray = ["day", "night"]
@export var max_weather: StringName = &"rain"  # never at or above the next kind
@export var group_size: Vector2i
@export var chance_per_game_h: float  # spawn chance per game hour in suitable water
@export var behaviours: PackedStringArray
@export var length_m: float
@export var swim_speed_mps: float
## Birds (ticket 74): drawn this much larger than length_m so they read from the chase camera.
@export var display_scale: float = 1.0
@export var min_boat_distance_m: float = 2.0
@export var seasons: PackedStringArray = []  # e.g. ["dry"]; empty = all year
# Room for later fishing and diving (unused in v1, keep in the data):
@export var catchable: bool = false
@export var bait: PackedStringArray = []
@export var depth_pref_m: Vector2 = Vector2.ZERO  # where it swims in the water column
