class_name BoatSystemsConfig
extends Resource
## Tunables of the boat's systems (ticket 60, BoatSystems): timers, the emergency tiller, the
## pumps' switch-on level and the VHF. Boat-specific numbers live here (boat types, 86-89).

## Engine raw-water seacock closed while running: the warning, then the engine stops (s).
@export var overheat_warn_s: float = 30.0
@export var overheat_stop_s: float = 60.0
## Fuel shut-off closed while running: the fuel left in the lines lasts this long (s).
@export var fuel_lines_s: float = 20.0
## Emergency tiller: rigging time, rudder authority once rigged, HUD message interval.
@export var tiller_rig_s: float = 30.0
@export var tiller_authority: float = 0.6
@export var tiller_msg_every_s: float = 10.0
## A fire extinguisher's discharge (s).
@export var extinguisher_s: float = 10.0
## The electric bilge pump on Auto runs above this much water (L).
@export var pump_min_water_l: float = 5.0
## VHF: the channels the panel offers (22 is shown as 22A), the harbour's working channels that
## answer a radio check, the reply delays (s) and the default channel.
@export var vhf_channels: PackedInt32Array = PackedInt32Array([6, 9, 13, 16, 22, 68, 69, 71, 72])
@export var answer_channels: PackedInt32Array = PackedInt32Array([9, 68])
@export var distress_channel: int = 16
@export var reply_s: float = 3.0
@export var no_reply_s: float = 10.0
@export var default_channel: int = 16
