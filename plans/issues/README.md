# Implementation tickets

Every open ticket is a GitHub issue whose body is the complete spec and the source of truth (Yoeun, 2026-12-10). Read it with `gh issue view <issue> --repo yoeun/poc-sailingsim`. Build exactly what it says. If it is wrong, incomplete or contradicts another ticket, edit the issue body (`gh issue edit <issue> --body-file ...`) and add a comment saying what changed and why; never guess silently. The `.md` files in this folder are drafts and history: for an open ticket the issue wins when they differ, and they are not updated.

The design source these tickets were written from is the "Sailing sim requirements" doc, Implementation spec tab (https://claude.ai/artifact/8Fk33xrnFQeYg7o4gKJdib). You never need to open it: every rule you need is copied into the ticket.

## Where the backlog lives (Yoeun, 2026-12-10)

Open tickets are GitHub issues in `yoeun/poc-sailingsim` titled with plain words (`<Ticket title>`, no number prefix): https://github.com/yoeun/poc-sailingsim/issues?q=is%3Aopen. The issue body holds the full spec, so Mac and cloud sessions plan and build from the same place.

- Status is labels: `in progress` (a session claimed it), `blocked` (reason in a comment), `needs design` (no spec yet). Done = the issue is closed.
- Priority is labels named exactly `P0` (now), `P1` (next), `P2` (later). Yoeun sets them. Use only the labels listed here (`in progress`, `blocked`, `needs design`, `P0`–`P2`; Yoeun dropped `ticket` and `has plans` on 2026-12-10); never create, rename or delete labels. `blocked` is only for something outside GitHub (a failed gate, missing hardware); waiting on another issue is a blocked-by link.
- Dependencies are GitHub's native "blocked by" links: an issue is buildable only when every issue it is blocked by is closed. Add them with `gh api -X POST repos/yoeun/poc-sailingsim/issues/<N>/dependencies/blocked_by -F issue_id=<blocking issue's id, not its number>`. The `Depends on:` / `Already done:` lines in older issue bodies are informational only; `tools/next_ticket.py` reads the links.
- A ticket's only number is its GitHub issue number: write `#N` (Yoeun, 2026-12-10). The old ticket numbers (`T88`, "ticket 86") are retired: they survive only in the archive table below, the draft file names in this folder, old commits, code comments and the three parked branch names. Old number → issue for tickets still open when the numbers were retired: T31 #3, T32 #4, T45 #5, T75 #6, T88 #7, T89 #8, T90 #9, T91 #10, T92 #11, T96 #13, T97 #14, T98 #15, T99 #16, T101 #17, T102 #18, T103 #19, T104 #20, T105 #21, T110 #22, T111 #23, T112 #24, T113 #25, T114 #26, T115 #27, T116 #29 (T95 was #12, closed). Never give a ticket a new T number.
- Never commit status changes on `main`. The table at the bottom of this file is an archive of tickets finished before the move; it is no longer updated.
- New ticket (planning sessions): draft the spec anywhere (a `plans/issues/<short-name>.md` draft is fine), and once Yoeun approves it create the issue with the complete spec as its body (title `<Ticket title>` in plain words, no number prefix; a P label, `needs design` until the body is complete) and add its blocked-by links. Committing the draft file is optional.

## How to build a ticket (Claude Code, Sonnet)

`gh` must be logged in to GitHub (`gh auth status`).

1. In the main checkout (`~/src/poc-sailingsim`, always on `main`): `git status --porcelain` must print nothing (never leave changes in main; if it is not clean, stop and tell Yoeun what is there). Then `git pull --ff-only origin main`. Then `python3 tools/next_ticket.py`: it prints the next buildable ticket as `<issue> <title>` (`--all` shows every open ticket and why it waits). If it prints nothing, stop and tell Yoeun nothing is buildable.
2. Claim it: `gh issue edit <issue> --add-label "in progress"` and `gh issue comment <issue> --body "Started by <which session: Mac orchestrator, or the thread name>"`.
3. Work in a git worktree, never in the main checkout (Yoeun, 2026-12-05): `git worktree add ../poc-sailingsim-wt/issue-<issue>-short-name -b issue/<issue>-short-name main` (`<issue>` is the GitHub issue number) and `cd` into it. Run `godot --headless --path . --import` once there (each worktree has its own `.godot/` cache).
4. Work through the ticket's **Steps** in order, inside the worktree. Commit as often as you like on the branch.
5. Run `tools/check.sh` (the full check: everything in parallel, ≈ 5 min; logs in `tests/out/check/`). It must end in `CHECK PASSED`, with no warnings from gdlint and no failing tests. While working, `tools/check.sh --changed` runs only what the branch's changes can affect (rules in `tools/check_map.txt`; it ends in `CHECK PASSED (changed only)`); it never replaces the full check before the merge. `--jobs N` (or `CHECK_JOBS`) limits the parallel Godot processes. A new GUT test file goes into a shard list at the top of `tools/check.sh` (unlisted files still run, with a warning).
6. If the ticket has a **Quality gates** section, run `tools/quality.sh <scenarios named in the ticket>` (the judge step uses the `claude` CLI and your existing Claude login; no API key). The gate must pass. If it fails, read `tests/quality/out/report.html` (metrics and judge reasons), change the tuning knobs the ticket names or fix the code, and run it again. After 5 failed rounds, stop: commit the work on the branch and push the branch (`git push -u origin issue/<issue>-short-name`) so it is kept, write what is failing as a comment on the issue (start it with `Blocked:` and name the branch), swap the labels (`gh issue edit <issue> --remove-label "in progress" --add-label blocked`), remove the worktree, and go to step 1.
7. Tick every box in the ticket's **Done when** list.
8. If you changed the spec (a ticket that was wrong or incomplete), edit the issue body and comment what changed; Build notes for later tickets go in an issue comment headed `Build notes`.
9. Back in the main checkout: `git pull --ff-only origin main`, then `git merge --squash issue/<issue>-short-name && git commit -m "<Ticket title> (#<issue>)" -m "Closes #<issue>"`. Then clean up: `git worktree remove ../poc-sailingsim-wt/issue-<issue>-short-name`, `git branch -D issue/<issue>-short-name`, `git worktree prune`. Never leave a merged worktree or branch behind. Finally run `godot --headless --path . --import` in the main checkout, so its `.godot/` class and import cache knows the merged scripts and assets (otherwise running from source in main fails with "Could not find type …").
10. Push `main` right after the squash merge: `git push origin main`. The `Closes #<issue>` line closes the issue. If the push is rejected because `origin/main` moved, run `git pull --rebase origin main` (it only replays your own unpushed squash commit) and push again; never force-push. Only the session that merged pushes, only `main` (and a blocked ticket's branch, step 6). No GitHub Actions.
11. Go back to step 1 for the next ticket, unless Yoeun asked for only one. Stop when nothing is buildable.

## Running many tickets in one session (orchestrator)

When asked to build several tickets, the main session is only an orchestrator, so its context stays small: it never reads ticket bodies or code itself. Loop: do steps 1 and 2; then launch ONE subagent (Agent tool, general-purpose) with the prompt "Build GitHub issue #<issue> (its body is the spec: `gh issue view <issue> --repo yoeun/poc-sailingsim`) following plans/issues/README.md steps 3 to 10 exactly: own worktree, tools/check.sh, tools/quality.sh if the ticket has quality gates, squash-merge into main with `Closes #<issue>`, push main, remove the worktree and branch. Reply in at most 8 lines: merged or blocked, what changed, anything the next tickets should know." Wait for it; confirm with `git log --oneline -1`, `git worktree list` and `gh issue view <issue>` that it merged, cleaned up and closed the issue (if blocked, check the issue's `Blocked:` comment and labels). Then the next ticket. One ticket at a time, because each merges into `main`.

### Rules every build subagent gets (learned 2026-12-05 to 12-10)

Put these in each build subagent's prompt, with the Notes / Build notes of the tickets it depends on that matter:

- Never run `tools/quality.sh --accept`: only Yoeun accepts baselines. Report which baselines changed or need a first accept (also in the closing issue comment).
- Godot is `/Applications/Godot.app/Contents/MacOS/Godot`. macOS has no `timeout` command. Never open the Godot editor. If a Godot run rewrites `project.godot` unintentionally, restore it.
- New GUT test files go into a shard list at the top of `tools/check.sh`. `boat/autopilot.gd` is at the gdlint line limit (1200): new auto-sail code goes in separate files (`auto_*.gd`).
- Known non-gating failures and flakes: `triangle_06` (light air), `triangle_23` (storm beat, #10), `test_seabed_real` 2 s limit under load, the FFT water-height test, a save-timestamp test; `gut_lessons_c` can take ~11 min under load. Rerun before blaming the change.
- Windowed quality renders compete with Yoeun's game window for the GPU; headless checks are fine. Run Godot only inside the ticket's worktree, except the final import in main.
- Leave no Godot, check or polling process running when reporting (a hung GUT run once spun 39 min in a deleted worktree: `lsof -p <pid> -d cwd`).
- Never touch other sessions' worktrees and branches (`plans/*`, e.g. `../poc-sailingsim-wt/plans-1950s-era`). Never edit `poc/`.
- Parked, unmerged branches: `issue/75-art-first-person` (#6, Yoeun's choice), `issue/101-leg-encounters` (#17, waits on #27), `issue/115-art-marine-mammals` (#27, blocked on a Wildlife gate decision for Yoeun). Don't delete them; a resumed ticket continues from its branch. These three keep their old-number names; new branches use the issue number.
- A ticket blocked by its quality gate: the `## Blocked` note goes into the issue body (the spec) plus a comment; `in progress` off, `blocked` on.
- Commit messages end with the Co-Authored-By (and Claude-Session, if given) trailer lines from the session's attribution.

After each merge the orchestrator verifies: `git log --oneline -1`, `git worktree list`, `git branch`, `ls ../poc-sailingsim-wt/`, `git status --porcelain` empty, `git rev-list --left-right --count main...origin/main` is `0 0`, the issue is closed, and no Godot process of ours is left (other projects' Godot processes, e.g. poc-village, are not ours).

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

## Done tickets (archive)

Tickets finished before the backlog moved to GitHub issues on 2026-12-10. Open tickets (todo, in progress, blocked) are GitHub issues now; see "Where the backlog lives" above. This table is not updated any more.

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
| 93 | [Fix: overlapping chart labels and a pill off the screen edge](93-hud-overlaps.md) | M3 Islands and navigation | 20, 21, 37, 52, 66 | done |
| 94 | [Fix: docking scenario fails the horizon image check](94-docking-horizon-check.md) | M4 Cargo loop | 23, 52, 58, 66, 68 | done |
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
| 57 | [Learn framework, progress file, logbook screen](57-learn-framework.md) | M12 Learn mode | 08, 33, 51 | done |
| 58 | [Manual docking, slips and moorings](58-manual-docking.md) | M12 Learn mode | 06, 18, 65, 57 | done |
| 59 | [Crew command wheel](59-command-wheel.md) | M12 Learn mode | 57 | done |
| 60 | [Boat systems](60-boat-systems.md) | M12 Learn mode | 50, 42, 57 | done |
| 61 | [Emergencies](61-emergencies.md) | M12 Learn mode | 56, 60 | done |
| 62 | [Fog and sound signals](62-fog-signals.md) | M12 Learn mode | 13, 36, 57, 59 | done |
| 63 | [Quiz system and question banks](63-quiz.md) | M12 Learn mode | 57, 40 | done |
| 64 | [Keelboat and Coastal Cruising lesson content](64-lesson-content.md) | M12 Learn mode | 34–42, 57–63 | done |

Milestone M11 (v2 real-world sailing, issues 46–49) is not ticketed yet; it stays out of v1.

