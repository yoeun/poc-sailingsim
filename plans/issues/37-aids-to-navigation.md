# 37 Aids to navigation: channels and the red-right-returning check

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

The marks built in ticket 66 become something the game understands: each marked channel knows its order and which way is "returning" from sea. As the boat passes each lateral mark, the game knows whether it went by on the correct side, warns in Cruise if not, ticks the logbook when a whole channel is run correctly, and gives Learn lessons K6 and C3 the same checker. Snapping to a mark on the chart shows what it is and what it means.

## 2. Depends on

- 66 (`MarkData` marks, lateral marks at passes, harbour approaches and Port Calder's entrance, light characteristics), 54 (`RegionData.marks`, bake tool), 21 (chart cursor snapping and the info panel), 04 (boat position, heading, velocity), 11 (event bar), 57 (`SkillChecker`, `LearnProgress`).

## 3. Files

- `world/region/mark_data.gd` (add `@export var channel_id: StringName` and `@export var channel_order: int` (1 = seaward end, increasing toward harbour))
- `world/marks/mark_placer.gd` (66's placer fills `channel_id` and `channel_order`; re-bake the tropical region)
- `sim/channels.gd` (class `Channels`, static): channel lookup, side tests
- `learn/checkers/channel_checker.gd` (class `ChannelChecker` extends `SkillChecker`)
- `ui/chart/mark_info.gd` (text for the chart info panel)
- `tests/test_channels.gd`

## 4. Interfaces

```gdscript
class_name Channels extends RefCounted
static func channel_marks(id: StringName) -> Array[MarkData]          # sorted by channel_order
static func correct_side(mark: MarkData, returning: bool) -> int      # +1 = keep the mark to starboard, −1 = to port
static func pass_side(mark_pos: Vector2, boat_pos: Vector2, boat_heading: float) -> int   # +1 if the mark is on the boat's starboard side
```

```gdscript
class_name ChannelChecker extends SkillChecker
signal mark_passed(mark: MarkData, correct: bool)
var channel_id: StringName         # empty = watch every channel (Cruise)
```

## 5. Behaviour

- **Channels** (tropical): `blue_lagoon_pass`, `turtle_reef_pass`, `port_calder_entrance`, and one `<island>_approach` per harbour island; each holds its lateral marks (red nuns, green cans) with `channel_order` from seaward (1) inward. Safe-water buoys and isolated-danger marks are not lateral and are ignored by the side check.
- **Returning** = moving in increasing `channel_order` (from sea toward the harbour or lagoon). Red right returning (IALA region B, as used in the Americas and the Caribbean): a red mark must be kept to starboard when returning and to port when leaving; green the opposite.
- **Passing a mark:** a mark counts as passed when the boat comes within 60 m of it and then its relative bearing crosses the beam (from forward of the beam to abaft it). The side is `pass_side` at that moment. Direction (returning or leaving) is decided by the boat's velocity relative to the channel line (from mark order n to n+1).
- **Cruise feedback:** when hand sailing or motoring (auto-sail off), passing a lateral mark on the wrong side shows "Wrong side of the red nun 2: keep red to starboard when returning" (warning). Under auto-sail nothing is shown (auto-sail follows channel routes; add a test that its routes always pass marks correctly — ticket 08's route through passes uses the channel centre).
- **Logbook rule** (spec 34.1 K6/C3): run a whole marked channel (every lateral mark of one channel passed, in order, in one direction) by hand with every mark on its correct side → `LearnProgress.tick_skill(&"channel")`.
- **Learn:** K6 and C3 (ticket 64) use `ChannelChecker` with a `channel_id`, failing on the first wrong side.
- **Chart info** (21's info panel when snapped to a mark): kind, number or name, light characteristic in words ("Red nun 2 · Fl R 4s: flashes red every 4 seconds · Keep to starboard when returning from sea"); safe water: "Safe water: open water all round; often marks the start of a channel"; isolated danger: "Isolated danger: a hazard here; pass well clear"; lighthouse: "Lighthouse · Fl W 10s · range 12 nm".

## 6. Steps

1. `MarkData` fields; placer; re-bake. 2. `Channels` side logic with tests. 3. `ChannelChecker`, Cruise feedback, logbook. 4. Chart info text. 5. Tests.

## 7. Tests

`tests/test_channels.gd`:
- Entering Blue Lagoon's pass along the centreline: every red mark is passed to starboard, each `mark_passed` correct; leaving: reds to port, correct.
- A path that leaves red nun 2 to port while returning → one incorrect pass and the Cruise warning (hand sailing).
- The logbook ticks after a correct full run of `port_calder_entrance` by hand; not after a partial run; not under auto-sail.
- Auto-sail's routes through both passes and the marina entrance pass every mark on its correct side.
- `correct_side` truth table for red/green × returning/leaving.

## 8. Quality gates

None visual beyond 66. Behaviour: `region_tour` (54) reports all passes correct.

## 9. Out of scope

- The mark quiz (K6): 63/64. Lights themselves: 66.

## 10. Done when

- [x] Tests pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#37 Aids to navigation".

## Notes from the build (ticket 37)

- **Ticket corrections.** (1) Auto-sail had no channel routes (ticket 08 steers straight at the destination and only dodges shallow water), so "its routes through passes use the channel centre" was not true. Added: `Channels.route_via(from, to)` and `boat/auto_channel.gd` (`AutoChannel`, `Autopilot.via`): a leg that would cross a channel's gates (each extended 60 m past its marks) goes lead-in point (60 m before the first gate), each gate's centre, lead-out point (60 m past the last, unless the destination is nearer); a waypoint is dropped once the boat is across the line through it. Within 100 m of the channel's waypoints auto-sail steers straight down the centreline (no tacks or gybes) and motors (`AutoConfig.channel_throttle`, 0.66) when the leg is closer to the wind than `upwind_limit_deg`: beating or gybing in a 44 m pass put marks on the wrong side and the boat on the reef. Saved with the autopilot (`via`). (2) Channel ids: `<atoll>_pass` (order 1 the outer pair, 2 the inner), `<marina>_entrance` and `<harbour island>_approach` (one pair, order 1), as `MarkPlacer.channel_id`. Northern Sound: `harlow_entrance` (generated) and the hand-listed pairs `cedar_approach`, `otter_approach`, `glacier_approach`, `inlet_narrows` (fields written into `data/regions/northwest.tres`). Both regions were re-baked; only the region files changed (no image changed). (3) "By hand" is HoveToChecker.by_hand (auto-sail off, or its helm handed over), as for heave-to. (4) Direction: the boat's velocity along the channel line from order n to n + 1 (the last pair: n − 1 to n); a one-pair channel uses the line square to its gate with the red mark to starboard.
- **Files.** `sim/channels.gd` (Channels: ids, channel_marks, lateral_marks, gates, inward, correct_side, pass_side, route_via; cached per loaded region), `learn/checkers/channel_checker.gd` (ChannelChecker: mark_passed, channel_run, passes, wrong, runs), `ui/chart/mark_info.gd` (MarkInfo.parts/text/light_words), `boat/auto_channel.gd`. `World.channels` is the Cruise checker (logbook mode, ticked in `_inner_step` after heavy weather; null in Learn, the attract scene and other modes). The full chart's info panel adds the snapped mark's light in words and its meaning under the usual lines (with a destination set, the mark's name too). Autopilot's save keys moved to `AutoNav.PILOT_SAVE_KEYS` and its buffer helpers to `AutoNav.push/mean` to keep autopilot.gd under the 1200-line lint limit.
- **Checker.** A mark is armed within 60 m and passed when it goes from forward of the beam to abaft (heading); forgotten beyond 80 m (it may be passed again). In logbook mode the checker never finishes: it keeps warning after the skill is ticked. A run counts when every lateral mark of one channel is passed pair by pair in one direction from the entry end, all correct and by hand; any other pass of that channel starts it again.
- **Quality:** new target `region_tour_marks_wrong` (ticket 37, max 0) from `region_tour.json` (`channel_passes`, `channel_wrong`, `channel_list`, from World.channels); region_tour now lists ticket 37. Result: target 1/1 (0 wrong), but the tour's legs stay outside every channel (0 marks passed: it stops off Blue Lagoon's pass), so the sailed checks are in `tests/test_channels.gd` instead (`test_auto_sail_sails_through_channels`: Blue Lagoon out on a run, Turtle Reef in and Port Calder in against the wind, 12 kn; an 18-case sweep of the three channels x 3 winds x in/out was clean: no grounding, no wrong side). The run reports a judge regression, Overall 4 -> 3 (twice, the second with `--reuse`), that is not this ticket's: with no channel on the route the tour sails exactly as on main, and the judge names the minimap's overlapping mark labels, a half-off-screen pill at the right edge, a faint far island and a plain top-down lagoon. The region_tour baseline (2026-12-05) predates ticket 66's atolls, marina and marks. **Needs Yoeun:** `tools/quality.sh region_tour --accept` to rebase it (or fix the minimap label overlap first).
- **For later tickets.** 64 (K6, C3): `ChannelChecker.new()`, set `channel_id` (e.g. `&"blue_lagoon_pass"`), `setup(world, {}, &"learn")`: the first wrong side on that channel fails with `SKILL_CHANNEL_FAIL` (args: mark, advice); a clean run by hand completes `channel_step`. Lesson starts can use `Channels.gates(id)` for the centreline. 42: Cruise's logbook rule is `World.channels` (skill `channel`). 63 (mark quiz): `MarkInfo.parts(m)` / `light_words(light)` give the words. 38 (plotting): `Channels.gates` gives gate centres and directions.
