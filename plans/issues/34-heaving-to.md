# 34 Heaving to and the helm lock

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

The player can heave to like a real crew: tack without letting the jib across (L2 held, so the jib is backed), ease the main, and lock the helm to windward with D-pad right. The boat then lies quietly, drifting slowly at about 50–60° off the wind, and the HUD says "Hove to". The helm lock is also handy on its own: it holds the rudder where it is.

## 2. Depends on

- 05 (`BoatControls`: `cmd_steer`, `rudder`, `jib_side_mode`, `cmd_jib_hold_backed`, main sheet, `tacked` signal), 10 (`helm_lock` command: D-pad right, keyboard L; not routed in MARINA_APPROACH), 08 (`Autopilot.hand_tasks`), 11 (Main box status line), 04 (physics, `BoatConfig`), 57 (`SkillChecker`, `LearnProgress` — the logbook rule; see 42).

## 3. Files

- `boat/helm_lock.gd` (class `HelmLock`, RefCounted, owned by `BoatControls`)
- `boat/boat_controls.gd` (rudder target frozen while locked)
- `learn/checkers/hove_to_checker.gd` (class `HoveToChecker` extends `SkillChecker`)
- `ui/hud/main_box.gd` (status line "Hove to")
- `tests/test_heave_to.gd`

## 4. Interfaces

```gdscript
class_name HelmLock extends RefCounted
signal changed(locked: bool, angle_rad: float)
var locked: bool = false
var angle: float                      # rudder angle held, radians (+ starboard)
func toggle(current_rudder: float) -> void
func release() -> void
static func is_hove_to(controls: BoatControls, physics: BoatPhysics) -> bool
```

## 5. Behaviour

- **Helm lock** (spec section 25 and the section 12 table; D-pad right, keyboard L): toggles. Locking freezes the rudder at its current angle (the rudder target ignores the stick and keyboard while locked). Message "Helm locked at 18° to port" / "Helm unlocked" (info; angle rounded, side by sign). Unlock by D-pad right again, or by moving the stick past 0.6 for 0.3 s (so grabbing the wheel always works). Not available in a marina approach (ticket 10 doesn't route it there) or in automated sequences.
- **With auto-sail on:** locking the helm hands the helm task to the player (`hand_tasks[&"helm"] = true`, HUD "Helm: hand") so auto-sail stops steering; unlocking gives it back only through L3 twice, as for every hand task (ticket 08 rule).
- **Hove to** (`is_hove_to`): jib backed (`jib_side_mode != 0`, i.e. on the windward side), helm locked with the rudder at 10° or more to windward, and STW under 2 kn. While true, the Main box status line reads "Hove to" (spec I16).
- **Physics:** no special code: heaving to emerges from ticket 04's forces. Tuning knob if the drift test fails (spec I15): the locked rudder angle used by the test (10–25°), then `BoatConfig` keel/rudder lift scales within ±10%. Record any constant change in the ticket's commit message.
- **Logbook rule** (spec section 34.1, C7 row): hove to (as above) continuously for 2 min, by hand (auto-sail off or helm handed over) → `LearnProgress.tick_skill(&"heave_to")`. The same `HoveToChecker` is used by Learn lesson C7 (ticket 64) with its extra steps.

## 6. Steps

1. `HelmLock` and the frozen rudder target; messages. 2. Auto-sail hand-over. 3. `is_hove_to` and the HUD line. 4. `HoveToChecker`. 5. Tests and tuning.

## 7. Tests

`tests/test_heave_to.gd`:
- Lock at 18° port: 60 s of random stick input under 0.5 leaves the rudder at 18°; a stick push past 0.6 for 0.3 s unlocks.
- **Heave-to drift** (spec section 25: 1–2 kn at 50–60° TWA): 16 kn TWS, close-hauled starboard tack, main sheet 0.5, jib sheeted; tack with L2 held (`cmd_jib_hold_backed(true)`), then main sheet to 0.6 and helm locked 20° to windward: after 90 s, over the next 120 s STW stays 1.0–2.0 kn, TWA 50–60° (mean), heading within ±15°, `is_hove_to()` true, HUD line "Hove to".
- Resuming: release L2 and ease the jib past 0.5, unlock, bear away: STW over 3 kn within 60 s (the C7 resume rule).
- Auto-sail on + lock → helm becomes a hand task.
- `HoveToChecker` passes after 2 min hove to and not after 1:50.

## 8. Quality gates

Behaviour scenario `heave_to` (new, the drift test above as a scenario): targets STW 1.0–2.0 kn, TWA 50–60°, leeway drift track visible on the telemetry plot. No vision rubric.

## 9. Out of scope

- The Learn lesson C7 itself: 64. The logbook screen: 42.

## 10. Done when

- [ ] Tests and the behaviour gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#34 Heaving to and the helm lock".
