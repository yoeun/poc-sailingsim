# 110 Era sets: one codebase, a modern game and a 1950s game

Milestone: M15 Two eras · Status: see README

## 1. Goal

Yoeun (2026-12-09): the code must support two games. One is the **modern** game, today's Cruise and Learn: the ASA course and refresher with today's boats and gear. The other is a **1950s story game** set around 1957, with the feel of White Christmas and Elvis in Hawaii (Alaska and Hawaii both became states in 1959). Nothing modern is removed. The 1950s game gets a parallel set of period assets from tickets 111–114.

This ticket adds the switch. An `Era` data file lists what one game may show: its boats, upgrades and gear, goods, traffic per region, dock style, HUD skin, calendar year, and whether Learn mode exists. The game loads exactly one era at boot. With the `modern` era, the game behaves exactly as it does today: every existing test passes untouched and the quality baselines do not move.

Era data lives on the game side, not in `addons/sailing_core/` (103–105): the addon stays era-free. Catalogues (`BoatTypes`, the upgrade index from 96, the goods list in `data/economy.tres`, `TrafficFleet`) are **not** changed or tagged. Instead each `Era` lists the ids it allows, and every place that offers a choice filters through `Game.era`.

## 2. Depends on

- 105 (the sailing-core move is done, so file paths are final; where this ticket names a file that 103–105 moved, use its new path, as listed in `addons/sailing_core/README.md`).
- 86 (`BoatTypes`), 87 (`LiveryPalette`), 90 (Boatyard), 96 and 97 (upgrade index, `BoatType.standard_upgrades`), 98 (dinghy), 24 (economy, goods list), 36 (`TrafficFleet`, `RegionData.traffic`), 51 (main menu, New game), 53 (save slots), 25 (`SaveGame`, `SAVE_VERSION`), 67 (F4 panel), 31 (export presets).

## 3. Files

- New `sim/era.gd` (`class_name Era`, Resource) and `sim/eras.gd` (`class_name Eras`, Resource: the index, like `BoatTypes`)
- New `data/eras/index.tres`, `data/eras/modern.tres`, `data/eras/postwar.tres`
- `autoload/game.gd`: `Game.era` (loaded at boot, see 5) and `Game.era_id`
- `project.godot`: custom setting `game/era` = `"modern"`, with the feature override `game/era.postwar = "postwar"`
- `export_presets.cfg`: no new presets in this ticket (31 is blocked); a note in `docs/` on how a 1950s preset is made (feature tag `postwar`)
- Filters: Boatyard (90) boat list and Upgrades section (96/97/98), new-game start boat (86/51), market goods and contract goods (24), traffic fleet load (36), livery palette (87), main menu Learn item (51/57)
- `world/save/save_game.gd`: `era` in the save header, `SAVE_VERSION` bump with an upgrader that writes `"modern"` into older saves
- Slots screen (53): a slot from the other era shows greyed with "From the 1950s game" / "From the modern game" and cannot be loaded
- F4 debug panel (67): read-only line "Era: modern (2026)"
- `data/text/en.csv`: `ERA_MODERN`, `ERA_POSTWAR`, `SLOT_OTHER_ERA_MODERN`, `SLOT_OTHER_ERA_POSTWAR`
- `tests/test_eras.gd` (added to a shard list in `tools/check.sh`, rule in `tools/check_map.txt`)

## 4. Interfaces

```gdscript
class_name Era extends Resource
@export var id: StringName                      # &"modern" or &"postwar"
@export var name_key: String                    # ERA_MODERN / ERA_POSTWAR
@export var year: int = 2026                    # calendar year for any date text; postwar 1957
@export var learn_mode: bool = true             # main menu shows Learn; false in postwar
@export var boat_ids: Array[StringName] = []    # sold at the boatyard; empty = none sold
@export var start_boat_id: StringName = &"sloop32"
@export var upgrade_ids: Array[StringName] = [] # deck, canvas, stern and gear upgrades offered
@export var standard_upgrade_overrides: Dictionary = {}  # boat id -> Array[StringName]; replaces BoatType.standard_upgrades in this era
@export var good_ids: Array[StringName] = []    # goods that markets trade and contracts carry
@export var traffic: Dictionary = {}            # region id -> TrafficFleet; missing = RegionData.traffic
@export var livery_palette: LiveryPalette       # null = data/liveries/palette.tres
@export var dock_style: StringName = &"modern"  # read by 113
@export var hud_skin: Resource                  # HudSkin from 114; null = today's HudStyle colours

func allows_boat(id: StringName) -> bool
func allows_upgrade(id: StringName) -> bool
func allows_good(id: StringName) -> bool
func standard_upgrades(type: BoatType) -> Array[StringName]
func traffic_for(region: RegionData) -> Resource
```

- `Eras.load(id) -> Era` (asserts the id is in the index), `Eras.ids() -> Array[StringName]`.
- `Game.era: Era`, `Game.era_id: StringName`.

## 5. Behaviour

### Choosing the era at boot

`Game._ready()` picks the era id in this order, then loads it once; it never changes while the game runs:
1. A user argument after `--`: `--era=postwar` (for development and tests).
2. `ProjectSettings.get_setting("game/era")`, which an export preset with the custom feature `postwar` overrides to `"postwar"`.
3. Fallback `"modern"`.

An unknown id is an error at boot (push_error and fall back to modern), never a silent mix.

### The two era files

- `modern.tres`: year 2026, `learn_mode` true, and **every** id that exists today: all boat types in `BoatTypes` (Sloop 32, Day sailer 26, Cruiser 40, Cruiser 55 when present), every upgrade in the upgrade index, every good in `data/economy.tres`. `traffic` empty (each region's own fleet). This is what makes modern behave exactly as before.
- `postwar.tres`: year 1957, `learn_mode` false, `start_boat_id` `sloop32` **until 111 lands** (111 switches it to `classic30`), `boat_ids` `[sloop32]` for now, `upgrade_ids` only the era-neutral ones that already exist (`new_sails`, `long_range_tank`, `searchlight`; 112 adds the period gear), all current goods (fruit, fish, ice, coffee, rum, timber, lumber, tools, mail, salmon, oysters are all period-correct), `traffic` empty for now (113 fills it).

### Where the filter applies

- Boatyard (90): the boat list shows `Game.era.boat_ids` only; the Upgrades section (96/97/98) shows `allows_upgrade` ids only; a boat bought in this era is fitted with `Game.era.standard_upgrades(type)`.
- New game (51): the player starts in `start_boat_id` with that type's default livery.
- Economy (24): markets and contract generation use only `allows_good` ids. A region economy that lists a good the era does not allow skips it.
- Traffic (36): `World` loads `Game.era.traffic_for(region)`.
- Livery (87): the repaint palette is `Game.era.livery_palette` when set.
- Main menu (51): the Learn item and the first launch's "Yes, teach me" are hidden when `learn_mode` is false. Learn progress and the logbook screen stay intact in the modern game.
- Saves (25/53): the header stores `era`. Loading a save of another era is refused with the slot text above, never converted.

### Rules for later tickets

Any new catalogue item (boat, upgrade, good, traffic boat) must be added to at least one era file in the same commit. `test_eras.gd` enforces it.

## 6. Steps

1. `Era`, `Eras`, the two data files, `Game.era` and the boot order. 2. Filters, one at a time (boatyard, new game, economy, traffic, livery, main menu). 3. Save header, upgrader, slots screen. 4. F4 line, text keys. 5. Tests. 6. Full check and the quality baseline run in modern.

## 7. Tests

- `test_eras.gd`: both eras load; every id an era lists exists in its catalogue; every boat type, upgrade and good in the catalogues is listed by at least one era; `start_boat_id` is in `boat_ids` or is the only boat (postwar before 111); modern lists every catalogue id.
- A world started with `--era=postwar` offers no Learn item, starts in the era's boat, and its market has only allowed goods.
- Save round trip keeps `era`; a postwar save is refused in a modern run and the slot shows the other-era text; an old (pre-bump) save loads as modern.
- All existing tests pass without edits.

## 8. Quality gates

`tools/quality.sh` with the default scenarios in the modern era: no metric or judge score moves outside its band (this ticket must not change how the modern game looks or plays). Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- The period assets themselves (111–114). Story content and the story system. Period money values (prices stay as they are in both eras). Export presets for a 1950s build (31 is blocked; this ticket only documents the feature tag). A title screen or music per era.

## 10. Done when

- [ ] Both eras load; the modern game is unchanged; `--era=postwar` starts a 1950s game with only its allowed boats, upgrades and goods, and no Learn mode.
- [ ] Saves record their era and refuse the other era's slots.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#110 Era sets: one codebase, a modern game and a 1950s game".
