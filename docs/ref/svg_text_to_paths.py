#!/usr/bin/env python3
"""Replace every <text> element in glyph SVGs with filled outline paths (Barlow Bold),
so Godot's SVG importer (which has no fonts and drops <text>) draws the labels.
Usage: python3 svg_text_to_paths.py <font.ttf> <svg files...>   (rewrites the files in place)
Needs fontTools (pip install fonttools)."""
import re, sys
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

TEXT_RE = re.compile(r'<text\b([^>]*)>([^<]*)</text>')
ATTR_RE = re.compile(r'([\w-]+)="([^"]*)"')

def text_to_path(font, attrs, label):
    a = dict(ATTR_RE.findall(attrs))
    size = float(a.get("font-size", "16"))
    x = float(a.get("x", "0")); y = float(a.get("y", "0"))
    dy = a.get("dy", "0")
    dy = float(dy[:-2]) * size if dy.endswith("em") else float(dy or 0)
    fill = a.get("fill", "#000000")
    upm = font["head"].unitsPerEm
    cmap = font.getBestCmap(); gs = font.getGlyphSet(); hmtx = font["hmtx"]
    s = size / upm
    width = sum(hmtx[cmap[ord(c)]][0] for c in label if ord(c) in cmap) * s
    anchor = a.get("text-anchor", "start")
    pen_x = x - (width / 2 if anchor == "middle" else width if anchor == "end" else 0)
    base_y = y + dy
    pen = SVGPathPen(gs)
    for c in label:
        if ord(c) not in cmap:
            continue
        g = cmap[ord(c)]
        gs[g].draw(TransformPen(pen, (s, 0, 0, -s, pen_x, base_y)))
        pen_x += hmtx[g][0] * s
    return '<path d="%s" fill="%s"/>' % (pen.getCommands(), fill)

def main():
    font = TTFont(sys.argv[1])
    for path in sys.argv[2:]:
        src = open(path, encoding="utf-8").read()
        out = TEXT_RE.sub(lambda m: text_to_path(font, m.group(1), m.group(2)), src)
        if out != src:
            open(path, "w", encoding="utf-8").write(out)
            print("converted", path)

if __name__ == "__main__":
    main()
