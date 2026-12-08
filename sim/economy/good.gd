class_name Good
extends Resource
## One trade good (ticket 24): data/goods/<id>.tres, listed in data/economy.tres.

@export var id: StringName
@export var name_key: String  # tr() key, e.g. "GOOD_FRUIT"
@export var base_price: float
@export var weight_kg: float
@export var volume_m3: float
## Game hours a unit keeps (0 = never). With needs_ice the clock only runs while the unit is not
## covered by ice aboard (fish: EconomyConfig.ice_keeps_fish units per ice unit).
@export var spoil_game_h: float = 0.0
@export var needs_ice: bool = false
@export var contract_only: bool = false
