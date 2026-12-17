class_name FastView
extends RefCounted
## The fast-forward screen (#16), shared by passage mode (#80) and time warp: while a passage
## runs or warp is at TimeConfig.warp_hidden_3d_from or above, the 3D view is off (the
## viewport's disable_3d), the boat's visual heave and pitch filters are off, the birds are away
## and the AudioDirector plays the passage mix. Moved out of Passage._set_3d(). One instance per
## World (Passage and TimeWarp share it), so the two never fight over the screen; update()
## applies only changes.

var host: Node  # any node in the World's viewport
var physics: BoatPhysics
var birds: Birds
var audio: AudioDirector
var hidden: bool = false


## Hidden while a passage runs (passage_factor above 1) or warp is at the hidden factors.
static func wanted() -> bool:
	return Clock.passage_factor > 1 or Clock.warp_factor >= Clock.config.warp_hidden_3d_from


func update() -> void:
	set_hidden(wanted())


func set_hidden(h: bool) -> void:
	if h == hidden:
		return
	hidden = h
	if host != null and host.is_inside_tree():
		host.get_viewport().disable_3d = h
	if physics != null:
		physics.visuals = not h
	if birds != null:
		birds.set_forced_hidden(h)
	if audio != null:
		audio.set_passage(h)
