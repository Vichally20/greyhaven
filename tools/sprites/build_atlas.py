#!/usr/bin/env python3
"""Build Grayhaven sprite atlases from assets.json (the SVG frames used by the web game).

Every frame is rendered at SCALE x its SVG size with rsvg-convert, trimmed to its visible pixels,
and shelf-packed into one PNG per group. The JSON index keeps the untrimmed source size and the
trim offset, so the game can draw a trimmed frame exactly where the full frame would have been.

Usage:  python3 build_atlas.py assets.json ../../assets/sprites  [--scale 2]
Needs:  rsvg-convert (librsvg) and Pillow.
"""
import argparse
import io
import json
import os
import subprocess
import sys

from PIL import Image

MAX_W = 2048
PAD = 2  # transparent gap between frames, avoids bleeding when the GPU filters


def render(svg: str, scale: float) -> Image.Image:
    png = subprocess.run(['rsvg-convert', '-z', str(scale), '-f', 'png'], input=svg.encode('utf-8'),
                         capture_output=True, check=True).stdout
    return Image.open(io.BytesIO(png)).convert('RGBA')


def pack(frames):
    """frames: list of (key, trimmed image). Returns (atlas, {key: (x, y)}). Tallest first, simple shelves."""
    order = sorted(frames, key=lambda f: (-f[1].height, -f[1].width))
    x = y = shelf_h = 0
    pos, used_w = {}, 0
    for key, im in order:
        if x + im.width + PAD > MAX_W:
            x, y, shelf_h = 0, y + shelf_h + PAD, 0
        pos[key] = (x, y)
        x += im.width + PAD
        shelf_h = max(shelf_h, im.height)
        used_w = max(used_w, x)
    h = y + shelf_h
    atlas = Image.new('RGBA', (used_w, h), (0, 0, 0, 0))
    for key, im in frames:
        atlas.paste(im, pos[key])
    return atlas, pos


def build_group(name, items, scale, out_dir):
    """items: {key: (svg, src_w, src_h)} with src sizes in SVG units."""
    trimmed, meta = [], {}
    for key, (svg, sw, sh) in items.items():
        im = render(svg, scale)
        box = im.getbbox() or (0, 0, 1, 1)
        crop = im.crop(box)
        trimmed.append((key, crop))
        meta[key] = {'ox': box[0], 'oy': box[1], 'w': crop.width, 'h': crop.height,
                     'sw': im.width, 'sh': im.height}
    atlas, pos = pack(trimmed)
    for key, (x, y) in pos.items():
        meta[key].update({'x': x, 'y': y})
    atlas.save(os.path.join(out_dir, f'{name}.png'), optimize=True)
    index = {'image': f'{name}.png', 'scale': scale, 'size': [atlas.width, atlas.height],
             'frames': dict(sorted(meta.items()))}
    with open(os.path.join(out_dir, f'{name}.json'), 'w') as f:
        json.dump(index, f, separators=(',', ':'))
    print(f'{name}: {len(meta)} frames, {atlas.width}x{atlas.height}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('assets')
    ap.add_argument('out_dir')
    ap.add_argument('--scale', type=float, default=2)
    a = ap.parse_args()
    data = json.load(open(a.assets))
    os.makedirs(a.out_dir, exist_ok=True)
    chars = {}
    for cid, c in data['chars'].items():
        for fk, svg in c['frames'].items():
            chars[f'{cid}/{fk}'] = (svg, c['size'], c['size'])
    cars = {k: (v['svg'], v['w'], v['h']) for k, v in data['cars'].items()}
    build_group('characters', chars, a.scale, a.out_dir)
    build_group('vehicles', cars, a.scale, a.out_dir)


if __name__ == '__main__':
    sys.exit(main())
