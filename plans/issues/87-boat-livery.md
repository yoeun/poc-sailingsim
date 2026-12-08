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

- `Livery`: `hull: Color`, `boot_stripe: Color`, `sheer_stripe: Color`, `cove_line: Color`, `sail_cloth: Color`, `sail_cover: Color`, `name: String` (max 16 characters, letters, digits, spaces, `-` and `'`).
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

- [ ] Livery applies to hull, stripes, sails, cover and name; saved; quality gate passes.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#87 Boat livery: hull, trim and sail colours and the boat's name".
