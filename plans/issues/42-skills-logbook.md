# 42 Cruise skills logbook

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

Cruise is a game, not a course, but it quietly notices when the player does a real sailing skill well by hand and ticks it in a logbook. The logbook lists every coastal-cruising skill with a one-line description and a "Practise in Learn" link. Ticks live with the Learn progress, so they survive a new Cruise game.

## 2. Depends on

- 57 (`LearnProgress`: `tick_skill(id)`, `is_ticked(id)`, storage in `user://learn.json`; `SkillChecker`; opening a lesson by id), 34 (heave to), 35 (MOB), 36 (give-way encounters), 37 (channel), 38 (fix), 39 (tides), 40 (forecasts), 41 (squall reef), 05/06/07/08 (sail, engine, anchor states; `hand_tasks`), 50 (pause menu registry).

## 3. Files

- `learn/logbook.gd` (class `Logbook`, Node in World, Cruise only): runs all logbook checkers
- `learn/checkers/points_of_sail_checker.gd`, `tack_jibe_checker.gd`, `irons_checker.gd`, `compass_course_checker.gd`, `reef_checker.gd`, `wing_on_wing_checker.gd`, `hand_anchor_checker.gd`
- `data/logbook.tres` (rows: id, title key, description key, checker script, Learn lesson id, available flag)
- `ui/menus/logbook_screen.tscn`, `logbook_screen.gd`
- `tests/test_logbook.gd`

## 4. Interfaces

```gdscript
class_name Logbook extends Node
signal ticked(skill_id: StringName)
func rows() -> Array[Dictionary]     # { "id", "title", "description", "ticked": bool, "lesson_id", "available": bool }
```

## 5. Behaviour

**Only hand work counts.** A checker only runs while the tasks it needs are by hand (auto-sail off, or the relevant task in `hand_tasks`); auto-sail and automatic sequences never tick anything. Ticks are permanent (`LearnProgress`), shown with the game date and time they were earned.

**Rows** (spec section 25 and the logbook column of the 34.1 lesson table; one-line descriptions in `en.csv`):

| id | Skill | Rule (Cruise) | Lesson |
| --- | --- | --- | --- |
| points_of_sail | Points of sail | Hold close-hauled (TWA 40–55°), close reach (55–80°), beam reach (80–100°), broad reach (100–150°) and run (150–180°) for 30 s each with trim held (sail AoA within 5° of best for 80% of the window), in one session (since the game was loaded) | K2 |
| tack_jibe | Tacking and jibing | 4 tacks and 4 jibes with no crash jibe (boom crossing with main sheet eased more than 0.5) in one session | K3 |
| irons | Getting out of irons | After being in irons (STW < 0.5 kn and \|TWA\| < 35° for 15 s), reach STW 2 kn within 60 s | K4 |
| rules_of_road | Rules of the road | 3 give-way encounters with CPA ≥ 100 m (36) | K5 |
| channel | Aids to navigation | Run a marked channel with every mark on its correct side (37) | K6 |
| mob | Crew overboard | Pass the Cruise dummy practice (35) | K7 |
| boat_checks | Boat checks | Battery on, nav-light/VHF/instrument breakers on before leaving harbour at dusk or night (available when ticket 60 lands) | C1 |
| compass_course | Steering a compass course | 5 min within ±5° of a steady heading by hand (pick the heading at the start; any heading) | C4 |
| reefing | Reefing | Tuck in a reef and shake it out by hand | C5 |
| wing_on_wing | Wing-on-wing | 60 s with the jib on the windward side at TWA 150–180° (`jib_side_mode` poled out) | C6 |
| heave_to | Heaving to | Hove to for 2 min (34) | C7 |
| anchoring | Anchoring | Anchor by hand (not auto-anchor) with scope ≥ 5:1 and hold 10 min without dragging | C8 |
| squall_reef | Weather and squalls | Reef before a squall's gust front arrives (41) | C11 |
| fix | Chart plotting | Plot a two-bearing fix within 100 m of the true position (38) | C3 |
| emergencies | Emergencies | Handle any emergency that Cruise triggers (available when ticket 61 lands and breakdowns are on) | C13 |

Rows whose feature is not built yet are shown greyed with "Coming later" (`available = false`); the tickets that build them flip the flag.

**Screen:** pause menu item "Logbook" (order 35, Cruise). A list with a tick or an empty box, title, description, date earned; A on a row opens "Practise in Learn" → confirm "Leave this game? Unsaved progress will be lost" → opens that lesson in Learn (57). Header: "12 of 15 skills".

**Message** when a skill ticks: "Logbook: Heaving to ✓" (info) and `ticked`.

## 6. Steps

1. `data/logbook.tres` rows; `Logbook` running checkers. 2. The simple checkers in this ticket (points of sail, tack/jibe, irons, compass course, reefing, wing-on-wing, hand anchoring). 3. Hook the checkers from 34–41. 4. Screen and pause item. 5. Tests.

## 7. Tests

`tests/test_logbook.gd` (spec acceptance: every logbook skill ticks when its Cruise rule is met in a scripted test, and stays ticked after quitting and starting a new Cruise game):
- One scripted run per available row meeting its rule → ticked; a run just short of it (e.g. 25 s instead of 30 s, 4 tacks with one crash jibe) → not.
- Same runs under auto-sail → nothing ticks.
- Ticks persist in `user://learn.json` across a simulated restart and a new Cruise game.
- "Practise in Learn" opens the right lesson id.

## 8. Quality gates

Render still `logbook_screen`: rubric "Menus".

## 9. Out of scope

- Lessons themselves: 57/64. Boat systems and emergencies: 60/61 (they flip their rows on).

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#42 Cruise skills logbook".
