#!/usr/bin/env python3
"""Draws AGGRESSION/Media/Gear.tga, the gold gear on the Options button (needs Pillow)."""
import math
import os
from PIL import Image, ImageDraw, ImageFilter

SIZE, S = 64, 8                      # final size, supersampling
N = SIZE * S
C = N / 2
TEETH = 8


def disc(d, r, v):
    d.ellipse((C - r, C - r, C + r, C + r), fill=v)


mask = Image.new("L", (N, N), 0)
d = ImageDraw.Draw(mask)
disc(d, 20.5 * S, 255)
for i in range(TEETH):
    a = 2 * math.pi * (i + 0.5) / TEETH
    pts = []
    for r, w in ((17, 6.6), (28, 4.6), (28, -4.6), (17, -6.6)):
        pts.append((C + S * (r * math.cos(a) - w * math.sin(a)), C + S * (r * math.sin(a) + w * math.cos(a))))
    d.polygon(pts, fill=255)
disc(d, 9.5 * S, 0)

# Gold from light (top) to dark (bottom), like the game's own gold borders.
fill = Image.new("RGB", (N, N))
g = ImageDraw.Draw(fill)
for y in range(N):
    t = y / N
    g.line((0, y, N, y), fill=tuple(int(a + (b - a) * t) for a, b in zip((255, 224, 120), (176, 112, 16))))
edge = mask.filter(ImageFilter.MaxFilter(4 * S // 2 * 2 + 1))
out = Image.composite(Image.new("RGBA", (N, N), (24, 14, 2, 255)), Image.new("RGBA", (N, N), (24, 14, 2, 0)), edge)
out.paste(fill, (0, 0), mask)
out = out.resize((SIZE, SIZE), Image.LANCZOS)
out.save(os.path.join(os.path.dirname(__file__), "..", "AGGRESSION", "Media", "Gear.tga"), compression=None)
