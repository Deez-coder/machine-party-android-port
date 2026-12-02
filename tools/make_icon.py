"""make_icon - draws the Party Port app icon (original art: a simple gamepad with confetti on a dark round backdrop, in
the launcher's own colours; nothing from Machine Party). Original code, GPL-3.0-or-later. After the Buckshot Roulette
port's tools/make_icon.py (same author).

Writes android/icon/foreground.png (adaptive icon foreground, opaque: it carries its own backdrop), monochrome.png
(themed icon) and legacy.png (the round pre-Android-8 icon), all 1024 px. tools/package_apk.py scales them into the APK.

    python tools/make_icon.py
"""
from __future__ import annotations

import math
import os
import random

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "android", "icon")
S = 1024
SS = 4

BG_IN, BG_OUT = (40, 48, 62), (12, 14, 18)
PAD, PAD_DARK = (236, 239, 244), (176, 184, 198)
BLUE, RED, GREEN, AMBER = (59, 130, 246), (229, 57, 59), (52, 199, 123), (245, 165, 36)


def backdrop(n: int) -> Image.Image:
    img = Image.new("RGB", (n, n))
    px = img.load()
    c = n / 2
    for y in range(n):
        for x in range(n):
            t = min(1.0, math.hypot(x - c, y - c * 0.9) / (n * 0.62))
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(BG_IN, BG_OUT))
    return img


def pad(d: ImageDraw.ImageDraw, n: int, mono: bool) -> None:
    """The gamepad, centred in the adaptive icon's safe zone (the middle 66%)."""
    k = n / 1024
    body, shade = ((255, 255, 255, 255),) * 2 if mono else (PAD + (255,), PAD_DARK + (255,))
    cut = (0, 0, 0, 0) if mono else None
    # grips, then the body
    for cx, tilt in ((350, -1), (674, 1)):
        gx = cx + 40 * tilt
        d.polygon([((cx - 85) * k, 540 * k), ((cx + 85) * k, 540 * k), ((gx + 62) * k, 660 * k), ((gx - 62) * k, 660 * k)],
                  fill=shade)
        d.ellipse([(gx - 62) * k, 600 * k, (gx + 62) * k, 724 * k], fill=shade)
    d.rounded_rectangle([250 * k, 380 * k, 774 * k, 620 * k], radius=120 * k, fill=body)
    # D-pad
    dp = BLUE + (255,) if not mono else cut
    d.rounded_rectangle([330 * k, 470 * k, 450 * k, 510 * k], radius=10 * k, fill=dp)
    d.rounded_rectangle([370 * k, 430 * k, 410 * k, 550 * k], radius=10 * k, fill=dp)
    # four face buttons
    for (bx, by), col in zip(((640, 440), (690, 490), (640, 540), (590, 490)), (AMBER, RED, GREEN, BLUE)):
        d.ellipse([(bx - 24) * k, (by - 24) * k, (bx + 24) * k, (by + 24) * k], fill=cut if mono else col + (255,))


def confetti(d: ImageDraw.ImageDraw, n: int) -> None:
    k = n / 1024
    rnd = random.Random(4108)
    cols = (BLUE, RED, GREEN, AMBER)
    for i in range(14):
        a = rnd.uniform(0, 2 * math.pi)
        r = rnd.uniform(300, 390)
        x, y = 512 + r * math.cos(a), 500 + r * 0.8 * math.sin(a)
        if 330 < y < 680 and 220 < x < 800:
            continue
        w, h = rnd.uniform(14, 26), rnd.uniform(30, 48)
        rot = rnd.uniform(0, 180)
        piece = Image.new("RGBA", (int(80 * k), int(80 * k)))
        ImageDraw.Draw(piece).rounded_rectangle([(40 - w / 2) * k, (40 - h / 2) * k, (40 + w / 2) * k, (40 + h / 2) * k],
                                                radius=6 * k, fill=cols[i % 4] + (255,))
        piece = piece.rotate(rot, resample=Image.BICUBIC)
        d._image.alpha_composite(piece, (int((x - 40) * k), int((y - 40) * k)))


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    n = S * SS
    img = backdrop(256).resize((n, n), Image.BICUBIC).convert("RGBA")
    d = ImageDraw.Draw(img)
    confetti(d, n)
    pad(d, n, mono=False)
    fg = img.resize((S, S), Image.LANCZOS)
    fg.save(os.path.join(OUT, "foreground.png"))
    mono = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    pad(ImageDraw.Draw(mono), n, mono=True)
    mono.resize((S, S), Image.LANCZOS).save(os.path.join(OUT, "monochrome.png"))
    crop = int(S * 0.17)   # the legacy round icon shows the safe zone, a little bigger
    circ = fg.crop((crop, crop, S - crop, S - crop)).resize((S, S), Image.LANCZOS)
    mask = Image.new("L", (n, n), 0)
    ImageDraw.Draw(mask).ellipse([0, 0, n - 1, n - 1], fill=255)
    circ.putalpha(mask.resize((S, S), Image.LANCZOS))
    circ.save(os.path.join(OUT, "legacy.png"))
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
