# 85 Fix: auto-sail hoists into moored boats after cast off

Milestone: M4 Cargo loop (bug fix) · Status: see README

## 1. Goal

Found by automatic docking (23, build notes "Found, not fixed"): right after a cast off, auto-sail turns head to wind to hoist the main. From 60 m off Palm Cay that turn reached the island's moored boats (two hull bumps). The dock_smoke scenario works around it by motoring 220 m out before auto-sail takes over. A player who casts off and lets auto-sail sail away must not hit anything.

## 2. Depends on

- 08 (auto-sail), 23 (docking, cast off), 65 (hull contact), 66 (moored boats, marinas). All done.

## 3. Files

- Auto-sail code: new behaviour goes in a separate file, not `boat/autopilot.gd` (it is at the 1200-line lint limit).
- `tests/quality/scenarios/dock_smoke.tres`: remove the 220 m motoring workaround once fixed.
- Tests: extend `tests/test_docking.gd` or a new test file (add it to a shard list in `tools/check.sh`).

## 4. Interfaces

None new. Tunables in `data/auto_config.tres`.

## 5. Behaviour

- After a cast off (dock, marina berth or mooring), auto-sail first motors clear: until the boat is at least a clear-water distance (tunable, default 80 m) from every contact shape and moored boat, and in water deeper than the shallow alarm depth, before it turns head to wind to hoist.
- The hoisting turn itself checks the swept circle of the turn against `ContactWorld` shapes, moored boats and land; if the circle is not clear, motor further along the cast-off heading first.
- Same rule anywhere auto-sail hoists near obstacles (anchorage, after a tow).
- Inside a marina's breakwater it never hoists; it motors out through the entrance first.

## 6. Steps

1. Reproduce with dock_smoke without its workaround (two bumps at Palm Cay).
2. Implement the clear-water rule.
3. Remove the workaround; re-run.

## 7. Tests

- Cast off from every dock, slip and mooring in both regions, auto-sail on, steady wind from 4 directions: no hull contact, no grounding, sails up within a time limit (tunable, default 3 min).
- Triangle races unchanged (open water).

## 8. Quality gates

`tools/quality.sh dock_smoke`: all targets met with the workaround removed; zero hull contacts. Never run `--accept`.

## 9. Out of scope

- Manual docking (58). Docking approach paths (23).

## 10. Done when

- [x] No contacts after any cast off with auto-sail; dock_smoke passes without the workaround.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#85 Fix: auto-sail hoists into moored boats after cast off".

## Result (2026-12-09)

- Step 1: dock_smoke without the workaround (auto-sail left on through the Palm Cay cast off, hoisting at once) showed no hull bumps this time, but the hoisting turn and the reach after it brought the boat back into Palm Cay's dock zone slowly, it docked there again and the mail contract was never delivered (`docked_calder` was a second Palm Cay docking). With the fix: zero contacts, zero groundings, both dockings, contract delivered.
- `boat/auto_clear.gd` (AutoClear) holds the rule; `boat/autopilot.gd` only calls it from `_begin_hoist`, `_tick_hoist` and `_tick_no_wind` (it is at 1197 of 1200 lines). Tunables in `data/auto_config.tres`: `clear_water_m` 80, `clear_deep_m` 15, `clear_keel_m` 1, `clear_turn_radius_m` 20, `clear_path_half_m` 8, `clear_ahead_m` 40, `clear_hoist_run_m` 60, `clear_max_s` 60, `hoist_limit_s` 180 (tests).
- Added beyond the ticket's words, each found by the new tests: (a) the run head to wind while the main goes up must be free too (`clear_hoist_run_m`), and the engine runs at 0.33 while hoisting, so the boat does not motor onto a reef during the hoist; (b) when shallows or shapes block the run to windward, it motors downwind away from them; (c) motoring paths check depth 5 m either side of the line, but only `clear_keel_m` (1 m) under the keel, because Port Calder's approach is 4.5 m deep, under the 3 m alarm; the alarm depth is required only where it hoists; (d) in a lagoon full of patch reefs, after `clear_max_s` only the turn circle and the run to windward count, and after twice that it hoists anyway; (e) with no destination it holds `AutoClear.open_course` after the hoist (at least 60 degrees off the wind, longest free water), not the old course over ground, which pointed at a reef; (f) while auto-sail is motoring clear (`Autopilot.leaving()`), a dock zone or mooring ball prompt no longer runs out by itself (A still works): the slow motoring through a mooring field picked up the next ball; (g) auto-sail takes over the engine the cast-off crew started (`_engine_ours`), so it stops once sailing, and the docking sequence's neutral no longer overrides the hoist throttle (`_tick_hoist` sets the lever every tick); (h) a cast off right after a new game has no wind sample yet: it samples once instead of calling it calm.
- Tests: `tests/test_auto_clear.gd` (tropical: 7 docks x 4 winds, 18 mooring balls x 4 winds) and `tests/test_auto_clear_north.gd` (Northern Sound: 6 docks x 4 winds; it has no mooring balls). Each cast off is the real DockingSequence one; checks no contact, no grounding, the main up within 180 s, and the hoisting turn at least 80 m from every contact shape. New shards `cast_off` (about 5 min) and `cast_off_n` (about 2 min) in tools/check.sh; rules in tools/check_map.txt.
- Known: with no destination, auto-sail can still sail onto a lagoon reef minutes after the hoist (its depth probe, ticket 08, is not this ticket); the tests stop 20 s after the main is up.
- `tools/check.sh`: CHECK PASSED. `tools/quality.sh dock_smoke dock_smoke_save`: QUALITY PASSED, dock_smoke targets 7/7 (0 hull contacts, 0 groundings, contract delivered), dock_smoke_save 1/1 (its markers match dock_smoke). Behaviour-only scenarios, no images: no baseline needs `--accept`.
