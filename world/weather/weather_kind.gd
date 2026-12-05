class_name WeatherKind
extends Resource
## One weather kind (ticket 13): what it does to the wind, the sea (through the wind), the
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
