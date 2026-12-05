# 31 Export builds: Steam Deck (Linux) and Mac

Milestone: M6 Steam Deck · Status: see README

## 1. Goal

One command produces a Steam Deck build and a Mac build of the game. The Deck build runs as a non-Steam game with a Steam Input template so the controls just work, pauses safely on suspend and on controller loss, and ships with its shader cache so the first minutes don't stutter. The Mac build is a universal app for Yoeun's own testing (signing and notarisation come before any public Mac build).

## 2. Depends on

- 01 (project, `tools/check.sh`), 10 (input map), 50 (pause on focus loss), 53 (controller-loss pause, autosave on quit), 52 (Deck preset auto-pick).
- Godot 4.7 export templates installed on the Mac (the ticket's first step checks and tells Yoeun how to install them if missing: Editor → Manage Export Templates → Download, or the `.tpz` from the official Godot download page for 4.7).

## 3. Files

- `export_presets.cfg` (presets "Steam Deck (Linux x86_64)" and "macOS (universal)")
- `tools/export.sh` (builds both into `build/<preset>/`, prints sizes; `build/` is gitignored)
- `tools/deck/install_on_deck.md` (step-by-step for Yoeun: copy to the Deck, add as a non-Steam game, apply the controller template)
- `tools/deck/steam_input_template.vdf` (Steam Input layout: gamepad with the ticket 10 mapping, so Steam passes the Deck controls through as a standard gamepad)
- `tools/deck/launch.sh` (the Deck launcher: sets `SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD=1`, runs the binary)
- `data/version.txt` (version string `0.1.<number of commits>`; written by `export.sh`; shown in the main menu's corner)
- `tests/test_export.gd` (checks the presets exist and include the right resources)

## 4. Interfaces

None (build tooling).

## 5. Behaviour

- **Presets** (spec section 27): Linux x86_64 for the Deck: Forward+ renderer (switch the Deck preset to Mobile only if ticket 32 measures a miss), embed PCK, texture formats S3TC/BPTC on, ETC2 off, `binary_format/architecture` x86_64, debug symbols off in release. macOS universal (x86_64 + arm64), app name "Sloop 32", bundle id `com.yoeun.sloop32`, no signing (ad-hoc), High preset default. Both exclude `poc/`, `tests/`, `tools/`, `plans/` (export filter `*` with exclusions).
- **Shader cache:** enable `rendering/shader_compiler/shader_cache/enabled` and ship a warm-up: on first run after install, the loading screen (53) renders every material once (already in 53's warm-up step); the export also includes Godot's pipeline cache option (`rendering/rendering_device/pipeline_cache/enable = true`). Measure first-minute stutter in ticket 32.
- **Deck behaviour:** windowed 1280 × 800 fullscreen; frame cap 40 by default (52); pause on focus loss/suspend (50) and on controller loss (53); autosave on quit and on focus loss (53). Glyphs show Steam Deck buttons when the pad reports as a Steam virtual gamepad or `OS.has_feature("steamdeck")`.
- **Steam Input template:** "Gamepad" layout: every physical control maps to the same Xbox-style gamepad control (A, B, X, Y, bumpers, triggers analog, sticks, stick clicks, D-pad, View, Menu); back grips unbound; gyro off. The install guide says how to apply it (Controller settings → Browse configs → Templates → Gamepad, or import the .vdf).
- **`tools/export.sh`:** finds Godot like `check.sh`; runs `check.sh` first (refuses to export on failure); writes `data/version.txt`; exports both presets (`godot --headless --export-release "<preset>" build/<dir>/<file>`); prints the output paths and sizes; exits non-zero on any failure. No upload and no network.
- **Install guide** for the Deck: build on the Mac, copy `build/deck/` to the Deck over the network (e.g. `scp` to `deck@steamdeck.local:~/Games/sloop32/`, after enabling SSH in Desktop Mode — the guide lists the exact Desktop Mode steps) or a USB stick; in Desktop Mode add `launch.sh` as a non-Steam game; set the controller layout; return to Gaming Mode.
- **No Windows build and no Steamworks in v1** (Yoeun, spec Q10/I24).

## 6. Steps

1. Check export templates; create both presets. 2. `export.sh`, version file, launcher. 3. Steam Input template and the install guide. 4. Tests; build both on the Mac.

## 7. Tests

- `test_export.gd`: `export_presets.cfg` has both presets with the settings above; the exclusion filters exclude `poc/`, `tests/`, `tools/`, `plans/`.
- `tools/export.sh` succeeds on the Mac and produces both outputs (record sizes in the commit message; each under 400 MB).
- Manual (Yoeun, listed in the ticket's Done when, not automated): the Deck build launches from Gaming Mode, the controls work, suspend/resume pauses and resumes, removing the controller (or switching off Bluetooth on an external pad) shows "Reconnect the controller".

## 8. Quality gates

None (build). Ticket 32 measures performance.

## 9. Out of scope

- Performance tuning: 32. Mac signing and notarisation: before any public Mac build (spec I23). Windows: not in v1. Steamworks: not in v1.

## 10. Done when

- [ ] Tests pass; `tools/export.sh` builds both.
- [ ] Yoeun has installed the Deck build once with the guide and confirmed it launches and plays (write "Deck checked by Yoeun on <date>" under the Done list; until then set status `blocked` with the note "waiting for Yoeun's Deck check" and continue with other tickets).
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#31 Export builds: Steam Deck and Mac".
