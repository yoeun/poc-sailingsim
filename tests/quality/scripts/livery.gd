extends QualityScript
## livery (tickets 87, 68): 12 kn from the west, a beam reach north on starboard tack (the sun
## to windward in the evening, so the side still is front lit). The boat wears the navy preset
## (navy hull, red name "Calder Wind") until SWITCH_S, then the cream preset (cream hull, tan
## bark sails, dark green name "Marlin Bay") with the clock set to golden hour (GOLDEN_H before
## sunset). Marker: cream.

const SWITCH_S: float = 45.0
const NAVY_PRESET: int = 1
const CREAM_PRESET: int = 2
const FIRST_NAME: String = "Calder Wind"
const SECOND_NAME: String = "Marlin Bay"
const GOLDEN_H: float = 0.7  # hours before sunset


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	boat.physics.u = Polars.speed_kn(sc.wind_kn, 90.0) * KN
	boat.snap_visual()
	helm_on = true
	boat.apply_livery(LiveryPalette.main().preset(NAVY_PRESET, FIRST_NAME))


func tick(t: float) -> void:
	if t >= SWITCH_S and not has_mark("cream"):
		mark("cream")
		boat.apply_livery(LiveryPalette.main().preset(CREAM_PRESET, SECOND_NAME))
		Clock.game_time = (SunCalc.event_hour(0, &"sunset") - GOLDEN_H) * 3600.0
	drive()
