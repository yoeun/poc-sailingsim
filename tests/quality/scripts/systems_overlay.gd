extends QualityScript
## systems_overlay (ticket 60): the Systems overlay over a Cruise sailing game. The boat sails a
## beam reach in the home region by hand; at OPEN_AT_S the overlay opens and selects the Seacocks
## group (the head intake row, its grey explanation under it), with a little water in the bilge,
## and the galley sink closed so the chips show both values. Marker: systems.

const OPEN_AT_S: float = 8.0

var _overlay: SystemsOverlay


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg - 90.0, true)  # already on the beam reach it holds
	target_heading = heading_for_twa(90.0)
	boat.physics.u = 3.0
	boat.snap_visual()
	helm_on = true
	_overlay = world.get("systems_overlay") as SystemsOverlay
	_overlay.poll_pump_keys = false
	var s: BoatSystems = world.get("boat_systems") as BoatSystems
	s.set_seacock(&"galley_sink", false)
	s.set_breaker(&"anchor_light", false)
	s.hull.water_l = 180.0


func tick(t: float) -> void:
	InputRouter.hide_help()
	if t >= OPEN_AT_S and not _overlay.is_open:
		_overlay.open()
		_overlay.select_group(&"seacocks")
		mark("systems")
	drive()
