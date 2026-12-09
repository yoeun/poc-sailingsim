extends QualityScript
## engine_fire (ticket 61): an engine fire seen from the helm. The boat sails a beam reach by hand;
## at FIRE_T the fire starts (Emergencies.start(&"fire")) and grey smoke pours from the
## companionway, thickening over 60 s (the still is taken before it is out of control).
## Marker: fire.

const FIRE_T: float = 3.0

var _em: Emergencies


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg - 90.0)
	target_heading = heading_for_twa(90.0)
	boat.physics.u = 3.0
	boat.snap_visual()
	helm_on = true
	_em = world.get("emergencies") as Emergencies


func tick(t: float) -> void:
	InputRouter.hide_help()
	if t >= FIRE_T and not has_mark("fire"):
		_em.start(&"fire")
		mark("fire")
	drive()
