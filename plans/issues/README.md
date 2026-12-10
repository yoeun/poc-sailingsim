# Implementation tickets

Every ticket in this folder is a complete spec. Build exactly what it says. If a ticket is wrong, incomplete or contradicts another ticket, fix the ticket file in the same commit and say so in the commit message; never guess silently.

The design source these tickets were written from is the "Sailing sim requirements" doc, Implementation spec tab (https://claude.ai/artifact/8Fk33xrnFQeYg7o4gKJdib). You never need to open it: every rule you need is copied into the ticket.

## How to build a ticket (Claude Code, Sonnet)

1. Pick the lowest-numbered ticket in the table below whose status is `todo` and whose dependencies are all `done`. If that ticket's file does not exist yet, it has not been written: stop and tell Yoeun that the next milestone's tickets are needed.
2. Set its status to `doing` in this table.
2a. Planning updates: Never leave uncommitted changes in main. Any change, plan and ticket files included, is made in its own worktree and branch under ../poc-sailingsim-wt/ and committed there (Yoeun, 2026-12-10). Before creating the worktree, run `git status --porcelain` in the main checkout; it must be clean. If it is not, stop and tell Yoeun what is there. Re-read the README table afterwards (planning branches merged into main may have added rows or tickets).
3. Work in a git worktree, never in the main checkout (Yoeun, 2026-12-05). From the main checkout (`~/src/poc-sailingsim`, always on `main`): `git worktree add ../poc-sailingsim-wt/issue-NN-short-name -b issue/NN-short-name main` and `cd` into it. Run `godot --headless --path . --import` once there (each worktree has its own `.godot/` cache). Exception: ticket 01 runs in the main checkout on `main`, because the repo has no commits before it (a worktree needs one).
4. Work through the ticket's **Steps** in order, inside the worktree. Commit as often as you like on the branch. Step 2's `doing` is made in the main checkout and committed with step 2a; step 8's `done` is made in the worktree's copy and reaches `main` with the merge.
5. Run `tools/check.sh` (the full check: everything in parallel, ≈ 5 min; logs in `tests/out/check/`). It must end in `CHECK PASSED`, with no warnings from gdlint and no failing tests. While working, `tools/check.sh --changed` runs only what the branch's changes can affect (rules in `tools/check_map.txt`; it ends in `CHECK PASSED (changed only)`); it never replaces the full check before the merge. `--jobs N` (or `CHECK_JOBS`) limits the parallel Godot processes. A new GUT test file goes into a shard list at the top of `tools/check.sh` (unlisted files still run, with a warning).
6. If the ticket has a **Quality gates** section, run `tools/quality.sh <scenarios named in the ticket>` (the judge step uses the `claude` CLI and your existing Claude login; no API key). The gate must pass. If it fails, read `tests/quality/out/report.html` (metrics and judge reasons), change the tuning knobs the ticket names or fix the code, and run it again. After 5 failed rounds, stop and write what is failing at the bottom of the ticket under `## Blocked`, set status `blocked`, and move on to the next ticket that does not depend on it.
7. Tick every box in the ticket's **Done when** list.
8. Set the ticket's status to `done` in this table.
9. Back in the main checkout: `git merge --squash issue/NN-short-name && git commit -m "#NN <Ticket title>"`. Then clean up: `git worktree remove ../poc-sailingsim-wt/issue-NN-short-name`, `git branch -D issue/NN-short-name`, `git worktree prune`. Never leave a merged worktree or branch behind. Finally run `godot --headless --path . --import` in the main checkout, so its `.godot/` class and import cache knows the merged scripts and assets (otherwise running from source in main fails with "Could not find type …").
10. Push `main` to `origin` after each completed ticket's squash merge (Yoeun, 2026-12-09; replaces the 2026-12-05 never-push rule). Only the orchestrator (or a single-ticket session) pushes, from the main checkout, and only `main`: never push issue branches, never force-push, no pull requests, no GitHub Actions. Ticket subagents never push.
11. Go back to step 1 for the next ticket, unless Yoeun asked for only one. Stop when a ticket is blocked with nothing else buildable, or the next ticket's file does not exist yet.

## Running many tickets in one session (orchestrator)

When asked to build several tickets, the main session is only an orchestrator, so its context stays small: it never reads ticket bodies or code itself. Loop: do steps 1, 2 and 2a; then launch ONE subagent (Agent tool, general-purpose) with the prompt "Build ticket NN (plans/issues/NN-name.md) following plans/issues/README.md steps 3 to 9 exactly: own worktree, tools/check.sh, tools/quality.sh if the ticket has quality gates, squash-merge into main, remove the worktree and branch. Reply in at most 8 lines: merged or blocked, what changed, anything the next tickets should know." Wait for it; confirm with `git log --oneline -1` and `git worktree list` that it merged and cleaned up (if blocked, check the ticket's `## Blocked` note and status). Then the next ticket. One ticket at a time, because each merges into `main`.

Reference files for tickets live in `ref/` (approved HUD mockup images, a Python check of the boat model). They are inputs, not code to ship.

Rules that apply to every ticket:

- Godot 4.7, GDScript only, static typing everywhere (`var x: float`, typed arrays, typed function signatures).
- SI units in code (m, s, kg, N, rad, m/s). Convert only in UI. 1 kn = 0.514444 m/s, 1 nm = 1852 m.
- Axes: Y up, sea level y = 0, north = −Z, east = +X. Headings: radians, 0 = north, clockwise positive. Wind direction = where the wind blows FROM. Boat frame: u forward, w starboard; positive rudder, boom, heel and wind angles mean starboard.
- Every player-facing string goes through `tr()` with a key in `data/text/en.csv` (English only in v1).
- Never read `Time` or `Engine.get_ticks_*` for game logic; use `Clock` (ticket 01).
- Never hard-code a tunable number that a ticket puts in a `.tres` config; read it from that config.
- No Godot rigid bodies or physics engine collisions for the boat; all boat motion is our own integration.
- The PoC is kept in `poc/` (ignored by Godot). You may read it for look and feel; do not import from it.
- Format with `gdformat`, lint with `gdlint` (config in `.gdlintrc`).

## Tickets

Status: `todo`, `doing`, `done`, `blocked`.

| # | Ticket | Milestone | Depends on | Status |
|---|---|---|---|---|
| 01 | [Project skeleton, Clock, TimeConfig, stub Seabed, check script](01-project-skeleton.md) | M1 Core sailing | — | done |
| 02 | [Water: Waves API and Gerstner ocean](02-water.md) | M1 Core sailing | 01 | done |
| 03 | [Wind model](03-wind.md) | M1 Core sailing | 01 | done |
| 04 | [Boat physics](04-boat-physics.md) | M1 Core sailing | 02, 03 | done |
| 05 | [Sail handling, main state machine, sail visuals](05-sail-handling.md) | M1 Core sailing | 04, 10 | done |
| 06 | [Auxiliary motor](06-motor.md) | M1 Core sailing | 04, 10 | done |
| 07 | [Anchor](07-anchor.md) | M1 Core sailing | 04, 10 | done |
| 08 | [Auto-sail](08-auto-sail.md) | M1 Core sailing | 05, 06, 07 | done |
| 09 | [Chase camera](09-camera.md) | M1 Core sailing | 01 | done |
| 10 | [Input map and input contexts](10-input.md) | M1 Core sailing | 01 | done |
| 11 | [HUD frame and core boxes](11-hud.md) | M1 Core sailing | 05, 06, 07, 08, 10 | done |
| 12 | [Headless simulation runner and triangle course test](12-headless-tests.md) | M1 Core sailing | 08 | done |
| 50 | [Pause menu](50-pause-menu.md) | M1 Core sailing | 10 | done |
| 67 | [Debug panels F3, F4, F5](67-debug-panels.md) | M1 Core sailing | 01, 04 | done |
| 68 | [Automated quality loop](68-quality-loop.md) | M1 Core sailing | 01, 12, 67 | done |
| 69 | [Fix: blank button and key glyphs](69-glyph-labels-fix.md) | M1 Core sailing | 10, 50 | done |
| 70 | [Fix: camera shake on grounding](70-grounding-shake.md) | M3 Islands and navigation | 09, 19 | done |
| 71 | [Fix: physics and auto-sail for 68's targets](71-quality-physics-fixes.md) | M1 Core sailing | 04, 05, 08, 12, 67 | done |
| 72 | [Art pass: water and horizon](72-art-water-horizon.md) | M1 Core sailing | 02, 68, 71, 73, 15, 82, 83, 84 | done |
| 73 | [Art pass: wake, spray, flag and Windex](73-art-wake-spray-flag.md) | M5 Feel and wildlife | 05, 27, 68, 71 | done |
| 74 | [Art pass: birds](74-art-birds.md) | M5 Feel and wildlife | 28, 54, 68, 71 | done |
| 75 | [Art pass: first-person helm view](75-art-first-person.md) | M7 First person | 33, 68, 71 | blocked |
| 76 | [Fix: HUD readable at night](76-hud-night.md) | M2 Weather and sky | 11, 13, 14 | done |
| 77 | [Always-on frame rate counter](77-fps-counter.md) | M1 Core sailing | 11, 67, 76 | done |
| 78 | [Fix: rain performance and sky look](78-rain-performance.md) | M2 Weather and sky | 15, 16, 72, 77 | done |
| 79 | [Fix: solid, better-looking hull](79-hull-model.md) | M1 Core sailing | 04, 27 | done |
| 80 | [Fix: game starts at midnight (highest priority)](80-start-time-fix.md) | M2 Weather and sky | 01, 14, 15 | done |
| 81 | [Faster check: parallel runs and a changed-files mode](81-faster-check.md) | M1 Core sailing | 01, 12, 68 | done |
| 82 | [Art pass: lagoon sea floor](82-art-lagoon-floor.md) | M3 Islands and navigation | 54 | done |
| 83 | [Art pass: non-repeating detail on a calm sea](83-calm-sea-detail.md) | M1 Core sailing | 02 | done |
| 84 | [Fix: triangle race top-down still in daylight](84-triangle-still-daylight.md) | M1 Core sailing | 12, 14, 68 | done |
| 85 | [Fix: auto-sail hoists into moored boats after cast off](85-autosail-after-cast-off.md) | M4 Cargo loop | 08, 23, 65, 66 | done |
| 86 | [Boat types: one data file per boat (Sloop 32 first)](86-boat-types-data.md) | M13 Boats and liveries | 04, 05, 06, 07, 08, 12, 23, 25, 30, 33, 65, 79 | done |
| 87 | [Boat livery: hull, trim and sail colours and the boat's name](87-boat-livery.md) | M13 Boats and liveries | 86, 25, 30, 73 | done |
| 100 | [Closer islands (priority: next after 87)](100-closer-islands.md) | M3 Islands and navigation | 18, 22, 23, 24, 25, 29, 36, 37, 39, 43, 44, 54, 55, 63, 64, 66, 85, 93 | done |
| 101 | [Things along the way: leg encounters (priority: after 100)](101-leg-encounters.md) | M5 Feel and wildlife | 08, 13, 14, 21, 23, 28, 29, 30, 36, 37, 43, 44, 54, 55, 57, 66, 67, 68, 74, 100 | blocked |
| 102 | [Icebergs: calving ice in Glacier Inlet that can hole the boat (priority: after 101)](102-icebergs.md) | M9 Other locations | 08, 14, 20, 21, 23, 25, 26, 36, 39, 40, 43, 44, 54, 55, 56, 57, 62, 65, 67, 68, 85, 100, 101 | todo |
| 103 | [Sailing core addon: foundation, clock, input source, guard](103-sailing-core-foundation.md) | M14 Reusable sailing core | 88, 89, 90, 91, 92, 95, 96, 97, 98, 99, 100, 101, 102 | todo |
| 104 | [Sailing core addon: water, wind, seabed, weather and sky](104-sailing-core-sim-water-weather.md) | M14 Reusable sailing core | 103 | todo |
| 105 | [Sailing core addon: boat, autopilot, camera and sandbox](105-sailing-core-boat-camera.md) | M14 Reusable sailing core | 104 | todo |
| 110 | [Era sets: one codebase, a modern game and a 1950s game](110-era-sets.md) | M15 Two eras | 105, 86, 87, 90, 96, 97, 98, 24, 36, 51, 53, 25, 67 | todo |
| 111 | [Period boat: Classic 30 wooden sloop and pram dinghy](111-classic-sloop-pram.md) | M15 Two eras | 110, 86, 87, 88, 96, 98, 12, 68, 71, 33 | todo |
| 112 | [Period gear: radiotelephone, barometer, radio direction finder, brass lamps](112-period-gear.md) | M15 Two eras | 110, 96, 97, 111, 40, 13, 41, 21, 38, 66, 37, 30, 60, 26, 68 | todo |
| 113 | [Period traffic and harbours](113-period-traffic-docks.md) | M15 Two eras | 110, 92, 36, 101, 112, 18, 66, 54, 68 | todo |
| 114 | [Period HUD skin: paper charts and brass instruments](114-period-hud-skin.md) | M15 Two eras | 110, 11, 76, 93, 20, 21, 38, 112, 52, 68 | todo |
| 88 | [Boat type: Day sailer 26](88-day-sailer-26.md) | M13 Boats and liveries | 86, 87, 12, 68, 71 | todo |
| 89 | [Boat type: Cruiser 40](89-cruiser-40.md) | M13 Boats and liveries | 86, 87, 12, 24, 68, 71 | todo |
| 90 | [Boatyard: buy boats, repaint and rename at a marina](90-boatyard.md) | M13 Boats and liveries | 23, 24, 25, 86, 87, 88, 89 | todo |
| 96 | [Boat upgrades: buy deck and cockpit details at the boatyard](96-boat-upgrades-deck.md) | M13 Boats and liveries | 25, 33, 86, 87, 88, 89, 90 | todo |
| 97 | [Boat upgrades: gear that changes how the boat sails](97-boat-upgrades-gear.md) | M13 Boats and liveries | 05, 07, 20, 21, 36, 58, 60, 62, 68, 96 | todo |
| 98 | [Boat upgrade: dinghy on davits, going ashore from an anchorage](98-dinghy-davits.md) | M13 Boats and liveries | 07, 14, 23, 24, 30, 54, 58, 68, 96 | todo |
| 91 | [Fix: the boat cannot hold a beat in a storm](91-storm-beat-stall.md) | M1 Core sailing | 04, 05, 08, 12, 41 | todo |
| 92 | [Northern Sound traffic: ferry and fishing boats](92-northern-sound-traffic.md) | M9 Other locations | 36, 39, 44, 66 | todo |
| 93 | [Fix: overlapping chart labels and a pill off the screen edge](93-hud-overlaps.md) | M3 Islands and navigation | 20, 21, 37, 52, 66 | done |
| 94 | [Fix: docking scenario fails the horizon image check](94-docking-horizon-check.md) | M4 Cargo loop | 23, 52, 58, 66, 68 | done |
| 95 | [Fix: blocky light on the water and missing pass lights at night (priority: unblocks 101)](95-night-light-glitches.md) | M3 Islands and navigation | 30, 52, 62, 66, 94 | doing |
| 115 | [Art pass: seals, orcas and whales (priority: after 95, unblocks 101)](115-art-marine-mammals.md) | M5 Feel and wildlife | 29, 44, 54, 68, 71, 73, 74, 79 | todo |
| 99 | [Time warp and a faster day clock](99-time-warp.md) | M3 Islands and navigation | 01, 10, 11, 14, 17, 20, 21, 23, 24, 25, 26, 35, 36, 41, 52, 53, 55, 56, 60, 61, 62, 67, 68 | todo |
| 13 | [Weather kinds and weather plan](13-weather.md) | M2 Weather and sky | 02, 03, 68 | done |
| 14 | [Day/night, sun, moon, skip time](14-day-night.md) | M2 Weather and sky | 01, 13 | done |
| 15 | [Sky shader and clouds](15-sky.md) | M2 Weather and sky | 14 | done |
| 16 | [Rain and lightning](16-rain-lightning.md) | M2 Weather and sky | 13 | done |
| 17 | [Squalls and gust warning](17-squalls.md) | M2 Weather and sky | 13, 11 | done |
| 65 | [Hull contact layer](65-hull-contact.md) | M2 Weather and sky | 04, 18 | done |
| 18 | [Island scene kit and docks](18-island-kit.md) | M3 Islands and navigation | 01 | done |
| 54 | [World data: region file, depth and bottom maps, real Seabed](54-world-data.md) | M3 Islands and navigation | 18 | done |
| 19 | [Grounding on sand, coral, rock and land](19-grounding.md) | M3 Islands and navigation | 04, 12, 54 | done |
| 20 | [Chart renderer, round depth chart and shallow alarms](20-depth-chart.md) | M3 Islands and navigation | 07, 09, 11, 54 | done |
| 21 | [Full chart, destinations, wind lines and objective pill](21-full-chart.md) | M3 Islands and navigation | 08, 10, 20 | done |
| 22 | [Wind shadows, acceleration and eddies around islands](22-wind-shadows.md) | M3 Islands and navigation | 03, 54 | done |
| 55 | [Passage mode](55-passage-mode.md) | M3 Islands and navigation | 08, 13, 14, 17, 21, 54 | done |
| 56 | [Hull damage, leaks, bilge pumps and towing](56-damage-tow.md) | M3 Islands and navigation | 13, 19, 50 | done |
| 66 | [Atolls, the marina town, navigation marks and lights](66-island-types-marks.md) | M3 Islands and navigation | 14, 18, 54 | done |
| 23 | [Dock zone, automatic docking, cast off, moorings and the trade screen shell](23-docking-trade.md) | M4 Cargo loop | 08, 10, 18, 65, 66 | done |
| 24 | [Economy, markets, contracts and dock services](24-economy.md) | M4 Cargo loop | 23, 56 | done |
| 25 | [Save and load (game state format)](25-save-load.md) | M4 Cargo loop | 24 | done |
| 51 | [Main menu, new game and first-time hints](51-main-menu.md) | M4 Cargo loop | 25 | done |
| 52 | [Settings screen](52-settings.md) | M4 Cargo loop | 50, 51 | done |
| 53 | [Save slots, autosave, loading screen and robustness](53-save-slots.md) | M4 Cargo loop | 25, 51 | done |
| 26 | [Audio](26-audio.md) | M5 Feel and wildlife | 04, 06, 07, 13 | done |
| 27 | [Wake and spray](27-wake-spray.md) | M5 Feel and wildlife | 04 | done |
| 28 | [Birds](28-birds.md) | M5 Feel and wildlife | 18 | done |
| 29 | [Fish and dolphins](29-fish-dolphins.md) | M5 Feel and wildlife | 02, 54 | done |
| 30 | [Navigation lights](30-nav-lights.md) | M5 Feel and wildlife | 13, 14 | done |
| 31 | [Export presets: Steam Deck and Mac](31-export.md) | M6 Steam Deck | 01 | blocked |
| 32 | [Performance pass on Steam Deck](32-performance.md) | M6 Steam Deck | 31 | todo |
| 33 | [First person helm view](33-first-person.md) | M7 First person | 09 | done |
| 34 | [Heaving to and helm lock](34-heaving-to.md) | M8 ASA 103 skills | 08, 57 | done |
| 35 | [Crew overboard practice](35-crew-overboard.md) | M8 ASA 103 skills | 08, 57 | done |
| 36 | [AI traffic and rules of the road](36-ai-traffic.md) | M8 ASA 103 skills | 04, 65, 57 | done |
| 37 | [Aids to navigation logbook](37-aids-to-navigation.md) | M8 ASA 103 skills | 21, 66, 57 | done |
| 38 | [Chart plotting tools](38-chart-plotting.md) | M8 ASA 103 skills | 21, 57 | done |
| 39 | [Tides and tidal currents](39-tides.md) | M8 ASA 103 skills | 02, 54 | done |
| 40 | [Weather forecasts](40-forecasts.md) | M8 ASA 103 skills | 13, 23 | done |
| 41 | [Heavy weather and hurricane rules](41-heavy-weather.md) | M8 ASA 103 skills | 05, 13, 56 | done |
| 42 | [Cruise skills logbook rules](42-skills-logbook.md) | M8 ASA 103 skills | 34–41, 57 | done |
| 43 | [Region data format for more regions](43-region-format.md) | M9 Other locations | 14, 54 | done |
| 44 | [Second region: cold-water archipelago](44-second-region.md) | M9 Other locations | 43, 39 | done |
| 45 | [Ocean upgrade evaluation](45-ocean-upgrade.md) | M10 Ocean upgrade | 02, 32, 54, 68 | blocked |
| 57 | [Learn framework, progress file, logbook screen](57-learn-framework.md) | M12 Learn mode | 08, 33, 51 | done |
| 58 | [Manual docking, slips and moorings](58-manual-docking.md) | M12 Learn mode | 06, 18, 65, 57 | done |
| 59 | [Crew command wheel](59-command-wheel.md) | M12 Learn mode | 57 | done |
| 60 | [Boat systems](60-boat-systems.md) | M12 Learn mode | 50, 42, 57 | done |
| 61 | [Emergencies](61-emergencies.md) | M12 Learn mode | 56, 60 | done |
| 62 | [Fog and sound signals](62-fog-signals.md) | M12 Learn mode | 13, 36, 57, 59 | done |
| 63 | [Quiz system and question banks](63-quiz.md) | M12 Learn mode | 57, 40 | done |
| 64 | [Keelboat and Coastal Cruising lesson content](64-lesson-content.md) | M12 Learn mode | 34–42, 57–63 | done |

Milestone M11 (v2 real-world sailing, issues 46–49) is not ticketed yet; it stays out of v1.

Tickets 13 onward are being written; until a ticket file exists, its row is a placeholder.
