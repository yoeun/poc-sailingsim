extends QualityScript
## mob_dummy (ticket 35): the crew-overboard dummy (the life ring and dan buoy) in the water, seen
## from the chase camera about 30 m away, by day and at night. The boat lies stopped close to the
## wind with the jib furled and the main let fly (as when coming back to a person overboard); the
## Cruise practice is started from the World (so the HUD shows the MOB pill) and drops the dummy at
## once. The script keeps the dummy DUMMY_AHEAD_M ahead and DUMMY_SIDE_M to starboard of the bow so
## each still frames it the same way: the chase camera (pitch 0.1, zoom 1) is about 15.5 m behind
## the boat, so the dummy is about 31 m from it, 17 degrees right of the bow: clear of the main
## (let fly to port) and of the HUD's right column. The drop time is pinned to DROP_T so the night
## stills catch the strobe on (t = DROP_T + 2 k + 0.15) and off.

const DROP_T: float = 4.0
const DUMMY_AHEAD_M: float = 10.0
const DUMMY_SIDE_M: float = 9.0
const LIE_TWA_DEG: float = 55.0

var _mob: MobPractice


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg - LIE_TWA_DEG)
	target_heading = heading_for_twa(LIE_TWA_DEG)
	helm_on = true
	boat.physics.u = 0.5
	boat.controls.cmd_furl_tap()
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.physics.main_sheet = 1.0
	_mob = world.get("mob") as MobPractice


func tick(t: float) -> void:
	boat.physics.main_sheet = 1.0
	if t >= DROP_T and _mob.state == MobPractice.State.IDLE and not has_mark("dropped"):
		_mob.start()
		_mob.set("_wait", 0.0)
	if _mob.dummy != null:
		if not has_mark("dropped"):
			mark("dropped")
			_mob.dummy.drop_sim_time = DROP_T
		var p: BoatPhysics = boat.physics
		_mob.dummy.pos = (
			p.pos + p.forward() * (MobChecker.BOW_M + DUMMY_AHEAD_M) + p.starboard() * DUMMY_SIDE_M
		)
		_mob.drop_point = _mob.dummy.pos
	drive()
