# 33 First-person helm view

Milestone: M7 First person · Status: see README

## 1. Goal

The player can stand at the helm and sail the way a real helmsman does: eyes fixed behind the wheel on the windward side, head turned with the right stick, the horizon tilting with the heel, and the jib's telltales and the Windex readable at a glance. Learn lessons start in this view; in Cruise it is the third camera mode. Sails and rig get a close-up level of detail so luff curl and leech flutter show.

## 2. Depends on

- 09 (`CameraRig`, `ViewMode`, `cycle_view()`, `view_mode_changed`, `reset_view()`), 10 (right stick, R3 tap/hold 0.6 s, `FIRST_PERSON` context: right stick look, R3 actions), 04 (boat heel, pitch, `vis_*`, heading), 05 (sail meshes, AoA and luff per sail), 27 (telltales, Windex), 11 (HUD; the look indicator goes in the head-lock panel slot), 52 (first-person roll setting 0–100%, default 50%).

## 3. Files

- `camera/first_person_rig.gd` (class `FirstPersonRig`, Node3D; `CameraRig` delegates to it in FIRST_PERSON)
- `camera/camera_rig.gd` (add `ViewMode.FIRST_PERSON` and the cycle order)
- `boat/close_lod/*.gd` (close-up cockpit, wheel, pedestal instruments, sails with luff curl and leech flutter shader)
- `shaders/sail_close.gdshader`
- `ui/hud/look_indicator.tscn/.gd` (small top-down boat with a view cone and a pitch bar; in the top-right head-lock panel slot)
- `tests/test_first_person.gd`

## 4. Interfaces

```gdscript
class_name FirstPersonRig extends Node3D
const EYE_HEIGHT := 1.65            # above the cockpit sole
const YAW_LIMIT := deg_to_rad(160)
const PITCH_MIN := deg_to_rad(-45)
const PITCH_MAX := deg_to_rad(70)
var look_yaw: float                 # relative to the bow
var look_pitch: float
var side: int                       # +1 starboard helm position, −1 port
func eye_local() -> Vector3         # in boat space
func look_at_telltales() -> void    # R3 hold
func reset_look() -> void           # R3 tap
```

## 5. Behaviour

(Spec section 28 and I1; where they differ, I1 wins.)

- **View cycle** (I1): a tap on View cycles chase boat-up → chase north-up → first person → boat-up, in Cruise and Learn. Learn lessons start in first person but the player may switch.
- **Eye position:** fixed behind the wheel, 1.65 m above the cockpit sole, on the windward side when heel > 5° (port side when heeled to starboard). After a tack or jibe the eye moves across over 0.8 s (ease in-out). Side switch hysteresis: switch only after the heel has been past 5° on the new side for 0.8 s (I1). No stick input ever moves the eye position.
- **Head look:** right stick turns the head only: yaw ±160° from ahead at 180°/s full deflection, pitch −45° to +70° at 120°/s, expo curve 1.6, dead zone 0.12. The view stays where it is left. R3 tap eases back to ahead (yaw 0°, pitch +6°) over 0.25 s. R3 held 0.6 s eases to the jib's 50% telltale pair (compute the aim from the telltale's position; about +34° pitch) and returns to the previous look on release. Mouse look on the Mac: mouse delta × sensitivity while the right mouse button is held.
- **Boat motion:** the camera follows the boat's heave and pitch fully and rolls with the configured share of the heel (Settings camera `first_person_roll`, default 50%), so the horizon tilts but stays readable.
- **Look indicator:** for 2 s after any look input, the top-right panel shows a top-down boat icon with the view cone and a vertical pitch bar (HUD canvas boards FP1–FP3 style; 120 × 90 px).
- **HUD:** unchanged; the round depth chart stays.
- **Close-up LOD** (within 15 m of the camera, i.e. always in first person): cockpit (seats, coamings, winches, the wheel turning with the rudder ×3, a pedestal compass showing the heading), sails with 4× the triangles and `sail_close.gdshader`: luff curl along the front 15% of the sail when the luff factor > 0 (amplitude by luff factor), leech flutter on the back 10% when AoA > 20° or luffing, both driven by the same AoA and luff values as the HUD dials (ticket 05). Telltales (27) at 1.5× real width and 0.30 m long, red on the port side of the sail and green on starboard, readable through the jib window.
- **Learn trim bands:** in Learn the green trim bands on the HUD sail dials are hidden by default (the dials still show sheet %); Settings HUD "trim bands" applies in Cruise only (spec I16).
- **Near-clip:** camera near plane 0.05 m; the camera never clips into the boom: if the boom passes within 0.4 m of the eye, nudge the eye 0.2 m down for that moment.

## 6. Steps

1. `FirstPersonRig` eye position and side switching. 2. Head look, R3 tap/hold, mouse. 3. Roll share, look indicator. 4. Close-up LOD and sail shader. 5. Tests; quality scenario.

## 7. Tests

`tests/test_first_person.gd` (spec acceptance):
- No stick input ever moves the eye position (fuzz the right stick for 30 s: `eye_local()` changes only with tacks).
- Holding the stick hard left for 2 s ends at exactly +160° (clamped).
- R3 held: the jib's three telltale pairs all project inside a 1280 × 800 viewport (use `Camera3D.unproject_position`).
- Tack: the eye side switches and moves across in 0.8 s ± 0.05.
- Roll share 50% at 20° heel → camera roll 10°.
- View cycle order boat-up → north-up → first person → boat-up.

## 8. Quality gates

Render scenario `first_person` (new): 12 kn TWS close-hauled from the helm with the jib under-trimmed (sheet eased 15° past best), correctly trimmed, and over-trimmed (sheet 10° too tight); stills `fp_under`, `fp_right`, `fp_over` with R3 held, and `fp_ahead` (default look). Rubric "First person" (spec acceptance: the three jib states can be told apart by the telltales alone; the cockpit and rig read clearly; the horizon tilt is comfortable) — the judge is asked to classify the three unlabeled shots and must get all three right. Plus "Overall".

## 9. Out of scope

- Walking around the deck (a playable character comes in the next version). Cabin view. Learn lesson logic: 57.

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#33 First-person helm view".
