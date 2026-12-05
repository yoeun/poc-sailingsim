# Sailing sim
Godot 4.7 + GDScript. All work is driven by tickets in plans/issues/.
To build: read plans/issues/README.md and follow "How to build a ticket" exactly.
Each ticket is built in its own git worktree under ../poc-sailingsim-wt/ and the worktree and branch are removed after the squash merge (README steps 3 and 9). Run tools/check.sh before every merge. Never edit poc/ (old proof of concept, read only).
Glyph SVGs: no `<text>` elements; Godot drops them. Convert with tools/glyphs/svg_text_to_paths.py
