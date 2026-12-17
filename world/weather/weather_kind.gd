class_name WeatherKind
extends Resource
## One weather kind (#45): what it does to the wind, the sea (through the wind), the
## light, the fog and the rain. The six kinds live in data/weather/; `index` is the kind's rung
## on the Markov ladder (0 sunny ... 5 hurricane).

@export var id: StringName
@export var label_key: String
@export var index: int  # 0 sunny ... 5 hurricane (the Markov ladder)
@export var cloud_cover: float
@export var overcast: float
@export var darkness: float
@export var rain: float
@export var wind_kn: float
@export var gustiness: float
@export var fog_density: float
@export var lightning_per_min: float
## Issue #118: the sea this weather brings (Swell): the largest wave, trough to crest, and the period
## of the long waves. sea_height_max_m > 0: each spell of it rolls a height between the two.
@export var sea_height_m: float = 1.2
@export var sea_height_max_m: float = 0.0
@export var sea_period_s: float = 8.0
