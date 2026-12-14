"""Draws the radio's walkie-talkie picture to assets/ui/walkie.png.

A handheld police radio seen from the front: a rubber antenna, channel and volume knobs,
a red transmit light, a backlit screen, a speaker grille, the push-to-talk bar on the side
and an amber stripe. Drawn 4x larger and scaled down so the edges are smooth.

Usage:  python tools/icon/make_walkie.py      (needs Pillow)
"""
import pathlib

from PIL import Image, ImageDraw

S = 4  # drawn at 4x
W, H = 160, 256
OUT = pathlib.Path(__file__).resolve().parents[2] / "assets" / "ui" / "walkie.png"

INK = (14, 16, 12, 255)
BODY = (52, 56, 60, 255)
BODY_LIGHT = (74, 79, 85, 255)
BODY_DARK = (34, 37, 40, 255)
RUBBER = (30, 32, 34, 255)
AMBER = (240, 160, 80, 255)
SCREEN = (176, 196, 140, 255)
SCREEN_INK = (52, 66, 40, 255)


def box(d, x0, y0, x1, y1, fill, r=0, outline=None, width=0):
    d.rounded_rectangle([x0 * S, y0 * S, x1 * S, y1 * S], radius=r * S, fill=fill, outline=outline, width=width * S)


def main():
    img = Image.new("RGBA", (W * S, H * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # antenna: a thick rubber stub with a rounded cap and grip rings
    box(d, 30, 6, 52, 92, RUBBER, r=10, outline=INK, width=2)
    box(d, 35, 10, 40, 86, (58, 61, 64, 255), r=2)
    for y in range(30, 86, 10):
        box(d, 32, y, 50, y + 2, INK)
    # knobs on top: volume (left of centre) and channel (right), with ridges
    box(d, 66, 46, 88, 76, BODY_DARK, r=4, outline=INK, width=2)
    box(d, 106, 30, 134, 76, BODY_DARK, r=5, outline=INK, width=2)
    for x in range(110, 132, 5):
        box(d, x, 34, x + 2, 72, (70, 74, 78, 255))
    for x in range(70, 86, 5):
        box(d, x, 50, x + 2, 72, (70, 74, 78, 255))
    # transmit light
    d.ellipse([92 * S, 56 * S, 102 * S, 66 * S], fill=(225, 70, 60, 255), outline=INK, width=2 * S)
    d.ellipse([94 * S, 58 * S, 97 * S, 61 * S], fill=(255, 190, 180, 255))

    # push-to-talk bar on the left side
    box(d, 6, 100, 22, 166, BODY_DARK, r=5, outline=INK, width=2)
    for y in range(108, 160, 8):
        box(d, 9, y, 19, y + 3, (70, 74, 78, 255), r=1)

    # body, with a lit left edge and a shaded right edge
    box(d, 14, 72, 146, 250, BODY, r=18, outline=INK, width=3)
    box(d, 20, 80, 30, 240, BODY_LIGHT, r=5)
    box(d, 132, 84, 140, 238, BODY_DARK, r=4)

    # screen: channel number in blocky digits and a signal meter
    box(d, 36, 88, 124, 128, INK, r=6)
    box(d, 40, 92, 120, 124, SCREEN, r=4)
    # "16": a one and a six from bars
    box(d, 50, 98, 54, 118, SCREEN_INK)
    for (x0, y0, x1, y1) in [(60, 98, 74, 101), (60, 98, 63, 118), (60, 107, 74, 110), (60, 115, 74, 118), (71, 107, 74, 118)]:
        box(d, x0, y0, x1, y1, SCREEN_INK)
    for i, h in enumerate([4, 8, 12, 16]):
        box(d, 88 + i * 7, 118 - h, 92 + i * 7, 118, SCREEN_INK)

    # speaker grille
    box(d, 36, 138, 124, 202, BODY_DARK, r=10, outline=INK, width=2)
    for y in range(146, 198, 9):
        box(d, 46, y, 114, y + 4, INK, r=2)

    # three keys and the amber stripe
    for x in (48, 80, 112):
        d.ellipse([(x - 8) * S, 210 * S, (x + 8) * S, 226 * S], fill=BODY_DARK, outline=INK, width=2 * S)
        d.ellipse([(x - 4) * S, 213 * S, (x + 1) * S, 217 * S], fill=(80, 85, 90, 255))
    box(d, 30, 232, 130, 238, AMBER, r=3)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.resize((W, H), Image.LANCZOS).save(OUT)
    print(f"{OUT.name}: {OUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()
