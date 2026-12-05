# 53 Save slots, autosave, loading screen and robustness

Milestone: M4 Cargo loop · Status: see README

## 1. Goal

Saving feels safe and effortless: three manual slots plus an autosave with thumbnails, autosaves on docking, on anchoring and every 15 minutes, a loading screen while the world is built, and nothing lost to a crash, a quit, a suspended Steam Deck or an unplugged controller.

## 2. Depends on

- 25: `SaveGame` (`capture`, `apply`, `write`, `read`, `check_version`), `SaveRules.can_save`, `Game.pending_load`; replaces 25's quick slot.
- 51: main menu (Continue, Load), `menu_theme.tres`. 50: pause menu items Save (20) and Load (21).
- 23: `Events.docked`. 07: anchor SET (`Events.anchor_state_changed`). 54, 18, 20, 66: the work the loading screen waits for (region load, islands, seabed mesh, chart bake).
- 10: controller connect/disconnect signal. 01: `Game._physics_process` delta clamp.

## 3. Files

- `world/save/save_slots.gd` (class `SaveSlots`, static): slot paths, safe write, .bak fallback, list with metadata, thumbnails
- `world/save/autosave.gd` (class `Autosave`, Node in World)
- `ui/menus/save_load_screen.tscn`, `save_load_screen.gd` (one screen, mode Save or Load)
- `ui/menus/loading_screen.tscn`, `loading_screen.gd`, `data/tips.csv` (tips through `tr()`)
- `world/world_loader.gd` (class `WorldLoader`: builds a World in steps and reports progress)
- `tests/test_save_slots.gd`, `tests/test_autosave.gd`, `tests/test_robustness.gd`

## 4. Interfaces

```gdscript
class_name SaveSlots extends RefCounted
const DIR := "user://saves/"
const SLOTS := [&"slot1", &"slot2", &"slot3", &"auto"]
static func path(slot: StringName) -> String                  # user://saves/slot1.json
static func save(slot: StringName, d: Dictionary, thumb: Image) -> Error   # .tmp → rename; previous kept as .bak
static func load_dict(slot: StringName) -> Dictionary         # falls back to .bak when the main file is corrupt; {"error": ...} if both fail
static func info(slot: StringName) -> Dictionary              # {"exists", "error", "saved_at_unix", "day", "time", "money", "location", "thumb_path"}
static func newest() -> StringName                            # for Continue; &"" if none
```

```gdscript
class_name WorldLoader extends RefCounted
signal progress(fraction: float, label: String)
signal done(world: Node)
func load_world(options: Dictionary, pending_save: Dictionary = {}) -> void   # runs the steps over several frames
```

## 5. Behaviour

**Slots** (spec section 20): three manual slots and one autosave in `user://saves/`: `<slot>.json` plus `<slot>.png` (a 320 × 200 thumbnail: the 3D view without the HUD, captured just before saving; scaled with filtering). Metadata shown per slot: thumbnail, "Day 3, 15:40", location ("Docked at Palm Cay", "Anchored off Isla Verde", "Sailing near Mount Ashby": nearest island name within 3 km, else "At sea"), money, real date and time of saving. Empty slots read "Empty". Slots with an older or newer `save_version` are greyed with "Made with an older build" / "Made with a newer build" (25's `check_version`).

**Save screen** (pause menu Save, enabled by `SaveRules.can_save`): the three manual slots; A on a used slot asks "Overwrite?" (A yes, B no); after saving, message "Saved" and close. The autosave slot is shown but can't be chosen. **Load screen** (main menu Load, pause menu Load): all four slots; A loads (from the pause menu, first confirm "Unsaved progress will be lost"). **Continue** = `newest()` by `saved_at_unix`.

**Safe writing** (spec I25): write `<slot>.json.tmp` (and flush), then rename the existing `<slot>.json` to `<slot>.json.bak` (replacing the old .bak), then rename the .tmp to `<slot>.json`. Same for the PNG (no .bak needed). On load, if the JSON fails to parse or lacks `save_version`, try `.bak`; if that fails too, show "This save is damaged" and leave the slot greyed. Never delete a .bak automatically.

**Autosave** (spec section 20 and I25), always to the `auto` slot, only in Cruise:
- on `Events.docked`, when the anchor becomes SET, every 15 real minutes of play (sim time; not counting pause), when the player quits to the menu or the desktop, and when the window loses focus (Deck suspend);
- if `SaveRules.can_save` refuses at that moment, retry every 1 real second until allowed (at most until the next trigger);
- shows a small "Saving…" spinner bottom-right for 1 s; no message.
- No autosave in the main menu's attract mode.

**Loading screen** (spec section 20): full screen, a still image of the region at sunset (the menu background rendered once into `user://loading_bg.png`, else a flat #0e2333), the region name "Tropical islands" in 36 px, a random tip (from `data/tips.csv`, 20 tips such as "Ease the sheet until the sail flutters, then trim in a little." and "Hold View to open the chart.") and a progress bar. `WorldLoader` builds in steps, yielding a frame between each so the bar moves: region data and Seabed (10%), islands one by one (to 60%), seabed mesh (75%), chart bake (85%), marks and docks (90%), apply the save if any (95%), first sim step and warm-up of shaders by rendering one frame of each main material (100%). Total under 8 s on the Mac; the Deck time is checked in M6.

**Robustness** (spec I25):
- Frame delta clamped to 0.1 s and at most 8 physics steps per frame (`Engine.max_physics_steps_per_frame = 8`; ticket 01 already clamps in `Game`).
- Controller disconnect: pause (both clocks) with a full-screen message "Reconnect the controller" and the glyph; resumes on reconnect after a confirm press (A). Keyboard input also dismisses it on the Mac. (Ticket 10 detects; here make sure it happens during the loading screen and menus too.)
- Focus loss: pause (ticket 50) and autosave.
- Quit (window close request, Cmd-Q): autosave then quit (`get_tree().set_auto_accept_quit(false)` and handle `NOTIFICATION_WM_CLOSE_REQUEST`).
- A corrupt `settings.cfg` is replaced by defaults (ticket 01; test again here).

## 6. Steps

1. `SaveSlots` with safe write, .bak fallback, info, thumbnails.
2. Save/Load screen; pause and main menu hooks; Continue.
3. `Autosave` triggers and retry.
4. `WorldLoader` and the loading screen; new games and loads both use it.
5. Robustness items; tests.

## 7. Tests

- `test_save_slots.gd`: save to slot2, `info` reports the day, money and location; overwrite keeps the previous file as `.bak`; corrupt `slot2.json` (write garbage) → `load_dict` returns the .bak's contents; corrupt both → error "damaged"; older `save_version` → greyed with the text; `newest()` picks the latest `saved_at_unix`; a crash simulated between writing .tmp and renaming (leave a .tmp, no rename) leaves the old save loadable.
- `test_autosave.gd`: docking triggers an autosave once; anchor SET triggers one; 15 min of sim time triggers one; a trigger during docking (busy) is retried and lands once the boat is docked; no autosave in Learn or attract mode; quitting writes one.
- `test_robustness.gd`: a 2 s frame hitch advances the sim by at most 8 steps; controller disconnect pauses both clocks and shows the message, reconnect + A resumes; focus loss pauses.
- Loading: `WorldLoader` emits progress in increasing order ending at 1.0 and a loaded save applies before the first sim step.

## 8. Quality gates

Render stills `load_screen` (four slots, two filled with thumbnails) and `loading_screen`: rubric "Menus". Behaviour: the 25 save-mid-run `dock_smoke` check runs through `SaveSlots` (file on disk) instead of memory.

## 9. Out of scope

- The save format itself: 25. Learn progress file: 57. Cloud saves and Steam: not in v1.

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] In the game: save to a slot, see the thumbnail; dock and see the autosave; kill the game mid-session and Continue from the autosave.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#53 Save slots, autosave, loading screen and robustness".
