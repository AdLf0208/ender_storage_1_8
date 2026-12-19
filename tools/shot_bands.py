#!/usr/bin/env python3
"""Count band-coloured pixels in an EnderStorage screenshot.

usage: shot_bands.py <png> blue|white|teal|red
       shot_bands.py <png> dial      (prints "count width height" of the
                                      dial's red family, the bounding box)
       shot_bands.py <png> tealbox   (prints "count width height" of the
                                      chest model's teal family)
       shot_bands.py diff <a.png> <b.png>

Reads the central region of the frame (where `ctl look-at-block` puts the
looked-at chest) and counts pixels of a wool band's colour family. The rules
are the ones measured against the vanilla textures (26.3 assets,
`entity/chest/ender.png` vs `block/<colour>_wool.png`): each matches
256/256 texels of its wool and 0 of the ender chest texture at full bright,
0-1 at a face's 0.8 shading - so a count above the threshold is the band,
not the chest's own texture.

`diff` counts pixels that changed between two frames of the same view (any
channel by more than 25): the lid-angle leg compares the same chest closed,
open and closed again.
"""
import sys

from PIL import Image

RULES = {
    "blue": lambda r, g, b: b > 80 and b - r > 45 and b - g > 30,
    "white": lambda r, g, b: min(r, g, b) > 150 and max(r, g, b) - min(r, g, b) < 40,
    "teal": lambda r, g, b: g - r > 5 and b - r > 5 and 15 < g < 120 and 15 < b < 120 and r < 80,
    "red": lambda r, g, b: r > 120 and r - g > 70 and r - b > 70,
    # Water drawn by `fluid_box` is the water still sprite tinted 0x3F76E4: the
    # texture's greys 165..255 become (40,76,147)..(63,118,228), so g - r >= 36
    # and b - g >= 71. A wool band's blue (60,68,170) has g - r = 8 and is kept
    # out; the cauldron's greys have b - g = 0.
    "water": lambda r, g, b: g - r >= 20 and b - g >= 40 and b >= 110 and g >= 60,
}


def region(path):
    """The central region of the frame (RGB bytes), as the chest fills it."""
    image = Image.open(path).convert("RGB")
    width, height = image.size
    box = (int(width * 0.35), int(height * 0.35), int(width * 0.65), int(height * 0.70))
    return image.crop(box).tobytes()


def count(path, rule):
    raw = region(path)
    return sum(1 for i in range(0, len(raw), 3) if rule(raw[i], raw[i + 1], raw[i + 2]))


def dial(path):
    """The dial's red pixels: "count width height" of their bounding box."""
    image = Image.open(path).convert("RGB")
    width, height = image.size
    box = (int(width * 0.35), int(height * 0.35), int(width * 0.65), int(height * 0.70))
    raw = image.crop(box).tobytes()
    rule = RULES["red"]
    xs, ys = [], []
    for i in range(0, len(raw), 3):
        if rule(raw[i], raw[i + 1], raw[i + 2]):
            xs.append((i // 3) % (box[2] - box[0]))
            ys.append((i // 3) // (box[2] - box[0]))
    if not xs:
        print("0 0 0")
        return
    print(len(xs), max(xs) - min(xs) + 1, max(ys) - min(ys) + 1)


def tealbox(path):
    """The chest model's teal pixels: "count width height" of their bounding box."""
    image = Image.open(path).convert("RGB")
    width, _ = image.size
    raw = image.tobytes()
    rule = RULES["teal"]
    xs, ys = [], []
    for i in range(0, len(raw), 3):
        if rule(raw[i], raw[i + 1], raw[i + 2]):
            xs.append((i // 3) % width)
            ys.append((i // 3) // width)
    if not xs:
        print("0 0 0")
        return
    print(len(xs), max(xs) - min(xs) + 1, max(ys) - min(ys) + 1)


def diff(a, b):
    first, second = region(a), region(b)
    if len(first) != len(second):
        raise SystemExit("frames differ in size")
    return sum(
        1
        for i in range(0, len(first), 3)
        if max(
            abs(first[i] - second[i]),
            abs(first[i + 1] - second[i + 1]),
            abs(first[i + 2] - second[i + 2]),
        )
        > 25
    )


def main(argv):
    if len(argv) == 3 and argv[0] == "diff":
        print(diff(argv[1], argv[2]))
        return 0
    if len(argv) == 2 and argv[1] == "dial":
        dial(argv[0])
        return 0
    if len(argv) == 2 and argv[1] == "tealbox":
        tealbox(argv[0])
        return 0
    if len(argv) == 2 and argv[1] in RULES:
        print(count(argv[0], RULES[argv[1]]))
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
