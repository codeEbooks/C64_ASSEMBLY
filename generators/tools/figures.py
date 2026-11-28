"""Turn VICE screenshots into print-ready black-and-white figures.

Pixels are only scaled by an integer factor (nearest neighbour) and mapped
to grey by luminance (ITU-R 601, as PIL does): nothing is redrawn and every
figure in the book uses the same mapping, so a colour always prints as the
same grey.
"""
from pathlib import Path

from PIL import Image, ImageOps


# VICE x64sc PAL screenshot: 384x272, display window 320x200 at (32,35).
BORDER_8 = (24, 27, 360, 243)   # display window plus 8 pixels of border


def to_print(src, dst, scale=4, crop=BORDER_8, contrast=False):
    im = Image.open(src).convert("RGB")
    if crop:
        im = im.crop(crop)
    g = im.convert("L")
    if contrast:
        g = ImageOps.autocontrast(g, cutoff=0)
    g = g.resize((g.width * scale, g.height * scale), Image.NEAREST)
    g.save(dst, dpi=(600, 600))
    return Path(dst)


def side_by_side(srcs, dst, gap=24, scale=3, labels=None, crop=BORDER_8):
    ims = [Image.open(to_print(s, Path(dst).with_suffix(f".{i}.png"), scale=scale, crop=crop)) for i, s in enumerate(srcs)]
    w = sum(i.width for i in ims) + gap * (len(ims) - 1)
    h = max(i.height for i in ims)
    out = Image.new("L", (w, h), 255)
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width + gap
    out.save(dst, dpi=(600, 600))
    for i, _ in enumerate(srcs):
        Path(dst).with_suffix(f".{i}.png").unlink()
    return Path(dst)
