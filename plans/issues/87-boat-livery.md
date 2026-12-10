# 87 Boat livery: hull, trim and sail colours and the boat's name

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

Yoeun (2026-12-08): different colours for boats, covering the hull, the boot stripe and trim, the sails, and the boat's name on the stern. The player changes them at a marina (ticket 90); this ticket builds the livery itself, its default, and saving it.

## 2. Depends on

- 86 (boat types), 25 (save), 30 (nav lights must stay legal colours), 73 (flag, Windex art).

## 3. Files

- New `sim/livery.gd` (`class_name Livery`, Resource), `data/liveries/palette.tres` (preset colours)
- `boat/hull_mesh.gd` (material slots or vertex colour regions for topsides, boot stripe, sheer stripe, cove line, deck stays as now), `boat/sail_mesh.gd` / `shaders/sail_close.gdshader` (cloth tint, sail cover and UV strip on the furled jib), `boat/close_lod/`
- Boat name: a `Label3D` (or a baked text texture) on the transom, both quarters optional. Godot font rendering is fine here (the no-`<text>` rule is for glyph SVGs only). Use the game's UI font.
- Save (25): livery in the save, `SAVE_VERSION` bump if needed

## 4. Interfaces

- `Livery`: `hull: Color`, `boot_stripe: Color`, `sheer_stripe: Color`, `cove_line: Color`, `sail_cloth: Color`, `sail_cover: Color`, `name_color: Color` (the lettering; any palette colour, added in the build: the quality gate's red name on a navy hull needs it), `name: String` (max 16 characters, letters, digits, spaces, `-` and `'`).
- `PlayerBoat.apply_livery(l: Livery)` at any time (no rebuild of physics).
- Palette: hull white, cream, navy, dark green, red, light blue, black, grey; stripes any palette colour; sail cloth white, cream, tan bark, grey; sail cover navy, green, red, tan, grey.

## 5. Behaviour

- Default livery: white hull, navy boot and sheer stripes, white sails, navy cover, name "Sloop 32"'s default from the type (e.g. "Calder Wind"). Looks like today's boat apart from the stripes.
- Colours read correctly by day and at night (night lighting, 14, 76), in the chase and first-person views, and the wake and spray (27, 73) still read against a dark hull.
- The name is legible on the transom in the chase view at the default distance, mirrored correctly, and follows the hull's curve or sits flat on the transom.
- Nav lights are never tinted by the livery.
- F2 debug menu: cycle livery presets for testing.

## 6. Steps

1. Livery resource and palette. 2. Hull colour regions. 3. Sails and cover. 4. Name. 5. Save. 6. Quality run.

## 7. Tests

- Apply each preset: no errors, materials have the colours, name text set; save round trip keeps the livery.
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

New `livery` scenario: 3 stills of the boat (chase by day with a navy hull and red name, side at golden hour with a cream hull and tan sails, stern close-up showing the name). Judge **Boat details** at least 4 and the name readable; no image check fails. Never run `--accept`.

## 9. Out of scope

- Buying, repainting and renaming at a marina (90). Custom RGB colour pickers (palette only).

## 10. Done when

- [x] Livery applies to hull, stripes, sails, cover and name; saved; quality gate passes.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#87 Boat livery: hull, trim and sail colours and the boat's name".

## Build notes (#87)

- **Files.** `sim/livery.gd` (Livery: the ticket's colours plus `name_color`, the lettering, added so a red name can sit on a navy hull; `clean_name()` enforces the 16-character name rule; `for_type(t)`, `with_name()`, `to_dict()`/`from_dict()`, `equals()`), `sim/livery_palette.gd` + `data/liveries/palette.tres` (LiveryPalette: colour id -> Color, slot id lists, 8 whole-scheme `presets` with empty names; preset 0 is the default scheme). Text keys `LIVERY_COLOR_<ID>` in en.csv for ticket 90.
- **Default.** `BoatType.default_livery` (Sloop 32: a sub-resource in sloop32.tres, name "Calder Wind", the Livery defaults: white hull and sails, navy stripes, cover and lettering). `Livery.for_type(t)` copies it. New types (88, 89) set their own `default_livery` with their own name.
- **Hull.** `HullMesh` builds the hull as 6 surfaces (TOPSIDES_R, SHEER_R, COVE_R, BOOT_R with their own StandardMaterial3D per hull; BOTTOM_R, DECK_R on the shared vertex-colour material). The sheer stripe and cove line are extra profile points on the straight topsides (STRIPE_DEPTHS, scaled down on low freeboard), so the shape and AABB are unchanged; vertices 1308 -> 2190 (test_boat_types pin updated). `HullMesh.paint(hull, livery)` recolours and relabels; `build()` paints the type's default and returns `"hull"`. The name is a `Label3D` "BoatName" under "Hull" (Barlow SemiBold, shaded, opaque prepass), flat on the transom between cove line and boot stripe, reading left to right from astern; long names shrink to 80% of the transom width.
- **Sails.** `SailRig.cloth` / `cover` (vars; consts CLOTH / UV_COVER are the defaults). The main's bundle on the boom wears the cover once the main is down (`bundle_color(hoist)`; reef bundles are the cloth shaded), and the furled jib's UV strip is the cover. So the default boat at a berth now shows a navy cover on the boom.
- **PlayerBoat.** `setup(type, livery: Livery)`, `livery: Livery`, `apply_livery(l)` (null = type default) any time, no rebuild. Nav lights are never touched (tested).
- **Save.** `SAVE_VERSION` 3 with top-level `"livery"` (colours as [r, g, b], full precision; name). First migration: `SaveGame.migrate()` / `migrate_2_to_3` run in `read()`; `MIN_READ_VERSION` 2, so v2 saves (the committed `tests/fixtures/saves/v2_*.json`, kept, and players' saves) load with the type's default livery; version 1 and older are still refused ("older"). test_save_slots and the load_screen quality script now use `MIN_READ_VERSION - 1` for an "older build" slot.
- **Debug.** F2 "Cycle boat livery preset" (keeps the name).
- **Quality.** New `livery` scenario (tests/quality/scripts/livery.gd): navy preset by day (chase), cream preset with tan bark sails at golden hour (the script sets the clock 0.7 h before sunset; side), stern close-up (chase zoom 0.4). Classification by the name on the transom in chase_day and stern_close (both right). Rubric: a (87) bullet under Boat details. `tools/quality.sh livery`: QUALITY PASSED, images 8/8, Boat details 4, Overall 4. NAME_EM_M raised 0.24 -> 0.3 after the judge found the name small at chase distance.
- **For 88-90.** A new type needs `default_livery` (else it gets the plain defaults with no name). Ticket 90 picks colours from `LiveryPalette.main()` slot lists (`hull_ids`, `sail_cloth_ids`, `sail_cover_ids`, `stripe_ids()` for stripes and lettering), names with `Livery.is_valid_name`/`clean_name`, and applies with `boat.apply_livery()`; when it swaps the boat type, pass the livery to `setup()`.
- **Checks.** `tools/check.sh`: CHECK PASSED (1052 tests). No baseline change.
