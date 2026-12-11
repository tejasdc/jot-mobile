#!/usr/bin/env python3
"""Cut the app's Gari pictures from the Icon Composer layers. Needs Pillow; run from anywhere.

The key and the app draw Gari writing from two pictures, the sheet and the quill
(JotGariArt), plus one still of both for the places that show the mark. All share one
square cut of the 1024 px canvas, the framing of keyboard/gari-key@3x.png, so the
picture does not move when the resting key becomes the writing one.
"""
import pathlib

from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
COMPOSER = ROOT / "docs/design/gari/gpt-6.2-astra/production/composer"
SHARED = ROOT / "ios/HEXShared/Jot/Art"
APP = ROOT / "ios/HEXMobile/Jot/Art"
CUT = (67, 44, 970, 947)  # JotGariArt's nib and ink lines are fractions of this square.


def layer(name):
    return Image.open(COMPOSER / name).convert("RGBA")


def repaired_scroll():
    """The scroll layer has a smear where the quill covered its right roll, which shows as
    soon as the quill moves. The roll is a straight cylinder, so repaint the smear from the
    clean stretches of the roll above and below it, and the paper beside it from further left."""
    scroll = layer("02-scroll.png")
    source = scroll.load()
    patched = scroll.copy()
    target = patched.load()
    x0, y0 = 476, 440                     # a point on the roll's left edge
    ux, uy = 0.620, 0.785                 # along the roll
    nx, ny = 0.785, -0.620                # across it
    above, below = (22, 72), (228, 262)   # clean stretches, along the roll

    def sample(s, t):
        return source[round(x0 + ux * s + nx * t), round(y0 + uy * s + ny * t)]

    def mirrored(distance, length):
        phase = distance % (2 * length)
        return phase if phase < length else 2 * length - phase

    for y in range(440, 682):
        for x in range(474, 690):
            if not source[x, y][3]:
                continue
            s = (x - x0) * ux + (y - y0) * uy
            t = (x - x0) * nx + (y - y0) * ny
            if -2 <= t <= 64:
                if not above[1] <= s <= below[0]:
                    continue
                w = (s - above[1]) / (below[0] - above[1])
                w = w * w * (3 - 2 * w)
                high = sample(above[1] - mirrored(s - above[1], above[1] - above[0]), t)
                low = sample(below[0] + mirrored(below[0] - s, below[1] - below[0]), t)
                target[x, y] = tuple(round(a * (1 - w) + b * w) for a, b in zip(high, low))[:3] + (source[x, y][3],)
            elif t < -2:
                target[x, y] = source[x - 92, y + 6][:3] + (source[x, y][3],)
    smear = Image.new("L", scroll.size)
    ImageDraw.Draw(smear).polygon(
        [(556, 462), (580, 474), (674, 580), (652, 600), (606, 640), (548, 668), (482, 674), (486, 628),
         (524, 596), (538, 540), (548, 505)], fill=255)
    return Image.composite(patched, scroll, smear.filter(ImageFilter.GaussianBlur(4)))


def cut(image, side, name):
    image.crop(CUT).resize((side, side), Image.LANCZOS).save(name, optimize=True)


def main():
    scroll, quill = repaired_scroll(), layer("04-feather.png")
    for folder, prefix, side in ((SHARED, "gari-key", 120), (APP, "gari-app", 384)):
        cut(scroll, side, folder / f"{prefix}-scroll.png")
        cut(quill, side, folder / f"{prefix}-quill.png")
    whole = layer("02-scroll.png")
    whole.alpha_composite(layer("03-ink.png"))
    whole.alpha_composite(quill)
    mark = SHARED / "JotArt.xcassets/gari-mark.imageset"
    mark.mkdir(parents=True, exist_ok=True)
    cut(whole, 192, mark / "gari-mark.png")


if __name__ == "__main__":
    main()
