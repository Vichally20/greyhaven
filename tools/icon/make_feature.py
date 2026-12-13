"""Builds the Play Store feature graphic (1024 x 500) from a standoff screenshot.

    python tools/icon/make_feature.py

Reads store/screenshots/01-standoff.png (taken at 2160 x 1080) and writes
store/feature-graphic.png. Uses Windows' Bahnschrift for the condensed headline.
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SRC = os.path.join(ROOT, 'store', 'screenshots', '01-standoff.png')
OUT = os.path.join(ROOT, 'store', 'feature-graphic.png')
FONT = r'C:\Windows\Fonts\bahnschrift.ttf'

W, H = 1024, 500
INK = np.array([0x14, 0x16, 0x0F], float)
GREEN = (0x5F, 0xD3, 0x9A)
PAPER = (0xF1, 0xEF, 0xE6)


def font(size, style):
    f = ImageFont.truetype(FONT, size)
    f.set_variation_by_name(style)
    return f


def main():
    shot = Image.open(SRC).convert('RGB')
    # the street with the robbers' truck, clear of the HUD and the sticks
    art = shot.crop((380, 175, 1609, 775)).resize((W, H), Image.LANCZOS)
    a = np.asarray(art, float)
    # darken from the left so the title reads, fading out by two thirds across
    x = np.linspace(0, 1, W)[None, :, None]
    k = np.clip(1 - x / 0.68, 0, 1) ** 1.3 * 0.9 + 0.12
    a = a * (1 - k) + INK * k
    img = Image.fromarray(a.astype(np.uint8))
    d = ImageDraw.Draw(img)
    d.text((56, 112), 'GRAYHAVEN PD', font=font(30, 'SemiBold'), fill=GREEN, spacing=0)
    head = font(104, 'Bold Condensed')
    d.text((52, 150), 'HEIST ON', font=head, fill=PAPER)
    d.text((52, 252), 'ROUTE 9', font=head, fill=PAPER)
    d.text((56, 380), 'Six scenes, one crew. Bring them in.', font=font(28, 'Regular'), fill=(0xC4, 0xC6, 0xB9))
    img.save(OUT)
    print('feature graphic written')


if __name__ == '__main__':
    main()
