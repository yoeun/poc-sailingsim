# Sailing sim
Godot 4.7 + GDScript. All work is driven by tickets: GitHub issues, named only by their issue number `#N` (titles are plain words with no number prefix; the old `T<NN>` ticket numbers are retired; labels P0/P1/P2 for priority, native blocked-by links for dependencies); each issue's body is its full spec and the source of truth.
To build: read docs/building.md and follow "How to build a ticket" exactly.
Each ticket is built in its own git worktree under ../poc-sailingsim-wt/ and the worktree and branch are removed after the squash merge (docs/building.md steps 3 and 9). Run tools/check.sh before every merge. Never edit poc/ (old proof of concept, read only).
Never leave uncommitted changes in main. Any change, plan and ticket files included, is made in its own worktree and branch under ../poc-sailingsim-wt/ and committed there.
Glyph SVGs: no `<text>` elements; Godot drops them. Convert with tools/glyphs/svg_text_to_paths.py
Tests: a ticket adds at most 3 new tests in total, not per file or per step, however big the feature is. If it needs more, ask Yoeun first. This also applies when writing specs, and it wins over a spec that asks for more. (The icebergs, #18, added 280 tests; never again.)
- First look for an existing test that covers the behaviour; extend or replace it instead of adding one. Never test the same thing twice, and never use one giant test or a long list of cases to get around the limit.
- Each test must catch something that matters: a break a player would notice, a corrupted save, or wrong sailing, docking or weather. No tests that repeat a setting, price or text, and no tests of internal helpers.
- Tests used while building are fine, but delete the extra ones before merging.
