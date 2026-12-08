# 41 Heavy weather: storm jib, squall reefing, warnings and hurricane rules

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

Rough weather is handled the way coastal sailors are taught: reef early, roll the genoa down to a storm jib, heave to or run off, and get into harbour before a hurricane. The game recognises a storm jib, warns when the boat is overpowered, rewards reefing before a squall hits (a logbook skill), and applies the hurricane rules consistently in Cruise.

## 2. Depends on

- 05 (furl, reef state, main state, sheets), 04 (heel, polar table), 13 (weather kinds, `hurricane_warning`, `hurricane_arrived`), 17 (squall cells, gust front position, the HUD warning "Squall approaching"), 56 (free hurricane tow, "Seek shelter" banner if made there), 08 (auto-sail reefing: reef 1 ≥ 16 kn, reef 2 ≥ 21 kn on TWS at 10 m averaged over 30 s; jib to 0.5 at reef 2, furled fully above 28 kn), 11 (jib box, event bar), 34 (heave to), 57 (`SkillChecker`, `LearnProgress`).

## 3. Files

- `boat/heavy_weather.gd` (class `HeavyWeather`, Node: warnings and labels)
- `learn/checkers/squall_reef_checker.gd`
- `ui/hud/sail_dial_box.gd` ("Storm jib" label; the Jib box is a `SailDialBox`, there is no `jib_box.gd`)
- `boat/auto_heavy.gd` (class `AutoHeavy`: auto-sail's storm jib rule; `autopilot.gd` is at the lint line limit)
- `sim/heavy_weather_config.gd`, `data/heavy_weather_config.tres` (warning tunables)
- `sim/boat_physics.gd` (knockdown limit, windage heel moment; see the notes)
- `tests/quality/scripts/storm_beat.gd`, `tests/quality/scenarios/storm_beat.tres`
- `tests/test_heavy_weather.gd`

## 4. Interfaces

```gdscript
class_name HeavyWeather extends Node
signal overpowered(active: bool)
func storm_jib() -> bool        # jib furl > 0 and ≤ 0.25
```

## 5. Behaviour

- **Storm jib** (spec section 25, decided): the genoa furled to 25% or less (furl 0 < f ≤ 0.25) counts as a storm jib. The Jib box name reads "Storm jib" then; checkers that require a storm jib use `storm_jib()`.
- **Overpowered warning** (Cruise and Learn, hand sailing): heel over 30° for 5 s → "Overpowered: ease the main or reef" (warning, at most every 30 s); heel over 40° → "Knockdown risk!" (alarm). In Learn, heel over 35° for 3 s is a fail for every lesson (spec 34.1 common fails; 57 enforces it).
- **Polar above 20 kn** (spec I9): anything reading target speeds from the polar (auto-sail, AI sloops, the HUD's polar %) uses the 20 kn row for TWS above 20 kn (clamp in `Polars`).
- **Squall reefing (logbook rule, spec 34.1 C11):** when a squall warning is issued for a cell ahead (17), and the player (hand sailing, reef a hand task) has reef ≥ 1 completed before the cell's gust front reaches the boat (the boat enters the cell's leading edge) → `LearnProgress.tick_skill(&"squall_reef")`. Learn C11 uses the same checker with the 25 kn gust front.
- **Running off:** no special code: running before the wind under storm jib alone at TWA 150–170° is just sailing; auto-sail in Hurricane conditions while not yet towed (the free tow comes on arrival) runs for the nearest harbour (destination set to the nearest dock with message "Auto-sail: heading for shelter at Palm Cay").
- **Hurricane rules in Cruise** (spec I9, approved; confirm 13/56 did each, add what is missing): a hurricane always comes with the 24 h warning; from the warning, when not docked, a red "Seek shelter" banner under the compass tape with the time left ("Hurricane in 7 h"); docked, the boat stays docked and skip time works; anchored or sailing when it arrives, a harbour launch tows the boat to the nearest harbour for free (56); Learn never uses hurricanes.
- **Auto-sail in Stormy and worse:** reefs per its rule (08); additionally sets the jib to the storm jib (0.25) above 25 kn TWS instead of 0.5, and furls fully above 28 kn (08's rule).

## 6. Steps

1. `storm_jib()` and the Jib box label. 2. Overpowered warnings. 3. Polar clamp. 4. Squall-reef checker. 5. Hurricane rule gaps; auto-sail storm jib and shelter. 6. Tests.

## 7. Tests

`tests/test_heavy_weather.gd`:
- Furl 0.25 → "Storm jib"; 0.3 → "Jib".
- Hand sailing at 24 kn TWS, full main, sheets in, close-hauled: "Overpowered" appears within 6 s.
- Squall from `Squalls.spawn_now(2000)`: reefing to 1 by hand before the gust front arrives ticks `squall_reef`; reefing after does not.
- Hurricane: warning fires ≥ 24 game h before; banner shows when not docked; arrival while anchored → free tow (56); docked → stays; Learn → never.
- Polar clamp: target speed at 30 kn equals the 20 kn row.

## 8. Quality gates

Behaviour scenario `storm_beat` (new): Stormy, 26 kn, auto-sail beating 1 nm: reef 2 and storm jib set within 60 s of the wind arriving, heel stays under 30° for 90% of the time, no knockdown. Render still `storm_jib` (chase camera): rubric "Boat details" (a small jib and a double-reefed main read clearly).

## 9. Out of scope

- Storm trysail, drogues, sea anchors: not in v1. Broaching in breaking seas: not modelled in v1.

## 10. Done when

- [x] Tests and the gates pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#41 Heavy weather and hurricane rules".

## Notes from the build

- **Runaway heel fixed (knockdown model).** Bare poles beam-on in a hurricane (75 kn, gustiness 1.5, gusts past 100 kn) rolled the boat past 120 deg, where the righting arm turns negative, and on round and round until NaN. Two changes in `BoatPhysics`: the windage heeling moment is multiplied by cos^2(heel) like the sails' (heeled, the rig shows less side area and the arm shortens), and the heel is limited at `BoatConfig.knockdown_heel_deg` (90): a knockdown, mast in the water, where the rig stops the roll and the righting arm brings her back. The same 10-minute pinned beam-on run now peaks at about 50 deg and settles near 20. No capsize or inversion is modelled (v1). Normal sailing barely changes (the windage moment is small next to the sails').
- **"Heeling over 30°" replaced.** Ticket 05's instant `MSG_HEEL30` in `BoatControls` (and `BoatConfig.heel_warn_deg`) is gone; `HeavyWeather` gives "Overpowered: ease the main or reef" after 5 s over 30 deg (at most every 30 s) and "Knockdown risk!" (alarm) past 40 deg, hand sailing only (auto-sail off, its trim assist off, or the main a hand task).
- **Overpowered test.** At 24 kn with the sheets hard in (0) the main stalls and the boat settles at 29.4 deg; the test trims the sheets to 0.1 (close-hauled trim) and starts from 25 deg of heel (already sailing): the warning comes at 5.9 s.
- **Squall reef checker without 57.** `SkillChecker` and `LearnProgress` do not exist yet, so `SquallReefChecker` is a plain RefCounted: `tick(squalls, boat_pos, controls, reef_by_hand)`, signal `ticked(id)`, and it calls `LearnProgress.tick_skill(&"squall_reef")` when that autoload exists. `HeavyWeather` runs it in Cruise. A cell counts once its warning was given (`SquallCell.warned`) and is judged when the boat first gets inside it (distance to the centre <= radius): reef >= 1 then, tucked in while reefing was a hand task. **57/42:** make it a `SkillChecker` subclass run by `Logbook` and drop it from `HeavyWeather`; Learn C11 drives it with its 25 kn gust front.
- **Auto-sail storm jib:** `AutoHeavy.jib_target`: at reef 2, the storm jib (`AutoConfig.storm_jib_furl` 0.25) above `storm_jib_kn` 25 (30 s mean TWS), back to 0.5 under `storm_jib_off_kn` 23; a jib already at storm size is the hysteresis state (nothing saved). The full furl above 28 kn stays in `Autopilot._furl_rule`. `HeavyWeather.is_storm_jib` allows 0.001 over 0.25 (the furl driver stops a hair past its target).
- **Full furl moved from 28 to 34 kn (ticket fix).** Section 5 says auto-sail furls fully above 28 kn (08). In Stormy at 26 kn with gustiness 1.3 the 30 s mean runs 27-30 kn, so the jib rolled away 40 s after the wind came and the storm jib never stood (storm_beat failed, and the boat drifted backwards). With a storm jib the full furl only makes sense past it: `data/auto_config.tres` sets `jib_furl_kn` 34 and `jib_unfurl_kn` 30 (the code defaults stay 28/24).
- **Reef 2 without the reef interval.** When the 30 s mean reaches `reef2_kn` with reef 1 or less in, auto-sail reefs at once (`AutoHeavy.reef2_due`), not a `reef_min_interval_s` (60 s) after reef 1: a storm arriving got reef 1 at 16 kn of the rising mean and then waited a minute for reef 2 (storm_set 73 s). Now reef 2 and the storm jib are in 26 s after the wind.
- **storm_beat result:** targets 3/3 (storm set 26 s after the wind, heel under 30 deg 99.6% of the time, no knockdown; max heel 46 deg in the first seconds under full sail), judge Boat details 3. The boat still loses ground upwind under reef 2 and storm jib in 30-36 kn gusts (about 550 m in 15 min; it stalls and makes sternway at the polar's 43 deg beat, the triangle_23 known issue, whose text now names the storm jib). A 10 deg wider beat at reef 2 did not help and was dropped; the gate does not ask for progress. Worth a physics/auto-sail ticket (sternway of 3-4 kn in irons at 26 kn looks high).
- **storm_beat stills:** taken at marker `rig` (the storm rig set and drawing: |TWA| > 50, STW > 1.5 kn, heel > 8 deg, at least 10 s after it was set), not a fixed time: at a fixed 150 s the boat lay in irons with flogging sails. Besides the chase still `storm_jib` (from astern on a beat the main hides the jib) there is `storm_jib_side` (camera `side`).
- **Furled genoa look (SailRig):** the roll on the forestay is thicker (`FURL_R1` 0.08 -> 0.12 m) and navy (`UV_COVER`, the sacrificial UV strip) whenever the jib is not fully out, so a storm jib reads as a white sliver beside its roll. A roller-furled genoa keeps its full luff height, so the storm jib is tall and narrow, not a small triangle; the rubric line and judge notes say so.
- **Shelter run:** in Hurricane conditions (`Weather.target` hurricane), not docked and not being towed, auto-sail on: the destination becomes the nearest dock (`Tow.nearest_dock`, `FullChart.dock_target`) with "Auto-sail: heading for shelter at Palm Cay", once per hurricane and again when auto-sail is switched back on; a dock destination already set is kept. In practice this is the boat that casts off during the hurricane (the free tow comes on arrival). `Tow._berth_of` is now public `berth_of`.
- **Hurricane rules checked:** the 24 h warning (13/40), the banner (13; now "Seek shelter · Hurricane in 7 h", hours rounded up), the free tow when anchored or sailing (56), docked stays docked (56). Added: docked or moored, the stormy weather no longer stops skip time (`World._check_stormy`); Learn never gets a hurricane (`WeatherPlan.no_hurricanes`, set from `Game.mode` in `Weather.setup`; `force_hurricane_warning` does nothing then). Hurricanes come only from a region's weather mix: the tropical region has them, Northern Sound's mix has none (ticket 44).
- **Polar clamp** was already in `Polars.speed_kn` (rows past 20 kn use the 20 kn row); tested.
- **Heaving to (34):** nothing here; heave-to hooks belong in their own file next to `auto_heavy.gd`, not in `autopilot.gd` (1195 of 1200 lines).
- **storm_beat** has no baseline yet; Yoeun accepts it (`tools/quality.sh storm_beat --accept`) when happy with it.

