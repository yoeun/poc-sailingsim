# 80 Fix: game starts at midnight (highest priority)

Milestone: M2 Weather and sky (bug fix) · Status: see README

## 1. Goal

**Highest-priority bug (Yoeun, 2026-12-06).** An exported app opens immediately at night, with no obvious way back to day. Before tickets 14 and 15 every launch looked like midday. Cause: `Clock.game_time` starts at `0.0` (day 1, 00:00) and nothing applies `TimeConfig.start_time_game_h` (8.0). Only tests and quality scenarios call `Clock.set_start`; ticket 51's main menu was meant to choose the start time but does not exist yet. Since ticket 14 tied the sun, moon and sky to the clock, every normal launch is night. In a release build the debug keys (T, F4) are not available, and Pause > Skip time is greyed out unless the anchor is set.

## 2. Depends on

- 01 (`Clock`, `TimeConfig`), 14 (day/night, skip time), 15 (sky). All done.

## 3. Files

- `world/world.gd` (apply the start time), possibly `autoload/clock.gd` / `autoload/game.gd`
- `tests/test_world_start.gd` (new)
- `plans/issues/14-day-night.md`, `51-main-menu.md` (note that 80 sets the default; 51 overrides it from the menu)

## 4. Interfaces

None new. Uses `Clock.set_start(day_of_year_unused, hour)` and `TimeConfig.start_time_game_h`.

## 5. Behaviour

- **Normal start:** when a `World` starts as the game (not under the quality scenario runner, the triangle/headless runners, or a GUT test that sets its own clock), call `Clock.set_start(1, Clock.config.start_time_game_h)` before anything reads the time, so the game opens at **08:00 on day 1** with the sun up. Scenarios and tests keep setting their own start with `Clock.set_start`; their results and the quality baselines must not change. Find a clean way to tell "normal game start" apart (for example `World` applies it unless `Game.scenario_mode` is set or `Clock.game_time` was already set by the caller), and document it in the ticket's notes.
- **Learn mode / saves:** ticket 57 and 25 set or restore the clock themselves later; this fix must not block them (apply only when no loaded state or lesson start has been provided).
- **Way back to day in a release build:** check, in an exported build (`tools/export.sh --skip-checks`, then run the app) that Pause > Skip time is visible, and that its greyed state shows its reason line (`SKIP_ONLY_ANCHORED`: "Skip time only while anchored") under the item. Also check whether the start position (`start_position = (-846, 308)` in `data/regions/tropical.tres`) is shallow enough to drop and set the anchor (`AnchorConfig`: rode length, `min_extra_depth_m`, bottom type holds). If it is not, say so in the ticket notes and open a follow-up question for Yoeun; do not change the anchoring rules here.
- **Debug builds:** unchanged (T key, F4, F2 menus).

## 6. Steps

1. Reproduce: launch a fresh `World` and print `Clock.time_of_day()` (it is 0.0). 2. Apply the start time for normal starts only. 3. Test. 4. Screenshot a fresh launch (windowed, a temporary scene that just instantiates `world.tscn`; delete it afterwards) and look at it. 5. Export build check as above.

## 7. Tests

`tests/test_world_start.gd`:
- A fresh `World` in normal mode starts with `Clock.time_of_day()` equal to `start_time_game_h` (8.0) and `SunCalc` sun elevation above 0.
- A World started under a scenario / with `Clock.set_start(0, 3.0)` called first keeps 03:00.
- `Clock.day()` is 1 at start.
- Existing tests (`test_clock.gd`, `test_time_config.gd`, `test_day_night` etc.) and all quality scenarios' start times are unaffected.

## 8. Quality gates

None of its own; do NOT run `tools/quality.sh --accept` (Yoeun runs accepts). Run `tools/quality.sh` on one scenario that does not set its own `game_time_h` (for example `flat_calm`) before and after, to confirm its stills do not change, and report if any do.

## 9. Out of scope

- The main menu start-time choice (51), saves (25), changing the Skip time rules or anchoring rules.

## 10. Done when

- [x] A fresh launch (debug and exported) opens at 08:00 in daylight; screenshot looked at.
- [x] The release-build Skip time and anchor findings are written in the ticket notes.
- [ ] `tools/check.sh` prints `CHECK PASSED` (skipped: Yoeun stopped the run and asked to merge without it, 2026-12-06; run it before the next merge). Status done; squash-merged as "#80 Fix: game starts at midnight".

## Notes (build, 2026-12-06)

- **How a game start is told apart:** `Clock.start_set` (new) becomes true in `Clock.set_start` and `Clock.from_dict`, i.e. whenever a caller (scenario, menu 51, lesson 57, save 25) chose the time. `World._enter_tree` calls `Clock.set_start(1, Clock.config.start_time_game_h)` only when `start_set` is false and the World is a direct child of the root (the main scene, or a `change_scene_to_file`). `current_scene` is not set yet in the main scene's `_enter_tree`, so it cannot be used. Scenario, triangle and headless runners, `perf_probe`, `hud_screenshots` and GUT tests add the World under their own node, so they are unaffected. `World.force_game_start` lets tests treat a child World as a game start. `_enter_tree` runs before any child's `_ready` reads the clock.
- `Clock.config` now loads in `Clock._init` (was `_ready`): the main scene's `_enter_tree` runs before the autoloads' `_ready`.
- **Checked:** debug launch of the main scene, a `change_scene_to_file` launch and the exported macOS app (`tools/export.sh --skip-checks`, Movie Maker frames) all open at 08:00 Day 1, sunny, sun up (22 deg at 08:00); before the fix both debug and exported opened at 00:00 at night.
- **Skip time in a release build:** the item is visible (only hidden in Learn mode, not gated by `Game.debug_build`) and when greyed shows its reason line under it. The en.csv text of `SKIP_ONLY_ANCHORED` is "Only when docked or anchored" (this ticket quoted "Skip time only while anchored"; the csv is right).
- **Anchoring at the start position:** `(-846, 308)` is 17.3 m of sand. The drop limit is `rode_total_m / 3` = 18.3 m (and at least draft + 0.5 m), so the anchor can be dropped and set right at the start (scope 55/17.3 = 3.2, above `set_min_scope` 1.5), but only just: depths within 300 m range 5.8 to 34 m, so drifting a little the wrong way makes it too deep. Not a blocker; question for Yoeun: move `start_position` into ~8-12 m of sand so a new player can reliably anchor and skip time?
- `flat_calm` quality before/after (`--no-judge`): telemetry CSV identical, `heeled.png` byte-identical, `calm.png` differs in about one pixel (render noise), both runs QUALITY PASSED. Baselines unaffected.
