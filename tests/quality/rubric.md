# Quality rubric (ticket 68)

The judge scores each `##` line 1-5 (3 acceptable, 4 good, 5 matches the reference). The tickets
in brackets choose which scenarios are scored on a line (a scenario's `tickets`, or its explicit
`rubric` list); Overall is scored everywhere. Each bullet is a sub-clause sent to the judge only
once the ticket in its brackets is done (`(-)` always). Yoeun's corrections become new bullets
here or tighter targets in quality_targets.tres. `Knobs:` lines list the tuning knobs to try when
the line fails (the judge never sees them).

## Water (2, 4)
- (2) The waves read as one coherent sea moving with the wind, not a repeating pattern; no visible tiling within 200 m.
- (4) The hull sits in the water: no floating above it, no clipping deeper than the waterline.
- (27) Spray and wake follow the hull.
- (18) Where an island is in view, the shoreline meets the water cleanly.
- (54) Where shallow water is in view, its colours read as sand and reef, the sea floor shows through it and the lagoon is calm.
Knobs: WaterConfig amp_scale (0.4-1.2), wavelength_scale (0.6-1.2), wind_exponent (1.5-2.0).

## Wind (3, 22)
- (3) The sea's ripples and whitecaps and the flag agree with the wind direction and strength.
- (83) Gusts are visible as darker cat's-paws before they hit.

## Boat motion (4)
- (4) Heel, pitch and roll look weighty, not twitchy or floaty; the boat slows visibly in a tack; no jitter on the mast tip at rest.

## Sails (5)
- (5) The sails are on the leeward side, shaped by trim, swing across smoothly in a tack or jibe, flog when luffing, and look smaller after each reef.

## Weather (13, 16, 17)
- (13) Each kind is recognisable from one still (sunny, partly cloudy, cloudy, rain, stormy, hurricane).
- (16) Rain streaks and lightning read as weather, not noise.
- (17) A squall is visible as a dark cell before it arrives.

## Sky (14, 15)
- (14) Sunsets and sunrises are vivid (warm horizon gradient, lit cloud undersides); night shows stars and moonlight and the boat is still readable.
- (15) No banding in the sky gradient.

## Wildlife (28, 29)
- (28) Birds look like gulls and boobies in the low-poly style, flap and glide naturally, bank in turns, and never pop in or out within 300 m.
- (74) Birds read clearly from the chase camera (drawn larger than life for that, a clear silhouette against sky and water); within 2 km of land, 3 gulls follow over the stern in the chase view.
- (29) Fish and dolphins look and move as ticket 29 section 8 describes.
Knobs: SpeciesData.display_scale in world/wildlife/species/*.tres (BirdMesh.params scale; not the species spans).

## First person (33)
- (33) The three jib states (under-trimmed, right, over-trimmed) can be told apart by the telltales alone; the cockpit and rig read clearly; the horizon tilt is comfortable.
Knobs: FirstPersonRig.HELM_X (eye offset to windward, line of sight past the mast), FirstPersonRig.FOV, SailRig.THROUGH_CLOTH (telltales seen through the jib).

## Wake and spray (27)
- (27) Wake length and spray visibly scale with speed and sea state; foam reads as foam in the low-poly style; no hard edges popping.

## Boat details (27)
- (27) The wheel, Windex, telltales and flag behave plausibly (they turn and stream with the rudder and the wind).

## Chart (20)
- (-) Reads like a real nautical chart: clean, continuous contour lines, readable soundings, land, reefs and depth bands clearly told apart, no clutter, island names legible.
- (22) Where wind lines are drawn over an island, the arrows visibly shorten and swirl in its lee (downwind of it) and stay long and parallel in open water.

## HUD (20)
- (-) The round depth chart sits at the bottom of the left column like the reference HUD: round, with a thin dark ring, a red N badge on the rim at north, the boat icon in the middle, and a legible depth number inside the bottom of the circle.

## Overall
- (-) The still could pass as a screenshot from a polished low-poly game; nothing looks broken, placeholder or out of style.
