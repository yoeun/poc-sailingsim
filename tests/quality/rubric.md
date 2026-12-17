# Quality rubric

The judge scores each `##` line 1-5 (3 acceptable, 4 good, 5 matches the reference). A scenario
is scored on the lines named in its `rubric` list, or, when it has none, on every line whose
heading carries one of its `issues` (`## Ice (#18)`, GitHub issue numbers); Overall is scored
everywhere. Each bullet is a sub-clause sent to the judge only once the issue in its brackets is
done, e.g. `- (#18) text` (`(-)` always counts: the work it describes is finished). A bare number
such as `(18)` is an error: tools/quality/judge.py refuses it. Yoeun's corrections become new
bullets here or tighter targets in quality_targets.tres. `Knobs:` lines list the tuning knobs to
try when the line fails (the judge never sees them).

## Water
- (-) The waves read as one coherent sea moving with the wind, not a repeating pattern; no visible tiling within 200 m.
- (-) The hull sits in the water: no floating above it, no clipping deeper than the waterline.
- (-) Spray and wake follow the hull.
- (-) Where an island is in view, the shoreline meets the water cleanly.
- (#118) Big seas: long ocean waves roll under the wind waves in their right size for the weather, the largest tower over the boat, and the harbour stays calm; no line or crack where the coarser sea meshes begin.
- (-) Where shallow water is in view, its colours read as sand and reef, the sea floor shows through it and the lagoon is calm.
Knobs: WaterConfig amp_scale (0.4-1.2), wavelength_scale (0.6-1.2), wind_exponent (1.5-2.0).

## Wind
- (-) The sea's ripples and whitecaps and the flag agree with the wind direction and strength.
- (-) Gusts are visible as darker cat's-paws before they hit.

## Boat motion
- (-) Heel, pitch and roll look weighty, not twitchy or floaty; the boat slows visibly in a tack; no jitter on the mast tip at rest.

## Sails
- (-) The sails are on the leeward side, shaped by trim, swing across smoothly in a tack or jibe, flog when luffing, and look smaller after each reef.

## Weather
- (-) Each kind is recognisable from one still (sunny, partly cloudy, cloudy, rain, stormy, hurricane).
- (-) Rain streaks and lightning read as weather, not noise.
- (-) A squall is visible as a dark cell before it arrives.
- (-) Learn's fog reads as thick and grey: near marks clear, far shapes gone, no horizon or sky colour showing through, no banding in the fog or on the sea.

## Sky
- (-) Sunsets and sunrises are vivid (warm horizon gradient, lit cloud undersides); night shows stars and moonlight and the boat is still readable.
- (-) No banding in the sky gradient.

## Wildlife
- (-) Birds look like gulls and boobies in the low-poly style, flap and glide naturally, bank in turns, and never pop in or out within 300 m.
- (-) Birds read clearly from the chase camera (drawn larger than life for that, a clear silhouette against sky and water); within 2 km of land, 3 gulls follow over the stern in the chase view.
- (-) Each marine species in view is recognisable in the low-poly style (reef fish schools, manta rays, dolphins, a humpback's back and blow); swimming, leaping and blowing look natural; animals under water show through clear shallow water.
- (#27) Seals, orcas and humpbacks read as real animals at their encounter distances: a seal's round head and muzzle in the water, a hauled-out seal's raised head, plump body and spotted grey coat with a pale belly on the rock, an orca's black body with white eye patch, belly and flank and grey saddle behind a tall dorsal fin, a humpback's dark back, small dorsal hump, long white flippers and flukes. Whales roll through a surfacing arc. A blow is a bushy white column (small and short for an orca) that drifts downwind and hangs as mist, visible against both sky and water, not a round or blue blob.
- (#17) On a leg, the bait ball reads as a feeding frenzy: seabirds circling and plunging into one patch of churned, splashing water, dolphins (in the north, seals) breaking the surface around it. Perched birds sit on a buoy with folded wings. A seal lies hauled out on the weather buoy. A whale is seen at a respectful distance.
Knobs: SpeciesData.display_scale in world/wildlife/species/*.tres (BirdMesh.params scale; not the species spans). Marine life (#61): display_scale in data/species/*.tres (fish drawn 7x), BowRide BREATHE_*, WhaleCycle SURFACE_Y_M, MarineFx BLOW_* and SPLASH_*. All sea animals (#115): the models, colours and pattern textures are approved (assets/wildlife/, made in tools/wildlife/; do not redesign them), MarineMesh LOD_SWITCH_M; display_scale (seals and orcas 1.2-1.3, humpback 1.0); RockyFirBuilder SEAL_SCALE, SEAL_Y, SEAL_LIFT_M; SurfaceBreathe SEAL_PITCH, SEAL_BOB_M; WhaleCycle ARC and FLUKE_POSE; MarineFx BLOW_SHAPES, BLOW_EMISSION, BLOW_SHADE. #17: data/encounter_config.tres (rings, flock sizes and lives, bait_ball_* splash rate and counts, bait_plunge_every_s, plunge_every_s), BirdFlocks PLUNGE_* and the folded-wing shape in shaders/bird_flap.gdshader.

## First person
- (-) The helm view (only the helm stills): it reads as standing at the helm of a boat, a good view to sail from. The top of the wheel (or the tiller) and the cockpit (coamings, winches, seats) show along the bottom of the frame, not cut off at the edge; the deck and coachroof show their shape and a non-skid texture in the sun, not a flat blown-out white; the bow and the jib's luff are in view past the mast, the mainsail takes no more than about a third of the frame; the horizon is in the upper half and its tilt shows the heel without being uncomfortable.
Knobs: the boat type's helm_x and helm_eye_behind_m (data/boats/*.tres; eye offset to windward and aft of the pedestal), FirstPersonRig EYE_HEIGHT, AHEAD_PITCH, FOV; HullMesh.DECK and shaders/deck.gdshader (deck tone, non-skid); CockpitDetail and Wheel (what the cockpit shows).

## Telltale view
- (-) The telltale view (only the telltale stills): the three jib states (under-trimmed, right, over-trimmed) can be told apart by the telltales alone; the telltales read clearly against the cloth; the faded mainsail and mast do not confuse the picture.
Knobs: the boat type's telltale_eye_out_m and telltale_eye_aft_m, FirstPersonRig TELLTALE_LOOK_UP, TELLTALE_FOV, RIG_OPACITY; SailRig.THROUGH_CLOTH, CLOSE_TELLTALE_LEN, CLOSE_TELLTALE_W and the stalled and lifted telltale poses in _jib; shaders/sail_close.gdshader cloth_tone, seam_dark, tape_dark.

## Wake and spray
- (-) Wake length and spray visibly scale with speed and sea state; foam reads as foam in the low-poly style; no hard edges popping.

## Boat details
- (-) The wheel, Windex, telltales and flag behave plausibly (they turn and stream with the rudder and the wind).
- (-) At night the navigation lights show the right colours from each side (red to port, green to starboard, white astern, a white steaming light on the mast when motoring, only the white masthead light at anchor); the lamps are small and crisp, not blobs.
- (-) The crew-overboard dummy reads at distance as an orange horseshoe life ring tied to a dan buoy (an orange float, a tall pole, a small orange flag streaming downwind), floating low in the water, not a floating box or a blob; at night its strobe on the pole top is a small, crisp white point in a flash and dark between flashes.
- (-) In heavy weather the storm jib and a double-reefed main read clearly. The storm jib is the roller-furling genoa rolled to a quarter: a narrow white sliver along the forestay (a furled genoa keeps its full luff height; only its foot and area shrink) beside the navy UV strip of the rolled sail; the double-reefed main has its head well below the masthead and the reef bundle tied along the boom.
- (-) The livery reads as set: the hull colour, a boot stripe at the waterline, a sheer stripe under the deck edge and a thin cove line below it, the sail cloth colour; colours look right in the light of the still (daylight, golden hour) without glowing. The boat's name on the transom is crisp, legible, reads left to right and sits flat on the transom.

## Boats
- (-) The AI boats look like their types in the low-poly style (a sloop with its sails set to leeward or furled under power, a motorboat, a small cargo ship), sit in the water at a believable size and move believably (bow first, sensible speeds, turning in arcs, no sliding sideways); at night their navigation lights are correct for their type and the side they are seen from (sidelights red to port and green to starboard, a white stern light, white masthead or steaming lights on power-driven vessels, the ship's aft masthead light higher than the forward one).
- (#17) A crossing boat passes ahead at a clear, safe distance.
- (#11) The Northern Sound's ferry reads as a small car and passenger ferry (a dark hull, a white house and wheelhouse forward, an open car deck aft with parked cars) and the fishing boats as small trollers, gillnetters or a trawler (a cabin forward, a mast with trolling poles and a net drum, or a gantry aft); a boat at work by day has two black cones, points together, up its mast. At night a boat engaged in fishing shows an all-round red light over an all-round white one (green over white for a trawler), clearly separate, with sidelights and a stern light and no white masthead light.
Knobs: AiLights lamp positions, AiBoatMeshes sail trim, TrafficConfig harbour_kn and turn rates. #11: AiBoatMeshes ferry_mesh, fishing_mesh and fishing_day_shape, FISH_TOP_LAMP_Y and FISH_WHITE_LAMP_Y, AiLights._build_work_boat. #17: EncounterConfig boat_spawn_m, boat_angle_deg, boat_miss_m.

## Chart
- (-) Reads like a real nautical chart: clean, continuous contour lines, readable soundings, land, reefs and depth bands clearly told apart, no clutter, island names legible.
- (-) Where wind lines are drawn over an island, the streaks visibly shorten and swirl in its lee (downwind of it) and stay long and parallel in open water.
- (#120) Wind streaks show clear bends, strong and light areas and swirls behind the high island, and soundings, labels and the course stay readable
- (-) Plotted work (lines of position, course lines, fixes, the dashed DR track with its time ticks) reads like a navigator's pencil on a paper chart: thin dark grey lines, small readable labels along the lines, a clear fix symbol, nothing hiding the chart beneath; the tool panel is readable and clear of the other panels.

## HUD
- (-) Learn lesson card stills (only those): the card top left under the mode chip is readable at a glance (lesson id and title, the timer, the checklist with a green tick for a done step and an empty box for the active one, later steps greyed), sits in the HUD's style, and does not cover the boat's bow or the jib and its telltales in the first-person view.
- (-) Learn command wheel stills (only those): the wheel is centred on the screen, its wedge labels (and on the horn page the bar and dot patterns) are readable at 1280 x 800, the highlighted wedge is gold with dark text and the centre names it, and the boat's bow and the jib are still visible around the ring.
- (-) When the docking banner or the trade modal is in view: the banner sits top centre under the compass where the objective pill goes, with readable button chips; the trade modal (760 px) is centred and clears both HUD columns.
- (#9) Boatyard stills (only those): the trade modal's Boatyard tab has a turntable preview of a boat (hull, mast and sails readable, on a transparent background), its name, price and particulars; the Boats, Repaint and Rename mode buttons read as a toggle; boat rows and repaint rows show the price, a colour swatch and the colour's name legibly; the focused row is clear; nothing is clipped or overlapping.
- (-) The round depth chart sits at the bottom of the left column like the reference HUD: round, with a thin dark ring, a red N badge on the rim at north, the boat icon in the middle, and a legible depth number inside the bottom of the circle.

## Docking
- (-) The docking glide looks smooth and boat-like (a steady motoring approach that slows onto the berth, no pops, jumps or spins); once docked the fenders hang on the berth side and the bow and stern lines run to the dock; the dock zone ring reads clearly on the water as a dashed gold circle with white floats (green while docking), and the marina gate is a dashed line across the breakwater gap.
Knobs: data/docking_config.tres (glide_kn, slow_m, slow_kn, yaw_max_deg_s, ring_width_m, ring_dashes, path_width_m), BoatProps FENDER_* and LINE_W, shaders/dock_ring.gdshader edge softness.

## Boat and props
- (-) Learn manual docking stills: the fenders hang between the hull and the dock or finger pier on the berth side, the bow and stern lines run from the boat's cleats to the dock edge, a mooring pennant runs from the bow to its ball; nothing floats in the air or sinks into the dock or the hull.
- (-) Emergencies: a dismasted boat shows a bare deck with a short broken mast stump (no mast, boom, sails, rigging or flag, nothing floating where the mast was); an engine fire shows grey smoke pouring from the companionway and rising, denser at its source, clearly attached to the boat.
Knobs: BoatProps FENDER_X, FENDER_Y, HULL_SIDE_M, LINE_W; ManualDocking FENDER_GAP_M; MooringPennant BALL_Y and LINE_W. #86: RigVisuals STUMP_M, STUMP_R, SPLINTER, FALL_DEG; FireSmoke THIN, THICK, SCALE_*, SPEED_*, amount and lifetime.

## Islands
- (-) A tropical atoll reads as an atoll: a ring of reef with white surf on its ocean side, a calm clear lagoon with coral showing through, sandy motus with palms and a deep pass; the marina town is busy and town-like (breakwater, pontoons full of boats, a freighter at the quay, colourful townhouses climbing from the waterfront, a church tower), in the approved PoC low-poly style.
- (-) Cold-water islands read as a rocky, fir-covered archipelago in the low-poly style (granite shores, pebble beaches, dark firs, golden meadows); the fjord reads as steep forested walls under snowy ridges with a glacier tongue ending in a blue-white ice cliff at the water, small ice floating off it.
Knobs: RockyFirBuilder colours and FIR_* numbers, RockyFirShape ELONGATION and noise amplitudes, FjordShape ICE_CLIFF_M, SNOWLINE_M, TREELINE_M, IceConfig (the brash near the face: max_brash, brash_diam_m, face_spawn_m). #91: AtollBuilder PALMS_PER_KM, CORALS_PER_KM, SURF_W, SURF_LIVE, surf_band.gdshader pulse_amp; MarinaBuilder colours, ROWS, MAX_HOUSES.

## Ice (#18)
- (#18) Glacier ice reads as ice: bergy bits as white-and-blue blocky chunks from car to house size, standing clear of the water and easy to see by day; growlers as small, low white lumps nearly awash, washed over by the waves and hard to pick out in chop, at night or in fog; brash ice in the water near the glacier face. The ice bobs and leans with the waves and never floats above or sinks through the water. On the chart the ice field is a pale shaded zone with a clear edge line, denser near the glacier.
Knobs: `IceConfig` sizes, freeboards and `cull_m`; the `IceMeshes` colours and variants; the `ChartStyle` ice colours.

## Marks
- (-) Navigation marks are the right shapes and colours (red cone-topped nuns, green flat-topped cans, red-and-white safe-water pillar with a red ball, a white lighthouse with a red band and lantern, white mooring balls, yellow practice marks); red right returning is visible (entering a pass or harbour from sea the red marks are on the right); at night the lights flash as small, crisp, readable points at distance, without blooming into blobs.
- (#17) The weather buoy reads as a yellow special-mark buoy (a discus with a yellow X topmark and instruments). Trap and crab-pot floats read as small floats in a line. At night the weather buoy shows a small yellow flashing light.
Knobs: data/marks_config.tres (min_px, energy, buoy_glow_m, lighthouse_glow_m, ranges), Mark LAMP_Y. #17: Mark _weather_buoy, _trap_float, _crab_pot (sizes, colours), DISCUS_DECK_Y.

## Sky and light
- (-) A northern region's sky and light read cooler and greyer than the tropics (a paler, greyer blue, grey haze toward the horizon), while a clear day still looks like a clear day.
Knobs: RegionData.sky_palette "grey" (0.2-0.45), water_palette colours.

## Menus
- (-) Learn results stills (only those): the result ('Passed' green or 'Not yet' amber), the reason, the step ticks and the buttons with their glyphs are legible with a clear hierarchy; the card is centred and nothing is clipped; behind it the replay reads as a top-down view of the boat. The left-column composition clause below is for the main menu, not this card.
- (-) Quiz card stills (only those): the header and progress bar, the stem, the picture and the four options are legible with a clear hierarchy; the focused option is clear; after an answer the chosen option reads green (right) or red (wrong) with the right one green and the explanation legible under the options; the card is centred and nothing is clipped. Boat part picture: the named part glows gold and is clearly the subject. The left-column composition clause below is for the main menu, not this card.
- (-) Knots sheet still (only that one): each of the 8 knots looks different and reads as rope (tan rope with a dark outline and lay lines, real over-and-under crossings); line art is clean.
- (-) Readable at 1280 x 800: the title, every item and every line of text are legible over the moving scene; the focused item is clearly marked (a gold bar on its left); greyed items read as unavailable; the composition is calm (the menu on the left, the scene open on the right, nothing crowded or overlapping); the background looks like the game at its best (warm low light, the boat under sail near an island).
- (-) Settings screen stills (only those): the tabs, row names, values, glyphs and the hint line are legible; the open tab and the focused row (gold bar, description under it) are clearly marked; at 150% text nothing is clipped, cut off or overlapping (the panel scrolls for rows below it). The left-column composition clause above is for the main menu, not this panel.
- (-) Save slot and loading screen stills (only those): slot rows legible with their thumbnail, day and time, money, place and date; empty and greyed slots read as such; the loading screen's region name, tip, bar and step label legible over the darkened scene.
- (-) Logbook screen stills (only those): the header's title and 'N of 15 skills', every row's tick box, name, description, date earned and Learn line are legible; earned rows (gold tick, gold date) and greyed 'Coming later' rows read as such at a glance; the focused row is clear; nothing is clipped or overlapping (the list scrolls). The left-column composition clause above is for the main menu, not this panel.
- (-) Forecast board stills (only those): every block's time range, icon, weather name, wind word and arrow, speed range and gusts legible at a glance; the icons read as their weather (sun, sun and cloud, cloud, rain, storm, hurricane); "squalls likely" and the red hurricane line stand out; the board fits its panel (the 760 px trade modal, or the chart's right side) with nothing clipped or overlapping. The left-column composition clause above is for the main menu, not this board.
Knobs: ui/menus/menu_theme.tres (MainMenuItem, MainTitle, MenuPanel), main_menu.tscn Shade gradient and positions, MenuBackground ORBIT_* and START_H. Settings screen (52): SettingsTab, SettingsRowName, SettingsRowValue in menu_theme.tres; SettingsScreen PANEL_MAX and SettingsRows VALUE_MIN_W. Slots and loading (53): SaveLoadScreen THUMB_PX, ROW_H; loading_screen.tscn Shade gradient, Region and Tip sizes. Logbook (42): LogbookScreen ROW_H, BOX_PX, RIGHT_W, GOLD and the label sizes in _make_row; logbook_screen.tscn Panel width and Scroll height. Quiz (63): QuizCard W, H, *_PX sizes and colours; PartTags camera eye/look per part, GOLD, POINT_R, LINE_R; knot drawings tools/quiz/knots.py. Forecast board (40): ForecastBoard CARD_H, ROW_H, LIST_W, *_PX sizes and colours; WeatherIcons colours and shapes.

## Overall
- (-) The still could pass as a screenshot from a polished low-poly game; nothing looks broken, placeholder or out of style.
