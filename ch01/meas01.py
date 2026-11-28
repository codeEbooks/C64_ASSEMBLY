"""Chapter 1 measurement: the grey level at which each C64 color prints in this book.

Usage:  python meas01.py [palette.png]

Reads a VICE screenshot of palette.prg (default: palette.png in the current
folder; take it with VICE's screenshot command, PNG, default border), samples
every bar, checks that the bar is one flat color, converts it to grey with
the ITU-R 601 weights used for every figure of the book and writes
palette_measured.json next to the screenshot.
"""
import json
import sys
from pathlib import Path

from PIL import Image

SHOT = Path(sys.argv[1] if len(sys.argv) > 1 else "palette.png").resolve()
B = SHOT.parent
NAMES = ["black", "white", "red", "cyan", "purple", "green", "blue", "yellow", "orange",
         "brown", "light red", "dark grey", "grey", "light green", "light blue", "light grey"]
ROW0, COL0, BAR_FIRST, BAR_LAST = 4, 4, 16, 31          # as in palette.asm

im = Image.open(SHOT).convert("RGB")
grey_of_image = Image.open(SHOT).convert("L")
rows = []
for i in range(16):
    xs = range(32 + 8 * (COL0 + BAR_FIRST), 32 + 8 * (COL0 + BAR_LAST + 1))
    ys = range(35 + 8 * (ROW0 + i), 35 + 8 * (ROW0 + i + 1))
    px = {im.getpixel((x, y)) for x in xs for y in ys}
    assert len(px) == 1, (i, px)                      # a bar is one flat color
    r, g, b = px.pop()
    grey = round(0.299 * r + 0.587 * g + 0.114 * b)
    # independent check: PIL's own conversion of the same pixel
    assert abs(grey - grey_of_image.getpixel((xs[0], ys[0]))) <= 1
    rows.append({"n": i, "name": NAMES[i], "rgb": f"{r:02X}{g:02X}{b:02X}", "grey": grey})
(B / "palette_measured.json").write_text(json.dumps(rows, indent=1), encoding="utf-8")
same = sorted({tuple(sorted(x["n"] for x in rows if x["grey"] == r["grey"])) for r in rows if
               sum(1 for x in rows if x["grey"] == r["grey"]) > 1})
print("pairs that print identically:", same)
