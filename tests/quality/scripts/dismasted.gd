extends QualityScript
## dismasted (ticket 61): the dismasted look. The boat sails close-hauled on starboard; at
## PART_T the windward shroud parts and at DISMAST_T the mast goes over the side (Emergencies, as
## the 30 s rule would). RigVisuals drops the mast to leeward in 0.5 s, then hides the mast,
## boom, sails and flag and shows the 1.5 m broken stump. The boat then lies a-hull, steered
## beam-on. Marker: down (the mast has fallen).

const PART_T: float = 3.0
const DISMAST_T: float = 5.0

var _em: Emergencies


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg - 50.0)
	target_heading = heading_for_twa(50.0)
	boat.physics.u = 3.0
	boat.snap_visual()
	helm_on = true
	_em = world.get("emergencies") as Emergencies


func tick(t: float) -> void:
	InputRouter.hide_help()
	if t >= PART_T and _em.shroud_side == 0:
		_em.start(&"rigging_failure")
	if t >= DISMAST_T and not boat.physics.dismasted:
		_em.call("_dismast")
	if boat.physics.dismasted and not has_mark("down"):
		mark("down")
		target_heading = heading_for_twa(90.0)
	drive()
