# Low Poly Sailing (prototype)

A low poly sailing simulator in Godot 4.7 (GDScript). You sail a 32 ft sloop
between tropical islands, reading the wind, tacking and jibing by hand,
deciding when to fly the jib and when to reef the main. Primary target is
Steam Deck; development happens on Mac.

Long-term goal: good enough to cover the skills of the ASA Basic Coastal
Cruising course (ASA 103), minus docking. Later the game should also support
other sailing areas, such as the San Juan Islands, alongside the tropics.

## Run it

1. Install Godot 4.7 (standard build, not .NET).
2. Open `project.godot` in the editor and press Play (F5).

## Controls

| Action | Keyboard | Steam Deck |
|---|---|---|
| Helm (tiller) | A / D or arrows | Left stick |
| Trim / ease main sheet | W / S | R2 / R1 |
| Trim / ease jib sheet | E / Q | L2 / L1 |
| Furl / unfurl jib | J | Y |
| Tie in / shake out reef | R / F | X / B |
| Auto mode on / off | P | Click left stick |
| Engine on / off | M | A |
| Throttle (full astern ... full ahead) | Up / Down arrows | D-pad up / down |
| Drop / raise anchor | N | D-pad left |
| Orbit and tilt camera | Right mouse drag | Right stick |
| Reset camera to default | C or middle click | Click right stick |
| Zoom | - / = / wheel | Right stick up/down (moves along an arc) |
| Boat-up (default) / north-up camera | Tab | View |
| Wind speed (testing) | [ / ] | |
| Wind direction (testing) | , / . | |
| Weather (Auto, Sunny ... Hurricane) | K | Menu > Weather |
| Time of day (skip to sunrise, morning, noon, sunset, night) | T | Menu > Time of day |
| Pause menu (time speed x1-x8, weather, time of day, auto mode, controls) | Esc | Menu |
| Controls overlay | H | Menu > Controls |

## How the sailing works

- **Wind** (`scripts/wind.gd`): a base direction and speed with slow shifts,
  quick oscillations and gusts. The sea state builds and turns slowly with it.
- **Weather and time of day** (`scripts/weather.gd`): sunny, partly cloudy,
  cloudy, rain, stormy and hurricane, each with its own sky, low poly clouds,
  fog, rain and (stormy, hurricane) lightning. Changing the weather ramps the
  wind over 90 s (11, 13, 15, 18, 32 and 75 kn) and the sea builds with it.
  Auto weather wanders between sunny and stormy every 5 to 12 minutes;
  hurricanes only come from the menu. A day lasts 24 minutes at x1 (one game
  hour a minute), sunrise 06:00, sunset 18:00, with a moon and stars at night.
- **Sky** (`shaders/sky.gdshader`): custom sky with a hot band and pink and
  violet wash at sunrise and sunset, a cloud layer lit gold and rose from below,
  sun, moon and stars.
- **Birds** (`scripts/birds.gd`): low poly gulls and boobies circle each island
  and a few follow the boat. They roost at night and stay ashore in storms.
- **Waves** (`scripts/waves.gd`, `shaders/ocean.gdshader`): four Gerstner waves
  shared by the renderer and the physics, so the hull rides the waves you see.
- **Sails** (`scripts/boat.gd`): apparent wind drives each sail. The boom sits
  to leeward, no further out than the sheet allows. Lift and drag come from the
  angle of attack, so a sail luffs if eased too far and stalls if sheeted too
  hard. The HUD tells you which.
- **Hull**: friction plus wave-making drag that walls off near hull speed
  (about 7 kn), a keel that resists leeway with induced drag, and a rudder that
  only steers with water flowing past it (it reverses going astern).
- **Heel**: sail side force against a righting moment. Too much heel costs
  speed and adds weather helm. Reef or ease to stay on your feet. Past about
  57 degrees you get knocked down.
- **Auto mode** (P or click the left stick): a crew sails the boat for you so
  you can test wind, water and gameplay. Steer to set the course you want to
  make good; it trims both sheets to about 15 degrees angle of attack, tacks
  every 90 s when the course is upwind, jibes downwind rather than running
  dead, reefs at 17 and 23 kn (or when heeling hard), furls the jib above
  28 kn, raises the anchor and motors out of irons. Press again for manual.
- **Motor**: about 6 kn flat out. Propeller wash over the rudder lets you
  steer at low speed; going astern the stern kicks to port (prop walk).
- **Anchor**: drop it below 2 kn. It pays out to 5:1 scope and sets after a
  few seconds; near islands the water is 7 m deep, offshore 45 m (too deep to
  hold well). Too much wind for the scope and it drags. Raising it pulls the
  boat up to the anchor.
- **Leaving port**: start the engine, back out with the throttle astern, steer
  clear, go ahead, then unfurl the jib and sail.
- **Tacking and jibing**: turn through the wind with enough speed or end up
  in irons. Jibe with the main eased and the boom slams across (crash jibe).
  Sheet in first for a controlled jibe.

## Plan

Water: start simple now, swap later. The prototype uses custom Gerstner waves
(same math in `scripts/waves.gd` and `shaders/ocean.gdshader`). Everything
else asks about the water only through `waves.gd`: `height()`, `velocity()`,
`normal()` at a point, plus one shared sea state (`sea_dir`, `sea_scale`).
That keeps a later swap to GodotOceanWaves or Swell to one file and one
shader. Target Godot 4.7.2+ with the Forward+ renderer.

| Phase | Goal | Status |
|---|---|---|
| 1. Boat on open water | Sailing physics, wind, simple Gerstner waves behind the water interface, angled chase camera, HUD, auto mode, keyboard and gamepad | In progress (this prototype) |
| 2. Weather | Sunny to hurricane, day/night, sunrise/sunset, rain, lightning (done in prototype); next: squalls with wind shifts, nav lights at night | Started |
| 3. Islands and navigation | Island scenes (beach, dock, dock house, palms), reefs and shallows, chart view, compass | Island design started separately |
| 4. Cargo loop | Pick up and deliver goods, payment, time pressure | |
| 5. Feel and polish | Sound (wind, water, luffing), wake and spray. Wildlife: birds (P1, started), fish and dolphins (P2) | |
| 6. First person | On-deck camera, look around while helming | |
| 7. Steam Deck build | Export preset, performance pass at 1280x800, Deck controller layout | |
| 8. ASA 103 skills (long term) | Cover ASA Basic Coastal Cruising except docking: sail trim, tacking and jibing, reefing and heavy weather, heaving to, crew overboard recovery, anchoring, engine handling, rules of the road and navigation lights, aids to navigation, chart plotting, tides and currents, reading the weather | Goal |
| 9. Other locations (later) | Sailing areas as data: islands and depths, latitude (sun path, day length), climate and weather mix, water colour. First extra area: San Juan Islands (cool water, fog, tidal currents, no hurricanes) | Goal |
| 10. Ocean upgrade (later) | Swap in GodotOceanWaves or Swell behind `waves.gd`: FFT ocean, storm visuals, GPU height readback for buoyancy | Deferred so water never blocks the game |

## Layout

```
project.godot
scenes/main.tscn        # entry scene, everything built in scripts/main.gd
scripts/main.gd         # world: ocean, islands, wind, weather, boat, camera, HUD
scripts/boat.gd         # sailboat physics, controls and visuals
scripts/wind.gd         # true wind model
scripts/weather.gd      # weather, sky, clouds, rain, day/night
scripts/birds.gd        # seabirds
shaders/sky.gdshader    # sunsets, clouds, stars
scripts/waves.gd        # water interface (height, velocity, normal, sea state); Gerstner for now
scripts/camera_rig.gd   # angled chase camera, orbit and reset
scripts/hud.gd          # instruments and wind rose
scripts/input_setup.gd  # keyboard and gamepad bindings
scripts/mesh_util.gd    # flat shaded low poly mesh helpers
shaders/ocean.gdshader  # faceted ocean
```
