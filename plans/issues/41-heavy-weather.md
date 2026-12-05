# 41 Heavy weather: storm jib, squall reefing, warnings and hurricane rules

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

Rough weather is handled the way coastal sailors are taught: reef early, roll the genoa down to a storm jib, heave to or run off, and get into harbour before a hurricane. The game recognises a storm jib, warns when the boat is overpowered, rewards reefing before a squall hits (a logbook skill), and applies the hurricane rules consistently in Cruise.

## 2. Depends on

- 05 (furl, reef state, main state, sheets), 04 (heel, polar table), 13 (weather kinds, `hurricane_warning`, `hurricane_arrived`), 17 (squall cells, gust front position, the HUD warning "Squall approaching"), 56 (free hurricane tow, "Seek shelter" banner if made there), 08 (auto-sail reefing: reef 1 ≥ 16 kn, reef 2 ≥ 21 kn on TWS at 10 m averaged over 30 s; jib to 0.5 at reef 2, furled fully above 28 kn), 11 (jib box, event bar), 34 (heave to), 57 (`SkillChecker`, `LearnProgress`).

## 3. Files

- `boat/heavy_weather.gd` (class `HeavyWeather`, Node: warnings and labels)
- `learn/checkers/squall_reef_checker.gd`
- `ui/hud/jib_box.gd` ("Storm jib" label)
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

- [ ] Tests and the gates pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#41 Heavy weather".
