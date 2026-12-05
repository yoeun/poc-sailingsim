# 09 Chase camera

Milestone: M1 Core sailing · Status: see README

## 1. Goal

An angled chase camera that shows the boat with the horizon in view, boat-up by default (it swings round to stay behind the bow) with a north-up option. The right stick orbits and moves the camera along an arc from low and close to high and far; clicking the stick resets it. It never dips below the water and shakes briefly on a crash jibe or a grounding.

## 2. Depends on

- 01: project, `Settings` (camera sensitivity and invert), `Events`.
- Uses the boat if present (04): `target` is any Node3D with a `heading` property (radians, compass). If 04 isn't done yet, follow a dummy Node3D at the origin with heading 0.
- Input actions come from ticket 10. If 10 is not done yet, create the camera actions temporarily in `_ready()` with `InputMap.add_action` guarded by `has_action` (ticket 10 then owns them).

## 3. Files

- `boat/camera_rig.gd` (class `CameraRig`, Node3D with a child `Camera3D`), `boat/camera_rig.tscn`
- `world/world.tscn` (replace ticket 02's temporary camera; set `Ocean.follow_target` to the rig's look point)
- `tests/test_camera_rig.gd`

You may read `poc/scripts/camera_rig.gd`; the values below are the same.

## 4. Interfaces

```gdscript
class_name CameraRig extends Node3D
enum ViewMode { BOAT_UP, NORTH_UP }     # FIRST_PERSON is added by ticket 33
const DEFAULT_PITCH := 0.30             # rad above the horizon (17°, horizon in the top third)
const DEFAULT_DISTANCE := 32.0
const MIN_PITCH := 0.08
const MAX_PITCH := 1.48
const MIN_DISTANCE := 12.0
const MAX_DISTANCE := 250.0
const ORBIT_SPEED := 2.2                # rad/s at full stick
const TILT_SPEED := 1.2                 # rad/s of pitch at full stick
signal view_mode_changed(mode: ViewMode)
var target: Node3D
var view_mode: ViewMode = ViewMode.BOAT_UP
var yaw_offset: float = 0.0
var pitch: float = DEFAULT_PITCH
var zoom_scale: float = 1.0             # mouse wheel / extra zoom, 0.4–3.0
var camera: Camera3D
func reset_view() -> void
func cycle_view() -> void               # tap View / Tab
func look_point() -> Vector3            # the point the camera looks at (boat position, y = 0)
func shake(seconds: float, amplitude_m: float) -> void
```

## 5. Behaviour

- **Camera:** `Camera3D` fov 55°, near 0.2 m, far 4,000 m, current.
- **Orbit:** right stick X changes `yaw_offset` at 2.2 rad/s × stick × sensitivity (Settings `camera/sensitivity`, 0.5–2.0, default 1.0; `camera/invert_x` flips). Right stick Y changes `pitch` at 1.2 rad/s (`camera/invert_y` flips), clamped 0.08–1.48. Keyboard/mouse: right mouse drag (x × 0.005 rad/px to yaw, y × 0.004 rad/px to pitch), mouse wheel zoom ×0.9 / ×1.1 per notch.
- **Arc:** distance follows pitch so low views are close and high views far: `t = (pitch − 0.08) / 1.40`, `distance = clamp(lerp(14, 120, t) × zoom_scale, 12, 250)`. Default pitch 0.30 gives about 31 m.
- **Placement:** the rig sits at the target's x, z (y = 0), following with `1 − exp(−6 dt)` smoothing. Rig yaw = `want + yaw_offset` where `want = −target.heading` in BOAT_UP (smoothed with `lerp_angle` at `1 − exp(−dt / 1.5)`, a 1.5 s lag) and `0` in NORTH_UP (looking north). The camera sits behind and above: local position `(0, sin(pitch) × distance, cos(pitch) × distance)`, looking at the rig + (0, 3, 0). On the first frame snap without smoothing.
- **Never below water:** after placing, if the camera's y is below `Waves.height(camera x, z) + 1.5`, raise it to that.
- **Reset (R3, keyboard C):** `yaw_offset → 0`, `pitch → 0.30`, `zoom_scale → 1` over 0.4 s (ease out), so it is back within 0.5 s.
- **View (tap, keyboard Tab):** cycles BOAT_UP → NORTH_UP → BOAT_UP (ticket 33 inserts first person after north-up). Holding View 0.4 s opens the chart instead (ticket 21); the router (ticket 10) only sends the tap here.
- **Shake:** `Events.camera_shake(seconds, amplitude)` (crash jibe, grounding: 0.3 s, 0.15 m) adds a random offset of that amplitude to the camera position, re-rolled every 0.03 s, fading linearly to 0. Scaled by 0.3 when Settings `accessibility/reduced_shake` is true.
- **Ocean follow:** `Ocean.follow_target` is a child Node3D of the rig at the look point, so the near grid is centred where the player looks.

## 6. Steps

1. `CameraRig` scene and script; wire to `world.tscn` and the boat (`target`).
2. Inputs (via ticket 10's actions or the temporary fallback).
3. Shake, water clamp, reset easing.
4. Tests.

## 7. Tests (`tests/test_camera_rig.gd`)

Use a dummy target Node3D with a `heading` property; call `_process` manually with dt 1/60.

- **Reset** (spec): orbit 2 rad and pitch 1.2, then `reset_view()`: within 0.5 s yaw_offset < 0.01 and pitch within 0.01 of 0.30.
- **North-up** (spec): NORTH_UP while the target turns 360° over 20 s: the camera's forward vector stays within 2° of north (−Z) every frame.
- **Boat-up lag:** BOAT_UP, target turns 90° instantly: after 1.5 s the rig yaw has covered 63% ± 5% of the turn.
- **Arc:** pitch 0.08 → distance 14; pitch 1.48 → 120 (zoom 1).
- **Water clamp:** with `Waves` sea_scale 7 and pitch 0.08 the camera's y is never below water height + 1.5 over 60 s.
- **Shake:** after `shake(0.3, 0.15)`, the offset is non-zero for 0.3 s and zero after.

## 8. Quality gates

None (camera has no section 36 target of its own; the rubric renders use it).

## 9. Out of scope

- First person view: ticket 33. Chart opening on hold View: ticket 21. Settings screen: ticket 52.

## 10. Done when

- [x] All tests pass; in the game the camera orbits, arcs, resets, toggles north-up and shakes.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#09 Chase camera".
