# 112 Period gear: radiotelephone, barometer, radio direction finder and brass lamps

Milestone: M15 Two eras · Status: see README

## 1. Goal

The 1950s game (110) has no radar, AIS or chart forecasts at sea. In the period, a skipper got the weather from a radio broadcast and a barometer, and fixed his position from radio beacons and bearings. This ticket adds that gear as upgrades in ticket 97's system, listed only in the postwar era. 97's modern gear stays exactly as it is and stays modern-only.

The radiotelephone matters beyond navigation: the story system (later) uses it for radio calls, such as a medical run in a storm. This ticket only adds the radio and its broadcasts.

## 2. Depends on

- 110 (eras), 96 and 97 (`Upgrade`, `effects`, `BoatUpgrades.effect`, mesh builders, Boatyard Upgrades section), 111 (Classic 30 mount points), 40 (forecasts, the forecast board and the chart's forecast), 13 (`WeatherPlan`), 41 (hurricane warnings), 21 and 38 (full chart, chart plotting), 66 and 37 (lighthouses, `MarkData`, `MarkInfo`), 30 (navigation lights), 60 (`BoatSystems` breakers), 26 (audio), 68 (quality).

## 3. Files

- `data/upgrades/radiotelephone.tres`, `barometer.tres`, `rdf.tres`, `searchlight_brass.tres`; mesh builders in `boat/upgrades/`; text keys
- `sim/era.gd`: two new fields (section 4); `data/eras/modern.tres` keeps the defaults (no change in behaviour); `data/eras/postwar.tres` sets them and lists the four upgrades, with `searchlight_brass` replacing `searchlight`
- Forecast (40): `ForecastBoard` / the chart forecast read `Game.era.forecast_at_sea`
- New `ui/hud/baro_box.gd` (`class_name BaroBox`, `HudBox`)
- New `world/weather/barometer.gd` (`class_name Barometer`, RefCounted: pressure from the weather plan)
- `world/region/mark_data.gd`: `radio_beacon: bool = false`, `beacon_name: String = ""` (appended; saved ints unaffected); one lighthouse per region set as a beacon in `data/regions/tropical.tres` and `northwest.tres` (marks only, no re-bake of images)
- New `ui/chart/rdf_layer.gd` (full chart layer)
- Navigation lights (30): lamp colour and glow from `Game.era.lamp_style`
- `data/text/en.csv`, `tests/test_period_gear.gd` (shard list and check map)

## 4. Interfaces

```gdscript
# sim/era.gd (added)
@export var forecast_at_sea: StringName = &""   # "" = the chart forecast always shows (modern); &"radio" = only with that effect
@export var lamp_style: StringName = &"electric" # &"electric" or &"kerosene"
```

- New effect ids read through `BoatUpgrades.effect` (97): `radio`, `barometer`, `rdf`. The brass searchlight uses 97's existing searchlight effect.
- `Barometer.pressure_hpa(game_h: float) -> float`, `Barometer.trend_hpa_3h() -> float` (pressure in 3 game hours minus now).

## 5. Behaviour

### Gear catalogue (Classic 30 prices)

| id | Seen on the boat | Price | Effect |
|---|---|---|---|
| `radiotelephone` | A whip antenna on the stern, a cable up the backstay, and a grey set with a round dial on the cabin bulkhead (first-person close LOD) | $900 | `radio`: forecasts and coast-station broadcasts at sea (below). Needs the `instruments` breaker (60). |
| `barometer` | A round brass barometer on the bulkhead beside the radio | $120 | `barometer`: the HUD baro box (below). No power needed. |
| `rdf` | A small loop antenna on the cabin top and a direction-finder set below | $650 | `rdf`: bearing lines to radio beacons on the full chart (below). Needs the `instruments` breaker. |
| `searchlight_brass` | A brass searchlight on the cabin top, forward | $150 | 97's searchlight effect, with a warmer, slightly yellow beam |

All four fit the Classic 30 (and any later 1950s boat). None fit modern boats, and the postwar era does not list radar, AIS, the bow thruster, electric winches or lazy jacks.

### Forecasts in the 1950s game

- With `forecast_at_sea` `&"radio"`, the chart's forecast panel shows only while the boat is docked or inside a dock zone (23), or when the `radio` effect is fitted and powered.
- With the radio, the chart's forecast comes from **scheduled broadcasts** at 06:00 and 18:00 game time. Between broadcasts the panel keeps the last one, labelled "From the 18:00 broadcast". A broadcast time also shows a caption "Coast radio: weather broadcast" and plays a short radio crackle (26).
- Hurricane warnings (41) still come at least 24 hours ahead: at a dock always, at sea only with the radio. Without a radio at sea, the first sign is the barometer and the sky.
- The forecast board at every harbour (40) is unchanged.

### Barometer

- Pressure comes from the weather plan (13): each weather kind has a nominal pressure (sun 1020, partly cloudy 1016, cloudy 1012, rain 1006, stormy 996, hurricane 960 hPa; tunables in `data/weather` or the weather config). The value shown is the plan's pressure **3 game hours ahead** blended 50/50 with now, so the needle falls **before** the weather turns, plus a slow ±0.5 hPa wobble.
- The baro box (top-right HUD slot, under the clock pill) shows `1009 mb` and a trend word: "steady" (change under 1 mb in 3 h), "falling" or "rising" (1–3 mb), "falling fast" (over 3 mb, text in the HUD's warning colour). Hidden without the `barometer` effect.

### Radio direction finder

- One lighthouse per region is a radio beacon (Calder: the Port Calder light; Northern Sound: the Harlow light; pick the most central lighthouse if those names differ). The mark info card (37) says "Radio beacon".
- With `rdf` fitted and powered, the full chart shows a thin line from the boat toward each beacon within 50 nm, labelled with the beacon's name and its magnetic bearing, with a random error of up to ±3° (seeded, `Game.RNG_PLOT`, a new draw every 30 real seconds). Bearings can be plotted with the chart plotting tools (38) to fix the boat's position, as a hand-bearing compass bearing can.

### Lamps

- `lamp_style` `&"kerosene"` (postwar): own and AI navigation lights (30) burn warm (white lights tinted toward #ffd9a0; red and green slightly deeper), with a small flicker in their glow and about 20% less glow size. Light arcs, colours by role and visibility rules are unchanged. `&"electric"` keeps today's look.

## 6. Steps

1. `Era` fields and both era files. 2. Upgrade data, meshes and Boatyard listing. 3. Forecast gating and broadcasts. 4. `Barometer` and `BaroBox`. 5. Beacon marks, RDF layer. 6. Kerosene lamp look. 7. Tests and quality.

## 7. Tests

- Modern era: the chart forecast shows at sea exactly as before; lights unchanged (existing tests pass untouched).
- Postwar era: no chart forecast at sea without a radio; with a radio it updates only at 06:00 and 18:00; hurricane warnings reach the boat at sea only with the radio.
- `Barometer`: falling before a plan's rain or storm block, rising after; trend words at the boundaries.
- RDF: lines only within 50 nm, only with power, bearing error within ±3°.
- The postwar Boatyard lists the four period items and none of 97's modern gear.

## 8. Quality gates

New scenario `period_gear` (postwar era, Classic 30 with all four items, dusk into night with rain arriving): stills of the HUD with the baro box falling, the full chart with RDF lines and a broadcast label, and the boat at night with kerosene lights. Judge **HUD** at least 4 and **Boat details** at least 3; no image check fails. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- Story radio calls (the story system). Talking on the radio. Loran or sextant navigation. A period echo sounder (the HUD depth readout stays as a game convenience in both eras).

## 10. Done when

- [ ] The four period items work in the 1950s game, and the modern game is unchanged.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#112 Period gear: radiotelephone, barometer, radio direction finder and brass lamps".
