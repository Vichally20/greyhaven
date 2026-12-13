"""Draws the Grayhaven app icon: a police shield in the game's green and paper colours.

Writes the Android adaptive icon (foreground, monochrome, background colour), the legacy
square icons for Android 7 and older, and the 512 px Play Store icon.

    python tools/icon/make_icon.py

Needs Pillow and numpy.
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
RES = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
STORE = os.path.join(ROOT, 'store')

S = 1024  # drawing size of the 108 dp adaptive canvas
C = S / 2

INK = (0x14, 0x16, 0x0F)
CARD = (0x1A, 0x1D, 0x16)
GREEN = (0x5F, 0xD3, 0x9A)
PAPER = (0xF1, 0xEF, 0xE6)
RED = (0xFF, 0x5A, 0x4E)
BLUE = (0x4A, 0xA8, 0xFF)


def bezier(p0, p1, p2, p3, n=40):
    t = np.linspace(0, 1, n)[:, None]
    p0, p1, p2, p3 = (np.array(p, float) for p in (p0, p1, p2, p3))
    return ((1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3).tolist()


def shield(scale=1.0):
    """The badge outline around the centre, in drawing pixels."""
    k = scale
    pts = []
    pts += bezier((-235, -200), (-160, -205), (-80, -235), (0, -285), 30)       # left shoulder up to the peak
    pts += bezier((0, -285), (80, -235), (160, -205), (235, -200), 30)          # peak down to the right shoulder
    pts += bezier((235, -200), (240, -40), (235, 110), (0, 290), 40)            # right side down to the tip
    pts += bezier((0, 290), (-235, 110), (-240, -40), (-235, -200), 40)         # tip back up the left side
    return [(C + x * k, C + y * k) for x, y in pts]


def star(r_out, r_in, cx, cy, n=5):
    pts = []
    for i in range(n * 2):
        a = -np.pi / 2 + i * np.pi / n
        r = r_out if i % 2 == 0 else r_in
        pts.append((cx + r * np.cos(a), cy + r * np.sin(a)))
    return pts


def foreground():
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    # soft drop shadow under the badge
    sh = Image.new('L', (S, S), 0)
    ImageDraw.Draw(sh).polygon([(x + 10, y + 22) for x, y in shield()], fill=150)
    sh = sh.filter(ImageFilter.GaussianBlur(22))
    img.paste((0, 0, 0, 255), (0, 0), sh)

    d = ImageDraw.Draw(img)
    d.polygon(shield(), fill=GREEN + (255,))          # green rim
    d.polygon(shield(0.89), fill=CARD + (255,))       # dark face
    d.line(shield(0.80) + [shield(0.80)[0]], fill=GREEN + (90,), width=6)  # inner bevel line

    # light bar across the top of the badge
    d.rounded_rectangle((C - 118, C - 178, C - 10, C - 140), radius=16, fill=RED + (255,))
    d.rounded_rectangle((C + 10, C - 178, C + 118, C - 140), radius=16, fill=BLUE + (255,))

    # star
    d.polygon(star(132, 56, C, C + 30), fill=PAPER + (255,))
    return img


def monochrome():
    """Android 13 themed icon: one colour, the system tints it."""
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon(shield(), fill=(255, 255, 255, 255))
    d.polygon(shield(0.89), fill=(0, 0, 0, 0))
    d.rounded_rectangle((C - 118, C - 178, C - 10, C - 140), radius=16, fill=(255, 255, 255, 255))
    d.rounded_rectangle((C + 10, C - 178, C + 118, C - 140), radius=16, fill=(255, 255, 255, 255))
    d.polygon(star(132, 56, C, C + 30), fill=(255, 255, 255, 255))
    return img


def background():
    """Ink with a faint green glow behind the badge."""
    y, x = np.mgrid[0:S, 0:S]
    r = np.hypot(x - C, y - C) / (S * 0.6)
    glow = np.clip(1 - r, 0, 1) ** 2
    arr = np.zeros((S, S, 3), float)
    for i in range(3):
        arr[..., i] = INK[i] + (GREEN[i] - INK[i]) * 0.10 * glow
    return Image.fromarray(arr.astype(np.uint8), 'RGB').convert('RGBA')


def full(crop_dp):
    """Background + badge, cropped to the middle crop_dp of the 108 dp canvas."""
    img = Image.alpha_composite(background(), foreground())
    m = (108 - crop_dp) / 2 / 108 * S
    return img.crop((int(m), int(m), int(S - m), int(S - m)))


def rounded(img, radius_frac):
    mask = Image.new('L', img.size, 0)
    w, h = img.size
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=int(w * radius_frac), fill=255)
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def main():
    fg, mono, bg = foreground(), monochrome(), background()
    legacy = rounded(full(76), 0.18)
    for name, k in DENSITIES.items():
        folder = os.path.join(RES, f'mipmap-{name}')
        os.makedirs(folder, exist_ok=True)
        a = round(108 * k)
        fg.resize((a, a), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher_foreground.png'))
        mono.resize((a, a), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher_monochrome.png'))
        bg.resize((a, a), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher_background.png'))
        b = round(48 * k)
        legacy.resize((b, b), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher.png'))

    anydpi = os.path.join(RES, 'mipmap-anydpi-v26')
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, 'ic_launcher.xml'), 'w', newline='\n') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
                '</adaptive-icon>\n')

    # splash: the badge alone, centred on the ink background (see drawable/launch_background.xml)
    splash = os.path.join(RES, 'drawable-nodpi')
    os.makedirs(splash, exist_ok=True)
    fg.crop((int(C - 330), int(C - 330), int(C + 330), int(C + 330))).resize((288, 288), Image.LANCZOS) \
        .save(os.path.join(splash, 'splash_badge.png'))

    os.makedirs(STORE, exist_ok=True)
    full(80).resize((512, 512), Image.LANCZOS).convert('RGB').save(os.path.join(STORE, 'icon-512.png'))
    print('icons written')


if __name__ == '__main__':
    main()
