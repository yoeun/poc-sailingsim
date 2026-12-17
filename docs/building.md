# Building tickets

Every ticket is a GitHub issue whose body is the complete spec and the source of truth (Yoeun, 2026-12-10). Read it with `gh issue view <issue> --repo yoeun/poc-sailingsim`. Build exactly what it says. If it is wrong, incomplete or contradicts another ticket, edit the issue body (`gh issue edit <issue> --body-file ...`) and add a comment saying what changed and why; never guess silently. A ticket has no file in the repo: a planning session may draft a spec in a scratch file, but once Yoeun approves it the issue holds the whole spec and the draft is not kept up to date.

The design source these tickets were written from is the "Sailing sim requirements" doc, Implementation spec tab (https://claude.ai/artifact/8Fk33xrnFQeYg7o4gKJdib). You never need to open it: every rule you need is copied into the ticket.

## Where the backlog lives (Yoeun, 2026-12-10)

Tickets are GitHub issues in `yoeun/poc-sailingsim` titled with plain words (`<Ticket title>`, no number prefix): https://github.com/yoeun/poc-sailingsim/issues?q=is%3Aopen. The issue body holds the full spec, so Mac and cloud sessions plan and build from the same place.

- Status is labels: `in progress` (a session claimed it), `blocked` (reason in a comment), `needs design` (no spec yet). Done = the issue is closed.
- Priority is labels named exactly `P0` (now), `P1` (next), `P2` (later). Yoeun sets them. Use only the labels listed here (`in progress`, `blocked`, `needs design`, `P0`-`P2`); never create, rename or delete labels. `blocked` is only for something outside GitHub (a failed gate, missing hardware); waiting on another issue is a blocked-by link.
- Dependencies are GitHub's native "blocked by" links: an issue is buildable only when every issue it is blocked by is closed. Add them with `gh api -X POST repos/yoeun/poc-sailingsim/issues/<N>/dependencies/blocked_by -F issue_id=<blocking issue's id, not its number>`. `tools/next_ticket.py` reads the links.
- A ticket's only number is its GitHub issue number: write `#N` in comments, docs, commits and credits (Yoeun, 2026-12-10). The tickets that were numbered before the move (a `T` prefix, or the word "ticket" followed by a number) were imported as closed issues and every old number was replaced by its `#N`; `tools/ticket_refs.py` carries the old-number table for the parked branches that still need converting. Never give a ticket a new number of any other kind.
- Never commit status changes on `main`: status lives in the issue's labels and state.
- New ticket (planning sessions): draft the spec anywhere, and once Yoeun approves it create the issue with the complete spec as its body (title `<Ticket title>` in plain words, no number prefix; a P label, `needs design` until the body is complete) and add its blocked-by links. The body's first line is: "> **This issue is the spec and the source of truth.** Dependencies are this issue's GitHub **blocked by** links. Build it by following docs/building.md."

## How to build a ticket (Claude Code, Sonnet)

`gh` must be logged in to GitHub (`gh auth status`).

1. In the main checkout (`~/src/poc-sailingsim`, always on `main`): `git status --porcelain` must print nothing (never leave changes in main; if it is not clean, stop and tell Yoeun what is there). Then `git pull --ff-only origin main`. Then `python3 tools/next_ticket.py`: it prints the next buildable ticket as `<issue> <title>` (`--all` shows every open ticket and why it waits). If it prints nothing, stop and tell Yoeun nothing is buildable.
2. Claim it: `gh issue edit <issue> --add-label "in progress"` and `gh issue comment <issue> --body "Started by <which session: Mac orchestrator, or the thread name>"`.
3. Work in a git worktree, never in the main checkout (Yoeun, 2026-12-05): `git worktree add ../poc-sailingsim-wt/issue-<issue>-short-name -b issue/<issue>-short-name main` (`<issue>` is the GitHub issue number) and `cd` into it. Run `godot --headless --path . --import` once there (each worktree has its own `.godot/` cache).
4. Work through the ticket's **Steps** in order, inside the worktree. Commit as often as you like on the branch. Follow Tests in `CLAUDE.md`, even if the ticket asks for more: at most 3 new simulation or World tests (about 20 s together; more needs Yoeun's OK), and unit tests only where nothing else covers them.
5. Run `tools/check.sh` once, after bringing `main` into the branch (`git merge main`). By default it runs only what the branch's changes can affect (rules in `tools/check_map.txt`; logs in `tests/out/check/`) and should take under 5 minutes. It must end in `CHECK PASSED (changed only)`, with no warnings from gdlint and no failing tests. `tools/check.sh --full` runs everything except the lesson playthroughs, in under 10 minutes; use it only when the ticket changes the check itself (`tools/check.sh`, `tools/check_map.txt`, GUT) or upgrades Godot. `tools/check.sh --lessons` runs only the lesson playthroughs (with `--full`: everything); the default check runs them when a lesson file changes. `--jobs N` (or `CHECK_JOBS`) limits the parallel Godot processes. A new GUT test file goes into a shard list at the top of `tools/check.sh` (unlisted files still run, with a warning), and a new script that many tests mention needs a rule in `tools/check_map.txt` (#130). `tools/check.sh <commit>` compares with that commit instead of `main`.
6. If the ticket has a **Quality gates** section, run `tools/quality.sh <scenarios named in the ticket>` (the judge step uses the `claude` CLI and your existing Claude login; no API key). The gate must pass. If it fails, read `tests/quality/out/report.html` (metrics and judge reasons), change the tuning knobs the ticket names or fix the code, and run it again. After 5 failed rounds, stop: commit the work on the branch and push the branch (`git push -u origin issue/<issue>-short-name`) so it is kept, write what is failing as a comment on the issue (start it with `Blocked:` and name the branch), swap the labels (`gh issue edit <issue> --remove-label "in progress" --add-label blocked`), remove the worktree, and go to step 1.
7. Tick every box in the ticket's **Done when** list.
8. If you changed the spec (a ticket that was wrong or incomplete), edit the issue body and comment what changed; Build notes for later tickets go in an issue comment headed `Build notes`.
9. Back in the main checkout: `git pull --ff-only origin main`, then `git merge --squash issue/<issue>-short-name && git commit -m "<Ticket title> (#<issue>)" -m "Closes #<issue>"`. Then clean up: `git worktree remove ../poc-sailingsim-wt/issue-<issue>-short-name`, `git branch -D issue/<issue>-short-name`, `git worktree prune`. Never leave a merged worktree or branch behind. Finally run `godot --headless --path . --import` in the main checkout, so its `.godot/` class and import cache knows the merged scripts and assets (otherwise running from source in main fails with "Could not find type …").
10. Push `main` right after the squash merge: `git push origin main`. The `Closes #<issue>` line closes the issue. If the push is rejected because `origin/main` moved, run `git pull --rebase origin main` (it only replays your own unpushed squash commit) and push again; never force-push. Only the session that merged pushes, only `main` (and a blocked ticket's branch, step 6). No GitHub Actions.
11. Go back to step 1 for the next ticket, unless Yoeun asked for only one. Stop when nothing is buildable.

## Running many tickets in one session (orchestrator)

When asked to build several tickets, the main session is only an orchestrator, so its context stays small: it never reads ticket bodies or code itself. Loop: do steps 1 and 2; then launch ONE subagent (Agent tool, general-purpose) with the prompt "Build GitHub issue #<issue> (its body is the spec: `gh issue view <issue> --repo yoeun/poc-sailingsim`) following docs/building.md steps 3 to 10 exactly: own worktree, tools/check.sh (the default, changed-only check), tools/quality.sh if the ticket has quality gates, squash-merge into main with `Closes #<issue>`, push main, remove the worktree and branch. Reply in at most 8 lines: merged or blocked, what changed, anything the next tickets should know." Wait for it; confirm with `git log --oneline -1`, `git worktree list` and `gh issue view <issue>` that it merged, cleaned up and closed the issue (if blocked, check the issue's `Blocked:` comment and labels). Then the next ticket. One ticket at a time, because each merges into `main`.

### Rules every build subagent gets (learned 2026-12-05 to 12-10)

Put these in each build subagent's prompt, with the Notes / Build notes of the tickets it depends on that matter:

- Never run `tools/quality.sh --accept`: only Yoeun accepts baselines. Report which baselines changed or need a first accept (also in the closing issue comment).
- Godot is `/Applications/Godot.app/Contents/MacOS/Godot`. macOS has no `timeout` command. Never open the Godot editor. If a Godot run rewrites `project.godot` unintentionally, restore it.
- Tests follow Tests in `CLAUDE.md`: at most 3 new simulation or World tests per ticket (about 20 s together), unit tests only where nothing else covers them. Report how many of each kind were added, what each simulation or World test catches, and how long each takes.
- New GUT test files go into a shard list at the top of `tools/check.sh`. `boat/autopilot.gd` is at the gdlint line limit (1200): new auto-sail code goes in separate files (`auto_*.gd`).
- Known non-gating failures and flakes: `triangle_06` (light air), `triangle_23` (storm beat, #10), `test_seabed_real` 2 s limit under load, the FFT water-height test, a save-timestamp test; the lesson jobs take about 5 min. Rerun before blaming the change.
- Windowed quality renders compete with Yoeun's game window for the GPU; headless checks are fine. Run Godot only inside the ticket's worktree, except the final import in main.
- Leave no Godot, check or polling process running when reporting (a hung GUT run once spun 39 min in a deleted worktree: `lsof -p <pid> -d cwd`).
- Never touch other sessions' worktrees and branches (`plans/*`, e.g. `../poc-sailingsim-wt/plans-1950s-era`). Never edit `poc/`.
- Parked, unmerged branch: `issue/75-art-first-person` (#6, Yoeun's choice). Don't delete it; a resumed ticket continues from its branch. It keeps its old-number name; new branches use the issue number.
- A ticket blocked by its quality gate: the `## Blocked` note goes into the issue body (the spec) plus a comment; `in progress` off, `blocked` on.
- IDs are GitHub issue numbers only, written `#N`; in quality data `requires_issue`, `issues`, target `issue`, rubric `(#N)`. `tools/tests/test_no_ticket_numbers.py` enforces it.
- Commit messages end with the Co-Authored-By (and Claude-Session, if given) trailer lines from the session's attribution.

After each merge the orchestrator verifies: `git log --oneline -1`, `git worktree list`, `git branch`, `ls ../poc-sailingsim-wt/`, `git status --porcelain` empty, `git rev-list --left-right --count main...origin/main` is `0 0`, the issue is closed, and no Godot process of ours is left (other projects' Godot processes, e.g. poc-village, are not ours).

Reference files for tickets live in `docs/ref/` (approved HUD mockup images, a Python check of the boat model). They are inputs, not code to ship.

Rules that apply to every ticket:

- Godot 4.7, GDScript only, static typing everywhere (`var x: float`, typed arrays, typed function signatures).
- SI units in code (m, s, kg, N, rad, m/s). Convert only in UI. 1 kn = 0.514444 m/s, 1 nm = 1852 m.
- Axes: Y up, sea level y = 0, north = −Z, east = +X. Headings: radians, 0 = north, clockwise positive. Wind direction = where the wind blows FROM. Boat frame: u forward, w starboard; positive rudder, boom, heel and wind angles mean starboard.
- Every player-facing string goes through `tr()` with a key in `data/text/en.csv` (English only in v1).
- Never read `Time` or `Engine.get_ticks_*` for game logic; use `Clock` (#33).
- Never hard-code a tunable number that a ticket puts in a `.tres` config; read it from that config.
- No Godot rigid bodies or physics engine collisions for the boat; all boat motion is our own integration.
- The PoC is kept in `poc/` (ignored by Godot). You may read it for look and feel; do not import from it.
- Format with `gdformat`, lint with `gdlint` (config in `.gdlintrc`).

