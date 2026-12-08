# 51 Main menu, new game and first-time hints

Milestone: M4 Cargo loop · Status: see README

## 1. Goal

The game opens on a calm sunset scene with the boat sailing itself past the islands and a simple menu over it. A new player is asked once whether they are new to sailing and pointed either to the first lessons or straight to Cruise. Starting a Cruise game lets the player pick a start time and an optional seed. In their first Cruise game, six short hints appear the first time each situation comes up, then never again.

## 2. Depends on

- 25: `SaveGame.read`, `Game.pending_load` (Continue and Load).
- 50: pause menu "Quit to main menu" (add the item here, order 90: returns to this menu after a confirm "Unsaved progress since your last save will be lost").
- 52: settings screen (opened from here; until 52 the item is greyed "Coming soon").
- 08, 54, 15, 14: a background World running auto-sail in the tropical region at sunset.
- 14: `DayNight.sunrise/sunset` for the start-time labels.
- 10: menu navigation (focus), `InputRouter` MENUS context, the Deck's on-screen keyboard.
- 23, 24, 21, 05: the situations the hints watch.
- 01: `Settings`, `Game.set_seed`, `Game.mode`, `Clock.set_start`, `tr()`.

## 3. Files

- `ui/menus/main_menu.tscn`, `main_menu.gd` (set as the project's main scene; `World` is loaded from here)
- `ui/menus/menu_background.gd` (a World instance in "attract" mode)
- `ui/menus/new_game.tscn`, `new_game.gd`
- `ui/menus/first_launch.tscn`, `first_launch.gd`
- `ui/menus/credits.tscn`, `credits.gd`, `data/credits.txt`
- `ui/hud/hint_card.tscn`, `hint_card.gd`, `world/hints.gd` (class `Hints`, Node, child of World)
- `ui/menus/menu_theme.tres` (shared Theme for all menus: 52, 53 and 50 use it too)
- `tests/test_main_menu.gd`, `tests/test_hints.gd`

## 4. Interfaces

```gdscript
# world/hints.gd
class_name Hints extends Node
const IDS := [&"steer", &"trim", &"tack", &"dock", &"trade", &"chart"]
func show_hint(id: StringName) -> void      # once ever: records in Settings section "hints"
func seen(id: StringName) -> bool
func reset_all() -> void                     # Settings > Gameplay "Show hints again" (52)
```

```gdscript
# autoload/game.gd additions
var pending_load: Dictionary = {}            # set before changing to World; World applies it (25)
var new_game_options: Dictionary = {}        # { "start_hour": float, "seed_text": String, "region": &"tropical" }
var first_cruise: bool                       # true until the first Cruise game has been started once (Settings "progress/first_cruise_done")
```

## 5. Behaviour

**Main menu** (spec section 20): items Continue, Cruise, Learn, Load, Settings, Credits, Quit, in a left column (x 96, from y 300), 22 px text, focus highlight a gold bar. Title "Sloop 32" (never the real boat design's name) at top-left in 48 px (working title; one `tr()` key so it can change). Gamepad first: D-pad/left stick move, A confirm, B back; mouse hover and click and keyboard arrows/Enter/Esc also work (spec M15). Continue loads the newest save (until 53: `user://saves/quick.json`), hidden when there is none. Load opens 53's slot screen (until 53: same as Continue). Learn opens ticket 57's course list (until 57: greyed "Coming soon"). Quit exits the game (shown on every platform).

**Background** (attract mode): a `World` in the tropical region with seed "1234", weather Partly cloudy, start at 17:30 game time (sunset light), auto-sail looping a route around Little Cay at 600 m radius, HUD hidden, audio ambience only, a slow camera orbit (one turn per 120 s, pitch 0.22, distance 40 m). No saving, no messages, no input to the boat. It must keep 40 fps on the Deck preset.

**First launch** (spec I26, approved): the first time the menu appears (Settings "progress/first_launch_done" false), a card asks "New to sailing?" with two choices: "Yes, teach me" → opens Learn at course Keelboat, lessons K1–K3 highlighted (until 57: starts a Cruise game with hints on and a message "Lessons arrive soon"), and "No, let me cruise" → New game screen. Either choice sets the flag. On the Deck the Deck graphics preset is picked automatically on first launch (52 owns presets; call `Settings.apply_preset(&"deck")` if `OS.has_feature("steamdeck")` or the GPU name contains "Custom GPU 0405"/"VanGogh"; until 52, just store the preset name). Units are knots and metres everywhere (spec I26).

**New game** (Cruise): region (ticket 43's `RegionPicker`, D-pad left / right over the index's unlocked regions: Calder Islands and, since ticket 44, Northern Sound; a new game starts at the region's `start_dock_id`); start time: Morning 08:00 (default), Afternoon 15:00, Sunset (computed: label shows the time, e.g. "Sunset (18:04)", spec M24), Night 21:00; seed: "Random" (default; uses the current Unix time as text) or "Type a seed" (on the Deck opens `DisplayServer.virtual_keyboard_show`; any text; digits are a number, other text hashed, ticket 01's rule). "Start" sets `Game.new_game_options`, `Game.mode = &"cruise"`, and changes to the World scene; World then sets `Clock.set_start(day 1, hour)` (ticket 80: World already applies `TimeConfig.start_time_game_h` on a game start unless `Clock.start_set` is true; `set_start` and `Clock.from_dict` set that flag, so call `set_start` before the scene change, or from World before its children read the clock), money $500 (24), the boat docked at Port Calder's visitor berth (23; `start_dock_id` in the region file, without opening the trade screen), auto-sail ON and auto-anchor ON by default (Cruise defaults).

**Hints** (spec I26, approved; Settings > Gameplay "Tutorial hints" on by default, 52; only in Cruise): a hint card in HUD `slot_lesson_card` (top-left under the mode chip): 320 px wide, dark translucent, 16 px text, a small "Hint" label; stays 12 s or until the hinted action is done; at most one at a time, others wait in a queue. Each shows once ever (Settings section "hints", key = id). Triggers and text (all `tr()`):
- `chart`: 30 s after the first Cruise game starts: "Hold View (or G) to open the chart. Pick a destination with A and the crew sails there." Done when the chart opens.
- `steer`: the first time auto-sail is switched off: "Left stick steers. Click the left stick to give the boat back to the crew." Done after 10 s of steering.
- `trim`: hand sailing with the main or jib more than 15° off its best trim for 5 s: "R2 / R1 ease and trim the main, L2 / L1 the jib. Ease until the sail starts to flutter, then trim in a little." Done when both are within 5° for 5 s.
- `tack`: hand sailing close-hauled (TWA under 55°) for 30 s with a destination behind the wind: "To go upwind, zigzag: steer the bow through the wind. The jib switches sides as you turn." Done on the first tack.
- `dock`: the first time within 400 m of a dock zone: "Slow below 3 kn inside the gold ring and the crew docks for you."
- `trade`: the first time the trade screen opens: "L1 / R1 switch tabs. Contracts pay best; deliver before the deadline."

**Quit to main menu** (pause menu, order 90): confirm, then free the World and show the main menu.

**Credits:** a scrolling text from `data/credits.txt` (game by Yoeun; Godot Engine MIT licence notice; fonts and any third-party assets with their licences); B returns.

## 6. Steps

1. `menu_theme.tres`; main menu scene and navigation; Quit; set as main scene (the World is no longer the main scene; keep a debug run config that starts the World directly).
2. Attract-mode background.
3. New game screen; `Game.new_game_options`; World new-game setup.
4. First-launch card; Deck preset pick.
5. `Hints` and the hint card; pause menu "Quit to main menu"; credits.
6. Tests; quality still.

## 7. Tests

- `test_main_menu.gd`: every item is reachable with D-pad down/up alone and activates with A (spec acceptance: every menu screen usable with the gamepad alone); B on New game returns to the menu; Continue is hidden with no save and shown with one; the Sunset label shows the computed sunset for day 1 at 15° N to the minute; a typed seed "trade winds" gives `Game.seed == hash("trade winds")`; Start → World with `Clock.time_of_day()` = the chosen hour, money 500, docked at Port Calder, auto-sail on.
- First launch appears once; after a choice it never appears again.
- `test_hints.gd`: each hint shows once at its trigger and never again after a restart (Settings persisted); the queue shows one at a time; hints off in settings → none; Learn mode → none.

## 8. Quality gates

Render still `main_menu` (the menu over the sunset background) and `new_game`: rubric "Menus" (readable at 1280 × 800, clear focus highlight, calm composition, the background looks like the game at its best) and "Overall".

## 9. Out of scope

- Save slots and the Load screen: 53. Settings screen: 52. Learn course list: 57. Music: 26.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] Launching the game shows the sunset menu; a first launch asks "New to sailing?"; a new Cruise game starts docked at Port Calder and the chart hint appears.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#51 Main menu, new game and first-time hints".

## Notes from the build (ticket 51)

- **Debug launch:** the main scene is now `ui/menus/main_menu.tscn`. `godot --path . -- --world` or `-- --region=<id>` skips the menu and starts the World directly (as before); `godot --path . res://world/world.tscn` too. Quality scenarios and headless tests build the World under their own scenes, unchanged.
- **For 52 (settings):** the Settings item is greyed "Coming soon" in `MainMenu.build()`. Hints read `Settings` `gameplay/tutorial_hints` (default on; `Hints.SETTINGS_SECTION/KEY`) and "Show hints again" is `Hints.reset_all()`. The Deck preset pick calls `Settings.apply_preset(&"deck")` once it exists (`FirstLaunchCard.pick_deck_preset`), else stores `graphics/preset = "deck"`. Shared menu theme: `ui/menus/menu_theme.tres` (pause menu uses it; `MainMenuItem` gold-bar buttons, `OptionRow` (`ui/menus/option_row.gd`) left / right choice rows with `MenuRow` / `MenuRowFocus`).
- **For 53 (save slots):** Continue and Load read `MainMenu.save_path` (`SaveGame.QUICK_PATH` for now); Continue is hidden without a file and greyed with `SaveGame.error_text` when unreadable; Load is the same action. The attract World (`World.attract`) registers no quick save: autosave must skip it too.
- **For 57 (Learn):** Learn is greyed "Coming soon"; "Yes, teach me" starts a Cruise game with hints on and "Lessons arrive soon" (`Game.new_game_options.message`). Lesson cards share `Hud.slot_lesson_card` with the hint card (`ui/hud/hint_card.tscn`, which sits below the FPS counter when that shows); Hints never run in Learn.
- **Attract mode:** `MenuBackground` holds the clock at 17:30 while the menu is open (the light would otherwise pass sunset in under three minutes at day rate 12). No FPS counter or debug panels under the menu. The 40 fps on the Deck preset is not measured here (no Deck): check it with ticket 32.
- **Quality:** new scenario `main_menu` (stills `main_menu`, `new_game`, rubric line "Menus (51)"; scenario runner camera `&"scene"` keeps the scene's own camera). It has no baseline yet: Yoeun accepts one with `tools/quality.sh main_menu --accept`.
- **Test isolation (for 53):** `test_save_game`'s file round trip differs in the last float digit when a region World has run physics frames earlier in the same Godot process (some global state the save does not cover). `test_main_menu` therefore never runs physics frames on its attract World. Worth finding when 53 touches saving.
