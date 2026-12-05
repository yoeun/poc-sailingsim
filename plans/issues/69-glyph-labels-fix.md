# 69 Fix: blank button and key glyphs

Milestone: M1 Core sailing (bug fix) · Status: see README

## 1. Goal

Every keyboard key cap and most controller buttons show as blank squares or circles in the help overlay, the pause menu footer and the HUD chips (Yoeun, 2026-12-05, on the Mac). Cause: 57 of the 79 files in `ui/glyphs/*.svg` draw their label with an SVG `<text>` element, and Godot's SVG importer (ThorVG) has no fonts, so it drops all text. Only the shape-only glyphs (arrows, D-pad, PlayStation symbols, mouse) render. Fix the files, guard against it coming back, and stop the pause menu showing through the help overlay.

## 2. Depends on

- 10 (glyphs, help overlay), 50 (pause menu). Both done.

## 3. Files

- `ui/glyphs/*.svg` (converted in place)
- `tools/glyphs/svg_text_to_paths.py` (copy of `plans/issues/ref/svg_text_to_paths.py`)
- `ui/help_overlay.tscn` / `ui/help_overlay.gd`, `ui/menus/pause_menu.gd`
- `tests/test_glyphs.gd`

## 4. Interfaces

None new.

## 5. Behaviour

- **Convert:** copy `plans/issues/ref/svg_text_to_paths.py` to `tools/glyphs/svg_text_to_paths.py` and run `python3 tools/glyphs/svg_text_to_paths.py ui/fonts/Barlow-Bold.ttf ui/glyphs/*.svg` (needs fontTools; on macOS system pip refuses installs ("externally managed"), so make a throwaway venv outside the repo, `python3 -m venv <tmp>/venv && <tmp>/venv/bin/pip install fonttools`, and run the script with `<tmp>/venv/bin/python`). It replaces each `<text>` with a filled `<path>` of the same label in Barlow Bold, same size, colour, anchor and baseline. It was tested on a copy of the 79 files: 57 converted, 0 `<text>` left, and key_a, key_escape, deck_lb and xbox_a render with their labels in a browser. Then run `godot --headless --path . --import` so the `.svg.import` caches refresh.
- **Rule for later glyphs:** any new glyph SVG must use paths only (add the line "Glyph SVGs: no `<text>` elements; Godot drops them. Convert with tools/glyphs/svg_text_to_paths.py" to `CLAUDE.md`).
- **Help over the pause menu:** when the help overlay opens from the pause menu, hide the pause menu's panel (`visible = false`) and show it again when help closes, so the two never draw on top of each other. Also make the help panel's background opaque (#10202c at alpha 0.97 instead of the current see-through panel).

## 6. Steps

1. Convert the SVGs, reimport. 2. CLAUDE.md line. 3. Pause/help visibility. 4. Test.

## 7. Tests

`tests/test_glyphs.gd`:
- No file in `ui/glyphs/` contains `<text`.
- For `key_a`, `key_escape`, `xbox_a`, `deck_lb`, `ps_cross`: the imported texture's image has dark pixels (luminance < 0.3) inside the central 40% of a light key cap, or light pixels inside a dark button (i.e. a label is drawn): at least 3% of the central region's pixels differ from the cap colour by more than 0.3.
- Opening help from the pause menu: the pause panel is hidden; closing help shows it again with focus restored.

## 8. Quality gates

None (68 not built yet). Check by eye: run the game, press H and Esc > Controls; every key cap shows its letter.

## 9. Out of scope

- New glyph art, rebinding UI (52).

## 10. Done when

- [x] Tests pass; key caps and buttons show labels in the help overlay, the pause footer and the HUD.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#69 Fix blank button glyphs".
