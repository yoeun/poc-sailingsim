# 30 Boat navigation lights

Milestone: M5 Feel and wildlife · Status: see README

## 1. Goal

The boat shows the correct navigation lights from sunset to sunrise and in heavy weather, exactly as a real sailboat must, so night sailing looks right and the Learn lessons on lights (and other boats' lights, ticket 36) can rely on them: red to port, green to starboard, white astern, a white steaming light when motoring, and only an all-round white anchor light at anchor.

## 2. Depends on

- 13 (`Weather.kind`), 14 (sun elevation), 06 (`Motor.state`), 07 (anchor state), 04 (boat scene, heading), 52 (graphics preset), 60 later (battery switch: Battery Off kills the lights; read `BoatSystems.battery_on` if present, else true).

## 3. Files

- `boat/nav_lights.gd` (class `NavLights`, Node3D on the boat), `boat/nav_light.gd` (one lamp with an arc)
- `shaders/nav_light.gdshader` (emissive lamp and glow sprite, visible only inside its arc)
- `tests/test_nav_lights.gd`

## 4. Interfaces

```gdscript
class_name NavLights extends Node3D
enum Mode { OFF, SAILING, MOTORING, ANCHORED }
var mode: Mode
func lights_on() -> bool                       # night or heavy weather, and battery on
func visible_from(dir_from_boat: Vector3) -> Array[StringName]   # which lamps an observer in that direction sees: &"port", &"starboard", &"stern", &"steaming", &"anchor"
```

## 5. Behaviour

- **When on** (spec section 23): from sunset to sunrise (sun elevation below 0°) and whenever the weather is Stormy or Hurricane; off otherwise and when the battery is off (60).
- **Lights and arcs** (COLREGs for a sailboat under 20 m):
  - Sidelights at the bow pulpit, 0.9 m above deck: red port and green starboard, each 112.5° from dead ahead to 22.5° abaft the beam on its side.
  - Stern light at the stern pulpit: white, 135° centred astern (67.5° each side of dead astern).
  - Steaming (masthead) light on the front of the mast at 7 m: white, 225° forward (dead ahead to 22.5° abaft the beam both sides), only while the engine is running (Motoring).
  - Anchor light at the masthead: white, all-round 360°, only while anchored (anchor SET or dropping/raising with rode out) or moored; then sidelights, stern and steaming lights are off (spec M12).
  - Mode: ANCHORED if anchored or moored; else MOTORING if the engine runs; else SAILING (sidelights + stern only).
- **Rendering:** each lamp is a small emissive mesh plus a camera-facing glow sprite; `nav_light.gdshader` shows the glow only when the camera direction from the lamp is inside the arc, with a 2° soft edge. Real `OmniLight3D` (range 6 m, energy 0.6, matching colour) only on the High preset. The glow keeps at least 3 px on screen up to 2 nm and fades beyond (visibility range of a small boat's lights).
- **Colours:** red #ff2a1a, green #2aff4a, white #fff4d6.
- **Docked:** all off (shore power, not modelled).

## 6. Steps

1. Lamps, arcs and shader. 2. Mode logic and on/off rules. 3. Tests; quality still.

## 7. Tests

`tests/test_nav_lights.gd` (spec acceptance: from astern at night only the white stern light shows, from ahead both sidelights):
- At 21:00, sailing, heading north: observer due south (astern) sees only `stern`; due north (ahead) sees `port` and `starboard`; due west (to port, abeam) sees `port` only; 30° abaft the port beam sees `stern`?? → no: 30° abaft the beam is outside the sidelight (ends 22.5° abaft) and outside the stern light (starts 67.5° from astern = 22.5° abaft the beam), so it sees `stern` only (stern arc begins exactly where the sidelight ends: check 23° abaft → `stern`, 22° abaft → `port`).
- Motoring adds `steaming` for observers ahead and abeam, not astern.
- Anchored: only `anchor`, from every direction.
- At 12:00 Sunny: none; at 12:00 Stormy: on.

## 8. Quality gates

Render scenario `nav_lights` (new): night stills of the boat from ahead, from each beam and from astern (chase camera at 40 m, pitch 0.1), motoring from ahead, and anchored. Rubric "Boat details" (the right colours show from each side; lamps are small and crisp, not blobs) and "Overall".

## 9. Out of scope

- Other boats' lights: 36. Spreader/deck lights and cabin lights: not in v1. Battery switch: 60.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#30 Boat navigation lights".

## Notes (build)

- The anchor light moved from AnchorVisual (ticket 07, on below -6 deg sun) into NavLights; the anchor ball by day stays in AnchorVisual.
- NavLights also builds simple bow and stern pulpit rails, the lamps' mounts on the ticket 79 hull.
- The glow sprites of the sidelights (1.2 m) and the steaming light (2.5 m) are drawn toward the camera so the jib's foot and the furled jib on the forestay do not hide them; the arc cut-off starts 1 deg outside each arc and spans 2 deg (COLREGs Annex I allows 1-3 deg).
- Quality scenario `nav_lights` runs under a clear (sunny) night sky: with partly cloudy cloud edges the horizon image check picks a cloud edge instead of the horizon. No baseline yet: the first `tools/quality.sh nav_lights --accept` is Yoeun's.
- `moored` is a plain flag for tickets 23/58; docking listens to Events.docked / cast_off.
