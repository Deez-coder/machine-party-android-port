"""make_icon - builds the Party Port app icon from android/icon/source.jpg (the project owner's icon art: a green bug
in a square frame on a dark textured backdrop). Original code, GPL-3.0-or-later.

Writes, all 512 px (drawn at 1024; tools/package_apk.py scales them into the APK, 192 px at most):
  foreground.png  adaptive icon foreground, opaque (it carries its own backdrop): the art at 64 % in the middle, so the
                  launcher's masks (which show only the middle two thirds) keep the frame (a round mask trims its
                  corners), over the art's own dark colour
  monochrome.png  themed icon (Android 13+): the green shape alone, white on transparent, same placement
  legacy.png      the round pre-Android-8 icon: the whole art inside a circle of the same dark colour

    python tools/make_icon.py
"""
from __future__ import annotations

import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "android", "icon")
SRC = os.path.join(OUT, "source.jpg")
S = 1024
OUT_SIZE = 512
ART = 0.64          # the art's size in the adaptive icon (the masks show the middle 72 of 108 dp, 0.667)


def save(img: Image.Image, name: str) -> None:
    img.resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS).save(os.path.join(OUT, name), optimize=True)


def main() -> None:
    art = Image.open(SRC).convert("RGB")

    # Backdrop: the art's own dark colour (the median of its darker pixels), plain, so no green bleeds around the frame.
    raw = art.tobytes()
    pixels = [tuple(raw[i:i + 3]) for i in range(0, len(raw), 3)]
    px = sorted(sum(p) for p in pixels)
    dark = [p for p in pixels if sum(p) <= px[len(px) // 2]]
    col = tuple(sorted(c[i] for c in dark)[len(dark) // 2] for i in range(3))
    back = Image.new("RGB", (S, S), col)
    n = int(S * ART)
    off = (S - n) // 2
    fg = back.copy()
    fg.paste(art.resize((n, n), Image.LANCZOS), (off, off))
    save(fg, "foreground.png")

    # The green strokes: clearly greener than red and blue, and bright enough (the backdrop is grey).
    small = art.resize((n, n), Image.LANCZOS)
    mask = Image.new("L", (n, n), 0)
    sp, mp = small.load(), mask.load()
    for y in range(n):
        for x in range(n):
            r, g, b = sp[x, y]
            v = (g - max(r, b) - 40) * 4
            mp[x, y] = max(0, min(255, v))
    mono = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    mono.paste(Image.new("RGBA", (n, n), (255, 255, 255, 255)), (off, off), mask)
    save(mono, "monochrome.png")

    circ = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    m = Image.new("L", (S * 4, S * 4), 0)
    ImageDraw.Draw(m).ellipse((0, 0, S * 4 - 1, S * 4 - 1), fill=255)
    leg = Image.new("RGB", (S, S), col)
    k = int(S * 0.71)                                    # the whole square inside the circle
    leg.paste(art.resize((k, k), Image.LANCZOS), ((S - k) // 2, (S - k) // 2))
    circ.paste(leg, (0, 0), m.resize((S, S), Image.LANCZOS))
    save(circ, "legacy.png")
    print("icons written to", OUT)


if __name__ == "__main__":
    main()
