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
- **Heave-to drift** (spec section 25: 1–2 kn at 50–60° TWA): 16 kn TWS, close-hauled starboard tack, both sheets trimmed (main about 0.08; corrected in the build, see notes), jib sheeted; tack with L2 held (`cmd_jib_hold_backed(true)`), then main sheet to 0.4 (corrected from 0.6) and helm locked 25° to windward (the tuning knob, 10–25°): after 90 s, over the next 120 s STW stays 1.0–2.0 kn, TWA 50–60° (mean), heading within ±15°, `is_hove_to()` true, HUD line "Hove to".
- Resuming: release L2 and ease the jib past 0.5, unlock, bear away: STW over 3 kn within 60 s (the C7 resume rule).
- Auto-sail on + lock → helm becomes a hand task.
- `HoveToChecker` passes after 2 min hove to and not after 1:50.

## 8. Quality gates

Behaviour scenario `heave_to` (new, the drift test above as a scenario): targets STW 1.0–2.0 kn, TWA 50–60°, leeway drift track visible on the telemetry plot. No vision rubric.

## 9. Out of scope

- The Learn lesson C7 itself: 64. The logbook screen: 42.

## 10. Done when

- [x] Tests and the behaviour gate pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#34 Heaving to and the helm lock".

## Notes from the build (ticket 34)

Corrections and choices made while building, for 35, 42, 64 and anyone touching the jib:

- **Physics fix (ticket correction: "no special code" was not enough).** A jib held aback (on the windward side, `jib_angle * side < 0`, not poled) used `SailCoeffs.cl_cd`'s negative-alpha branch: negative lift, luffing drag, so the backed jib pushed the bow *to windward*. That stalled every tack with L2 held head to wind, and "hove to" was the boat sailing backwards at 3 kn near TWA 25. Now `SailCoeffs.held_backed_cl_cd(awa + jib angle)` treats it as an inside-out flat plate whose force stands normal to the sail: it pushes the bow to leeward and holds the boat back (no drive). Only the held-aback jib uses it (auto-sail never backs the jib; a sail on its own side caught aback keeps the old branch). No `BoatConfig` constant changed.
- **Drift test numbers corrected.** The main sheet is a fraction of 5–90° of boom: the ticket's 0.6 (boom 56°) is past the apparent wind when hove to at 50–60°, so the main stops drawing and the boat lies at 70–75° TWA, 2.3–2.6 kn. Chosen: main 0.4 with the helm locked 25° to windward: 1.68 kn at 58.1° TWA in the flat-water test, 1.17 kn STW at 57.7° in the World scenario with its sea and gusts. Sweep (flat water, rudder 20°: main 0.3 → 1.4 kn / 52°, 0.35 → 1.7 / 56°, 0.4 → 1.9 / 59°); in the World, main 0.35 drifts into a stalled-keel state (STW ≈ 0, sliding sideways) and 0.4 with 20° spends 6% of the time over 2 kn in the gusts, so 25° it is. No `BoatConfig` lift scale changed. Before the tack the sails are trimmed by angle of attack (main about 0.08): at the ticket's 0.5 the boat is too slow to get through the wind. The helm is locked once the bow is through (TWA < 0) and the rudder has reached 25°.
- ticket 05's `test_boat_controls.gd test_heave_to` now finishes the turn (TWA −30°) before putting the helm to windward: with the backed jib pushing the bow off correctly, a helm put to windward 9° through the wind tacks the boat straight back.
- Getting going again (C7 resume rule, the test): release L2, ease the jib past 0.5 (it crosses), unlock, and let the main go until the bow is off (|TWA| > 65°), then trim: with the main trimmed while bearing away from hove to, weather helm beats a full rudder at 2 kn and the boat rounds up into irons.
- `HelmLock` (boat/helm_lock.gd): `toggle`, `release`, `feel(stick, dt)` (a grab past 0.6 for 0.3 s; keys count as ±1; a stick still held over from before the lock only counts once it has come back under 0.6, so locking with the helm hard over works), static `is_hove_to`. `BoatControls.helm_lock` (always present), `cmd_helm_lock()`, the `helm_lock` router command; locked/angle are saved (`helm_locked`, `helm_lock_deg`). The lock is released when `input_enabled` goes false (automated sequences, a lesson's brief) or when auto-sail steers (`auto_helm`). A held lock while boat input is inactive (pause, chart) is never a grab.
- `is_hove_to` also excludes a poled-out jib. It does not check the sign of STW (a boat making sternway under 2 kn counts), as the ticket says.
- Auto-sail hand-over lives in `boat/auto_heave_to.gd` (`AutoHeaveTo.hook`, one line in `Autopilot.setup`; autopilot.gd is now 1197 lines). Locking with auto-sail steering sets `hand_tasks[&"helm"]` and `assist_helm = false`; L3 twice (or the pause page's switches / "Give all back") gives it back. The pause menu's hand-task list shows "Helm"; the mode chip adds " · Helm: hand" after the auto-sail status (`ModeChip.parts_for(..., helm_hand)`).
- Main box: "Hove to" (green) replaces Drawing/Luffing/"Main: hand" while `is_hove_to`; the main's busy states (hoisting, reefing) still win.
- `HoveToChecker` (learn/checkers/hove_to_checker.gd, a `SkillChecker`): one step `SKILL_HOVE_TO_STEP` ("Hove to for %d minutes"), index `hove_step`; `params.hold_s` (default 120); a `WindowTimer(hold, 1.0)` so any break restarts the 2 minutes; by hand = no autopilot, auto-sail off, or `assist_helm` off. It ticks `LearnProgress.tick_skill(&"heave_to")` only in `mode == &"logbook"` (Learn C7 passing does not tick the Cruise logbook). The boat comes from `world` (anything with a `physics` field, or `world.boat()`), or from its `controls` / `physics` / `autopilot` fields. **Ticket 42:** Cruise runs it from `HeavyWeather._tick_heave_to` (next to the squall-reef checker) until the Logbook takes both over. **Ticket 64:** C7 adds its steps around `hove_step` (subclass `_setup`, call `super()`), its fail "Jibed while hove to" and the resume timer from the unlock.
- Quality scripts set `controls.input_enabled = false`, which drops the lock: `heave_to.gd` turns input back on just before locking (headless, no player input arrives).
- Quality: behaviour scenario `heave_to` (no stills, no judge), targets `heave_to_stw` 1–2 kn, `heave_to_twa` 50–60°, `heave_to_heading` ≤ 15°, `heave_to_share` ≥ 0.95, from the script's result (`tools/quality/metrics.py` `_info_metric`). It has `requires_ticket = 34`, so the README status was set to done in the worktree before the quality run. No baselines.
