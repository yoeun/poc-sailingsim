# 70 Fix: camera shake on grounding

Milestone: M3 Islands and navigation (bug fix) · Status: see README

## 1. Goal

Ticket 09's spec says the camera "shakes briefly on a crash jibe or a grounding", and `Events.camera_shake` is documented as "crash jibe, grounding: 0.3 s, 0.15 m". The crash jibe emits it (`boat/boat_controls.gd`), but grounding (ticket 19, `boat/grounding.gd`) only emits `Events.grounded(severity)` and never shakes the camera. Ticket 19 handed it to 26 (Audio), but ticket 26 does not mention it. Add it here.

## 2. Depends on

- 09 (CameraRig, `Events.camera_shake`), 19 (Grounding, `Events.grounded`). Both done.

## 3. Files

- `boat/grounding.gd`, `boat/grounding_config.gd`, `data/grounding_config.tres`
- `tests/test_grounding.gd` (extend)
- `plans/issues/19-grounding.md` (fix the out-of-scope line that sends shake to 26)

## 4. Interfaces

New `GroundingConfig` exports (values in `data/grounding_config.tres`):

```gdscript
@export var shake_seconds: float = 0.3        # spec: 0.3 s
@export var shake_amplitude_m: float = 0.15   # spec: 0.15 m, at severity 1
@export var shake_min_severity: float = 0.1   # gentler touches don't shake
@export var shake_cooldown_s: float = 0.5     # one shake per impact, not per bounce
```

## 5. Behaviour

- Wherever `Grounding` emits `Events.grounded(severity)` for an impact, also emit `Events.camera_shake.emit(cfg.shake_seconds, cfg.shake_amplitude_m * lerpf(0.4, 1.0, severity))` when `severity >= cfg.shake_min_severity` and at least `shake_cooldown_s` of sim time has passed since the last grounding shake. Use sim time (Clock / the sim step), never `Time`.
- Sitting aground, grinding or being pushed along the bottom does not shake again; only a new impact does.
- Reduced shake is already handled by CameraRig (`accessibility/reduced_shake`); don't scale it here.
- Headless runs (no CameraRig) are unaffected: the signal just has no listener.

## 6. Steps

1. Config knobs and .tres values. 2. Emit in `grounding.gd`. 3. Fix the line in 19-grounding.md §9 to say shake is done in 70. 4. Tests.

## 7. Tests

In `tests/test_grounding.gd` (watch `Events.camera_shake`):
- A coral impact at 3 m/s emits exactly one `camera_shake` with seconds 0.3 and amplitude 0.15.
- A sand touch with severity below 0.1 emits none.
- A bounce that re-contacts within 0.5 s emits no second shake; a new impact after 0.5 s does.
- A boat held aground for 10 s emits no further shakes after the first.

## 8. Quality gates

None. Check by eye: in the tropical region, sail into Turtle Reef; the camera jolts once on impact.

## 9. Out of scope

- Grounding sounds (26). Shake tuning beyond these knobs.

## 10. Done when

- [ ] Tests pass; grounding shakes the camera once per impact.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#70 Fix camera shake on grounding".
