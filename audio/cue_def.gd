class_name CueDef
extends Resource
## One named sound in audio/cue_table.tres (ticket 26): a one-shot cue (Cues.play) or a
## continuous layer (AudioDirector). Volumes are the full level; the director scales layers
## down from it.

@export var name: StringName
@export var streams: Array[AudioStream] = []  # one is picked at random per play
@export var bus: StringName = &"Boat"
@export var volume_db: float = 0.0
@export var pitch_min: float = 1.0
@export var pitch_max: float = 1.0
@export var positional: bool = false  # 3D (AudioStreamPlayer3D) when played at a point
@export var unit_size: float = 10.0  # 3D: the distance (m) at which it is at volume_db
## 3D: silent beyond this (m); 0 = unit_size x 60. Ticket 62's fog horns: 3,700 m (2 nm).
@export var max_distance: float = 0.0
@export var caption_key: String = ""  # "" = no caption
