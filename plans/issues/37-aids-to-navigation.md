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

- [ ] Tests pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#37 Aids to navigation".
