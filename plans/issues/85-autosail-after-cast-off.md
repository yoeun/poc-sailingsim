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

- [ ] No contacts after any cast off with auto-sail; dock_smoke passes without the workaround.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#85 Fix: auto-sail hoists into moored boats after cast off".
