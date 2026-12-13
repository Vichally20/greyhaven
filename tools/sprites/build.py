import os, json, subprocess, zipfile
from PIL import Image

OUT = '/home/claude/sprites_out'
os.makedirs(f'{OUT}/svg', exist_ok=True)
os.makedirs(f'{OUT}/png', exist_ok=True)


def adj(hexc, f):
    h = hexc.lstrip('#')
    r, g, b = [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    if f >= 1:
        r, g, b = [int(c + (255 - c) * (f - 1)) for c in (r, g, b)]
    else:
        r, g, b = [int(c * f) for c in (r, g, b)]
    return '#%02x%02x%02x' % (r, g, b)


SPRITES = []


def add(name, label, group, w, h, inner):
    SPRITES.append(dict(name=name, label=label, group=group, w=w, h=h, inner=inner))


# ---------------------------------------------------------------- vehicles
def car(name, label, color, w=48, h=96, kind='sedan', extra='', wreck=False, damaged=False,
        roof_color=None, glass_cage=False):
    p = name
    bx, by, bw, bh = 5, 4, w - 10, h - 8
    rx = min(10, bw * 0.26)
    dk, lt = adj(color, 0.68), adj(color, 1.28)
    s = [f'<defs><linearGradient id="{p}-g" x1="0" x2="1" y1="0" y2="0">'
         f'<stop offset="0" stop-color="{dk}"/><stop offset="0.22" stop-color="{color}"/>'
         f'<stop offset="0.5" stop-color="{lt}"/><stop offset="0.78" stop-color="{color}"/>'
         f'<stop offset="1" stop-color="{dk}"/></linearGradient>'
         f'<linearGradient id="{p}-gl" x1="0" x2="1" y1="0" y2="1"><stop offset="0" stop-color="#5a7486"/>'
         f'<stop offset="0.45" stop-color="#22303a"/><stop offset="1" stop-color="#121a20"/></linearGradient>'
         f'<radialGradient id="{p}-soot"><stop offset="0" stop-color="#000" stop-opacity="0.75"/>'
         f'<stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient></defs>']
    s.append(f'<rect x="{bx + 2}" y="{by + 3}" width="{bw}" height="{bh}" rx="{rx}" fill="#000" opacity="0.3"/>')
    wh = 0.15 * bh
    for wy in (by + 0.11 * bh, by + 0.70 * bh):
        if wreck:
            s.append(f'<rect x="3" y="{wy + 2}" width="4" height="{wh - 4}" fill="#4a4a48"/>'
                     f'<rect x="{w - 7}" y="{wy + 2}" width="4" height="{wh - 4}" fill="#4a4a48"/>')
        else:
            s.append(f'<rect x="2" y="{wy}" width="6" height="{wh}" rx="1.5" fill="#161616"/>'
                     f'<rect x="{w - 8}" y="{wy}" width="6" height="{wh}" rx="1.5" fill="#161616"/>')
    s.append(f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="{rx}" fill="url(#{p}-g)" '
             f'stroke="#000" stroke-opacity="0.45" stroke-width="1"/>')
    glass = '#0d0d0d' if wreck else f'url(#{p}-gl)'
    rc = roof_color or adj(color, 1.1)
    if kind in ('sedan', 'hatch', 'suv', 'pickup'):
        y1 = by + 0.26 * bh
        y2 = by + 0.37 * bh
        y3 = by + {'sedan': 0.64, 'hatch': 0.74, 'suv': 0.82, 'pickup': 0.52}[kind] * bh
        y4 = y3 + (0.04 if kind == 'pickup' else 0.08) * bh
        s.append(f'<path d="M{w / 2 - 7} {by + 7}L{w / 2 - 5} {y1 - 2}M{w / 2 + 7} {by + 7}L{w / 2 + 5} {y1 - 2}" '
                 f'stroke="{dk}" stroke-width="1" opacity="0.6"/>')
        s.append(f'<path d="M{bx + 4} {y1}L{bx + bw - 4} {y1}L{bx + bw - 8} {y2}L{bx + 8} {y2}Z" fill="{glass}"/>')
        s.append(f'<rect x="{bx + 3}" y="{y2}" width="3" height="{y3 - y2}" fill="{glass}"/>'
                 f'<rect x="{bx + bw - 6}" y="{y2}" width="3" height="{y3 - y2}" fill="{glass}"/>')
        s.append(f'<rect x="{bx + 7}" y="{y2}" width="{bw - 14}" height="{y3 - y2}" rx="3" fill="{rc}"/>')
        s.append(f'<path d="M{bx + 8} {y3}L{bx + bw - 8} {y3}L{bx + bw - 5} {y4}L{bx + 5} {y4}Z" fill="{glass}"/>')
        if not wreck:
            s.append(f'<path d="M{bx + 7} {y1 + 1.5}L{bx + 14} {y1 + 1.5}" stroke="#fff" stroke-width="1.2" opacity="0.35"/>')
        if kind == 'suv':
            s.append(f'<path d="M{bx + 9} {y2 + 3}V{y3 - 3}M{bx + bw - 9} {y2 + 3}V{y3 - 3}" stroke="#2a2a2a" stroke-width="1.6"/>')
        if kind == 'pickup':
            bed_y = y4 + 2
            s.append(f'<rect x="{bx + 3}" y="{bed_y}" width="{bw - 6}" height="{by + bh - 4 - bed_y}" rx="2" fill="{adj(color, 0.5)}"/>')
            for i in range(1, 4):
                yy = bed_y + i * (by + bh - 4 - bed_y) / 4
                s.append(f'<path d="M{bx + 4} {yy}H{bx + bw - 4}" stroke="{adj(color, 0.38)}" stroke-width="1"/>')
        mirror_y = y1 + 1
        s.append(f'<rect x="{bx - 3}" y="{mirror_y}" width="4" height="4" rx="1" fill="{color}"/>'
                 f'<rect x="{bx + bw - 1}" y="{mirror_y}" width="4" height="4" rx="1" fill="{color}"/>')
    elif kind == 'van':
        y1, y2 = by + 0.08 * bh, by + 0.18 * bh
        s.append(f'<path d="M{bx + 4} {y1}L{bx + bw - 4} {y1}L{bx + bw - 6} {y2}L{bx + 6} {y2}Z" fill="{glass}"/>')
        s.append(f'<rect x="{bx + 3}" y="{y2 + 1}" width="{bw - 6}" height="{by + bh - 4 - y2}" rx="3" fill="{rc}"/>')
        s.append(f'<rect x="{bx - 3}" y="{y1 + 1}" width="4" height="4" rx="1" fill="{color}"/>'
                 f'<rect x="{bx + bw - 1}" y="{y1 + 1}" width="4" height="4" rx="1" fill="{color}"/>')
    elif kind == 'mil':
        y1, y2 = by + 0.30 * bh, by + 0.38 * bh
        s.append(f'<rect x="{bx + 4}" y="{y1}" width="{bw - 8}" height="{y2 - y1}" fill="{glass}"/>')
        s.append(f'<rect x="{bx + 3}" y="{y2 + 1}" width="{bw - 6}" height="{by + bh - 6 - y2}" rx="2" fill="{rc}"/>')
    if not wreck:
        hl = 0.2 * bw
        s.append(f'<rect x="{bx + 3}" y="{by + 1}" width="{hl}" height="3.5" rx="1.5" fill="#f4f1d0"/>'
                 f'<rect x="{bx + bw - 3 - hl}" y="{by + 1}" width="{hl}" height="3.5" rx="1.5" fill="#f4f1d0"/>'
                 f'<rect x="{bx + 3}" y="{by + bh - 3.5}" width="{hl}" height="2.5" rx="1" fill="#c0392b"/>'
                 f'<rect x="{bx + bw - 3 - hl}" y="{by + bh - 3.5}" width="{hl}" height="2.5" rx="1" fill="#c0392b"/>')
    s.append(extra)
    if glass_cage:
        y1, y2 = by + 0.26 * bh, by + 0.37 * bh
        s.append(f'<path d="M{bx + 6} {y1}V{y2}M{bx + 12} {y1}V{y2}M{bx + 18} {y1}V{y2}M{bx + 24} {y1}V{y2}M{bx + 30} {y1}V{y2}M{bx + 4} {(y1 + y2) / 2}H{bx + bw - 4}" stroke="#8a8c8f" stroke-width="1.2"/>')
    if damaged:
        y1 = by + 0.26 * bh
        s.append(f'<path d="M{w / 2} {y1 + 4}l-6 -2M{w / 2} {y1 + 4}l5 -3M{w / 2} {y1 + 4}l-3 5M{w / 2} {y1 + 4}l7 3" stroke="#dfe6ea" stroke-width="0.8" opacity="0.85"/>')
        s.append(f'<ellipse cx="{bx + 8}" cy="{by + 10}" rx="5" ry="4" fill="#000" opacity="0.28"/>'
                 f'<ellipse cx="{bx + bw - 7}" cy="{by + bh - 16}" rx="4" ry="6" fill="#000" opacity="0.25"/>')
        dy = by + 0.38 * bh
        s.append(f'<rect x="{bx + bw - 1}" y="{dy}" width="3" height="20" fill="{color}" stroke="#000" stroke-opacity="0.4" '
                 f'stroke-width="0.8" transform="rotate(-28 {bx + bw} {dy})"/>')
    if wreck:
        s.append(f'<ellipse cx="{w / 2}" cy="{h / 2}" rx="{bw / 2}" ry="{bh / 2.2}" fill="url(#{p}-soot)"/>')
        s.append(f'<ellipse cx="{bx + 9}" cy="{by + 18}" rx="5" ry="3" fill="#7a4022" opacity="0.8"/>'
                 f'<ellipse cx="{bx + bw - 10}" cy="{by + bh * 0.6}" rx="4" ry="6" fill="#6b3a22" opacity="0.8"/>'
                 f'<ellipse cx="{bx + 14}" cy="{by + bh - 14}" rx="6" ry="3" fill="#7a4022" opacity="0.7"/>')
    return ''.join(s)


add('car_sedan_red', 'Sedan', 'vehicles', 48, 96, car('car_sedan_red', '', '#a8322a'))
add('car_sedan_blue', 'Sedan (blue)', 'vehicles', 48, 96, car('car_sedan_blue', '', '#2f5d8a'))
add('car_hatch_white', 'Hatchback', 'vehicles', 46, 84, car('car_hatch_white', '', '#d9d6cc', w=46, h=84, kind='hatch'))
add('car_suv_grey', 'SUV', 'vehicles', 52, 100, car('car_suv_grey', '', '#5c636a', w=52, h=100, kind='suv'))
add('car_pickup_olive', 'Pickup', 'vehicles', 50, 104, car('car_pickup_olive', '', '#6b7a3a', w=50, h=104, kind='pickup'))

# taxi
tx = car('car_taxi', '', '#d9a520', extra=''.join(
    f'<rect x="{5 + (i % 2) * 0}" y="{44 + i * 4}" width="2.5" height="2" fill="{"#1a1a1a" if i % 2 == 0 else "#f2f0ea"}"/>'
    f'<rect x="{40.5}" y="{44 + i * 4}" width="2.5" height="2" fill="{"#1a1a1a" if i % 2 == 0 else "#f2f0ea"}"/>' for i in range(5))
    + '<rect x="18" y="47" width="12" height="6" rx="1.5" fill="#f4f1d0" stroke="#8a6a10" stroke-width="0.8"/>')
add('car_taxi', 'Taxi', 'vehicles', 48, 96, tx)

# police
pol = car('car_police', '', '#1d1f22', roof_color='#f2f0ea', extra=(
    '<rect x="5" y="37" width="3" height="24" fill="#f2f0ea"/><rect x="40" y="37" width="3" height="24" fill="#f2f0ea"/>'
    '<rect x="13" y="44" width="11" height="5" rx="1" fill="#d23a2e"/><rect x="24" y="44" width="11" height="5" rx="1" fill="#2e6bd2"/>'
    '<rect x="13" y="44" width="22" height="5" rx="1" fill="none" stroke="#111" stroke-width="0.8"/>'))
add('car_police', 'Police car', 'vehicles', 48, 96, pol)

# ambulance
amb = car('car_ambulance', '', '#ece9e2', w=52, h=110, kind='van', roof_color='#f6f4ef', extra=(
    '<rect x="5" y="40" width="3" height="60" fill="#c0392b"/><rect x="44" y="40" width="3" height="60" fill="#c0392b"/>'
    '<rect x="22" y="52" width="8" height="24" fill="#c0392b"/><rect x="14" y="60" width="24" height="8" fill="#c0392b"/>'
    '<rect x="12" y="25" width="14" height="5" rx="1" fill="#d23a2e"/><rect x="26" y="25" width="14" height="5" rx="1" fill="#2e6bd2"/>'
    '<rect x="14" y="88" width="10" height="8" fill="#c9c6bc"/><rect x="28" y="88" width="10" height="8" fill="#c9c6bc"/>'))
add('car_ambulance', 'Ambulance', 'vehicles', 52, 110, amb)

# military
mil = car('car_military', '', '#59603a', w=56, h=100, kind='mil', roof_color='#4f5634', extra=(
    '<ellipse cx="16" cy="70" rx="6" ry="9" fill="#3f4527" opacity="0.7"/><ellipse cx="38" cy="22" rx="7" ry="5" fill="#3f4527" opacity="0.7"/>'
    '<ellipse cx="40" cy="80" rx="5" ry="7" fill="#6e7548" opacity="0.7"/>'
    '<circle cx="28" cy="60" r="11" fill="#3f4527" stroke="#2a2e1a" stroke-width="2"/>'
    '<rect x="26.5" y="30" width="3" height="28" fill="#1e1f1a"/><circle cx="28" cy="60" r="4" fill="#2a2e1a"/>'
    '<circle cx="28" cy="91" r="5" fill="#161616" stroke="#3a3a38" stroke-width="2"/>'))
add('car_military', 'Military truck', 'vehicles', 56, 100, mil)

# armored survivor pickup
rivets = ''.join(f'<circle cx="{x}" cy="{y}" r="0.9" fill="#c9c6bc"/>' for x in (11, 21, 31, 41) for y in (9, 27))
spikes = ''.join(f'<path d="M{x} 4l2.5 -4 2.5 4z" fill="#b8b8b2"/>' for x in (8, 15, 22, 29, 36))
arm = car('car_armored', '', '#7a4a32', w=52, h=106, kind='pickup', glass_cage=True, extra=(
    '<rect x="8" y="7" width="36" height="22" rx="2" fill="#6f706b" stroke="#4a4a48" stroke-width="1"/>' + rivets + spikes +
    '<rect x="5" y="40" width="3" height="18" fill="#6f706b"/><rect x="44" y="40" width="3" height="18" fill="#6f706b"/>'
    '<circle cx="18" cy="76" r="6" fill="#4a5a6a" stroke="#2f3a44" stroke-width="1.5"/><circle cx="32" cy="76" r="6" fill="#4a5a6a" stroke="#2f3a44" stroke-width="1.5"/>'
    '<rect x="12" y="86" width="12" height="10" fill="#6e5a42" stroke="#4a3b2c" stroke-width="1"/><rect x="27" y="86" width="12" height="10" fill="#7a6448" stroke="#4a3b2c" stroke-width="1"/>'))
add('car_armored', 'Armored pickup', 'vehicles', 52, 106, arm)

add('car_damaged', 'Damaged sedan', 'vehicles', 48, 96, car('car_damaged', '', '#8a8f94', damaged=True))
add('car_wreck', 'Burnt wreck', 'vehicles', 48, 96, car('car_wreck', '', '#3a3330', wreck=True))

# bus
bus = ('<defs><linearGradient id="bus-g" x1="0" x2="1"><stop offset="0" stop-color="#9a7414"/><stop offset="0.2" stop-color="#d9a520"/>'
       '<stop offset="0.5" stop-color="#efc552"/><stop offset="0.8" stop-color="#d9a520"/><stop offset="1" stop-color="#9a7414"/></linearGradient></defs>'
       '<rect x="7" y="7" width="50" height="158" rx="6" fill="#000" opacity="0.3"/>'
       '<rect x="2" y="22" width="6" height="22" rx="1.5" fill="#161616"/><rect x="52" y="22" width="6" height="22" rx="1.5" fill="#161616"/>'
       '<rect x="2" y="122" width="6" height="22" rx="1.5" fill="#161616"/><rect x="52" y="122" width="6" height="22" rx="1.5" fill="#161616"/>'
       '<rect x="5" y="4" width="50" height="158" rx="6" fill="url(#bus-g)" stroke="#000" stroke-opacity="0.45"/>'
       '<path d="M9 8H51L49 20H11Z" fill="#22303a"/>'
       '<rect x="5" y="26" width="3" height="128" fill="#22303a"/><rect x="52" y="26" width="3" height="128" fill="#22303a"/>'
       '<rect x="11" y="24" width="38" height="134" rx="3" fill="#e9bd48"/>'
       '<path d="M11 60H49M11 100H49" stroke="#b8901c" stroke-width="1"/>'
       '<rect x="20" y="36" width="20" height="14" rx="2" fill="#c9c6bc" stroke="#8d8b84"/>'
       '<rect x="22" y="72" width="16" height="16" rx="1" fill="#b8901c"/><rect x="22" y="118" width="16" height="16" rx="1" fill="#b8901c"/>'
       '<rect x="9" y="5" width="9" height="3" rx="1" fill="#f4f1d0"/><rect x="42" y="5" width="9" height="3" rx="1" fill="#f4f1d0"/>'
       '<rect x="9" y="158" width="9" height="2.5" fill="#c0392b"/><rect x="42" y="158" width="9" height="2.5" fill="#c0392b"/>')
add('car_bus', 'School bus', 'vehicles', 60, 168, bus)


# ---------------------------------------------------------------- people
def person(name, size=40, torso='#4d6b3a', skin='#c68a5e', hair='#3b2a1e', pack=None, arms='side', frame=0,
           under='', over='', head_r=6.5, sh=(12, 7.5), helmet=None, hood=None, stains='', zombie=False):
    sc = size / 40
    s = [f'<g transform="scale({sc})">']
    s.append('<ellipse cx="22" cy="23" rx="13" ry="11" fill="#000" opacity="0.28"/>')
    feet = {0: ((15, 23), (25, 23)), 1: ((15, 11), (25, 31)), 2: ((15, 23), (25, 23)), 3: ((15, 31), (25, 11))}[frame]
    for fx, fy in feet:
        s.append(f'<ellipse cx="{fx}" cy="{fy}" rx="3" ry="4.2" fill="#2a2622"/>')
    s.append(under)
    sleeve = adj(torso, 0.85)
    if arms == 'fwd':
        lo = -1.5 if frame == 1 else 0
        ro = -1.5 if frame == 3 else 0
        s.append(f'<ellipse cx="12.5" cy="{9 + lo}" rx="3.2" ry="7" fill="{sleeve}"/><ellipse cx="27.5" cy="{9 + ro}" rx="3.2" ry="7" fill="{sleeve}"/>')
        s.append(f'<circle cx="12.5" cy="{3 + lo}" r="2.6" fill="{skin}"/><circle cx="27.5" cy="{3 + ro}" r="2.6" fill="{skin}"/>')
    elif arms == 'back':
        s.append(f'<ellipse cx="9" cy="27" rx="3.2" ry="6" fill="{sleeve}"/><ellipse cx="31" cy="27" rx="3.2" ry="6" fill="{sleeve}"/>')
        s.append(f'<circle cx="9" cy="32" r="2.5" fill="{skin}"/><circle cx="31" cy="32" r="2.5" fill="{skin}"/>')
    elif arms == 'aim':
        s.append(f'<ellipse cx="15" cy="13" rx="3.2" ry="6.5" fill="{sleeve}" transform="rotate(20 15 13)"/>'
                 f'<ellipse cx="28" cy="14" rx="3.2" ry="6.5" fill="{sleeve}"/>')
        s.append(f'<circle cx="17.5" cy="7.5" r="2.4" fill="{skin}"/><circle cx="28" cy="8.5" r="2.4" fill="{skin}"/>')
    else:
        ly, ry = {0: (21, 21), 1: (24, 17), 2: (21, 21), 3: (17, 24)}[frame]
        s.append(f'<ellipse cx="8" cy="{ly}" rx="3.5" ry="5.5" fill="{sleeve}"/><ellipse cx="32" cy="{ry}" rx="3.5" ry="5.5" fill="{sleeve}"/>')
        s.append(f'<circle cx="8.5" cy="{ly + 5}" r="2.5" fill="{skin}"/><circle cx="31.5" cy="{ry + 5}" r="2.5" fill="{skin}"/>')
    s.append(f'<ellipse cx="20" cy="21" rx="{sh[0]}" ry="{sh[1]}" fill="{torso}" stroke="{adj(torso, 0.6)}" stroke-width="0.8"/>')
    s.append(f'<ellipse cx="20" cy="19" rx="{sh[0] - 3}" ry="{sh[1] - 4}" fill="#fff" opacity="0.07"/>')
    s.append(stains)
    if pack:
        s.append(f'<rect x="13" y="23" width="14" height="9" rx="3" fill="{pack}" stroke="{adj(pack, 0.6)}" stroke-width="0.8"/>'
                 f'<path d="M15 23V19M25 23V19" stroke="{adj(pack, 0.6)}" stroke-width="1.2"/>')
    if helmet:
        s.append(f'<circle cx="20" cy="19" r="7.6" fill="{helmet}" stroke="{adj(helmet, 0.6)}" stroke-width="1.2"/>'
                 f'<circle cx="18" cy="17" r="2.5" fill="#fff" opacity="0.12"/>')
    elif hood:
        s.append(f'<circle cx="20" cy="19.5" r="7.4" fill="{hood}" stroke="{adj(hood, 0.6)}" stroke-width="1"/>'
                 f'<ellipse cx="20" cy="13.5" rx="3.6" ry="1.8" fill="{skin}"/>')
    else:
        s.append(f'<ellipse cx="20" cy="13.4" rx="3.3" ry="1.8" fill="{skin}"/>')
        s.append(f'<circle cx="20" cy="18.5" r="{head_r}" fill="{hair}"/>')
        if zombie:
            s.append(f'<circle cx="17.5" cy="20" r="2" fill="{skin}"/><circle cx="23" cy="16.5" r="1.4" fill="{skin}"/>')
        else:
            s.append(f'<circle cx="18" cy="16.5" r="2.2" fill="#fff" opacity="0.1"/>')
    s.append(over)
    s.append('</g>')
    return ''.join(s)


PEOPLE = [
    ('ppl_survivor', 'Survivor', 40, dict(pack='#6e5a42')),
    ('ppl_soldier', 'Soldier', 40, dict(torso='#5b6438', helmet='#4a5230', arms='aim',
                                         stains='<ellipse cx="15" cy="19" rx="3" ry="2" fill="#3f4627"/><ellipse cx="25" cy="23" rx="3.5" ry="2" fill="#3f4627"/>',
                                         under='<rect x="26.5" y="0.5" width="3" height="20" rx="1" fill="#1e1f1a"/>', pack='#4d5530')),
    ('ppl_medic', 'Medic', 40, dict(torso='#e6e2d6', skin='#8d5a3c', hair='#1e1a16', pack='#f2f0ea',
                                     over='<rect x="18.8" y="24.5" width="2.4" height="6" fill="#c0392b"/><rect x="17" y="26.3" width="6" height="2.4" fill="#c0392b"/>')),
    ('ppl_raider', 'Raider', 40, dict(torso='#26262a', hood='#2e2e33', skin='#b07a52',
                                       over='<rect x="14" y="12.6" width="12" height="2.4" rx="1" fill="#a8322a"/>',
                                       under='<rect x="33" y="14" width="3" height="16" rx="1.2" fill="#7a5a3a" transform="rotate(25 34 22)"/>')),
    ('ppl_civilian', 'Civilian', 40, dict(torso='#2f5d8a', skin='#e0b48a', hair='#c49a52')),
    ('ppl_zombie', 'Zombie', 40, dict(torso='#7a7466', skin='#8a9a6a', hair='#3a3a2a', arms='fwd', head_r=5.8, zombie=True,
                                       stains='<ellipse cx="16" cy="22" rx="3" ry="2.2" fill="#5a2a22" opacity="0.8"/><ellipse cx="25" cy="19" rx="2" ry="1.5" fill="#5a2a22" opacity="0.7"/>')),
    ('ppl_zombie_runner', 'Zombie runner', 40, dict(torso='#4a4f5a', skin='#9aa37a', hair='#2a2a22', arms='back', head_r=5.6, zombie=True,
                                                     stains='<ellipse cx="22" cy="23" rx="4" ry="2.2" fill="#6b1e1a" opacity="0.85"/>')),
    ('ppl_zombie_brute', 'Zombie brute', 56, dict(torso='#5a4a3e', skin='#7d8b5a', hair='#2f2f24', arms='fwd', sh=(14, 9), head_r=5.8, zombie=True,
                                                   stains='<ellipse cx="14" cy="20" rx="3" ry="2" fill="#6b1e1a" opacity="0.8"/><path d="M12 24L28 18" stroke="#8a8c8f" stroke-width="1.4"/>')),
]
for name, label, size, kw in PEOPLE:
    add(name, label, 'people', size, size, person(name, size=size, **kw))

WALK = [
    ('walk_survivor', 'Survivor walk', dict(pack='#6e5a42')),
    ('walk_zombie', 'Zombie walk', dict(torso='#7a7466', skin='#8a9a6a', hair='#3a3a2a', arms='fwd', head_r=5.8, zombie=True,
                                        stains='<ellipse cx="16" cy="22" rx="3" ry="2.2" fill="#5a2a22" opacity="0.8"/>')),
]
for name, label, kw in WALK:
    for i, fr in enumerate((1, 0, 3, 0)):
        add(f'{name}_{i + 1}', f'{label} {i + 1}', 'walk', 40, 40, person(f'{name}_{i + 1}', frame=fr, **kw))

# ---------------------------------------------------------------- export
for sp in SPRITES:
    doc = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{sp["w"]}" height="{sp["h"]}" '
           f'viewBox="0 0 {sp["w"]} {sp["h"]}">{sp["inner"]}</svg>')
    sp_svg = f'{OUT}/svg/{sp["name"]}.svg'
    open(sp_svg, 'w').write(doc)
    subprocess.run(['rsvg-convert', '-z', '2', '-o', f'{OUT}/png/{sp["name"]}@2x.png', sp_svg], check=True)


def sheet(names, fname, cols):
    ims = [(n, Image.open(f'{OUT}/png/{n}@2x.png')) for n in names]
    pad = 8
    cw = max(im.width for _, im in ims) + pad
    ch = max(im.height for _, im in ims) + pad
    rows = (len(ims) + cols - 1) // cols
    out = Image.new('RGBA', (cols * cw + pad, rows * ch + pad), (0, 0, 0, 0))
    atlas = {}
    for i, (n, im) in enumerate(ims):
        x = pad + (i % cols) * cw
        y = pad + (i // cols) * ch
        out.paste(im, (x, y), im)
        atlas[n] = dict(x=x, y=y, w=im.width, h=im.height)
    out.save(f'{OUT}/{fname}.png')
    return atlas


atlas = {}
atlas['vehicles'] = sheet([s['name'] for s in SPRITES if s['group'] == 'vehicles'], 'sheet_vehicles', 7)
atlas['people'] = sheet([s['name'] for s in SPRITES if s['group'] == 'people'], 'sheet_people', 8)
atlas['walk'] = sheet([s['name'] for s in SPRITES if s['group'] == 'walk'], 'sheet_walk_cycles', 4)
json.dump(dict(scale=2, facing='up (north)', sheets=dict(
    vehicles='sheet_vehicles.png', people='sheet_people.png', walk='sheet_walk_cycles.png'), frames=atlas),
    open(f'{OUT}/atlas.json', 'w'), indent=2)

with zipfile.ZipFile('/home/claude/grayhaven_sprites.zip', 'w', zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(OUT):
        for f in files:
            full = os.path.join(root, f)
            z.write(full, os.path.join('grayhaven_sprites', os.path.relpath(full, OUT)))

# ---------------------------------------------------------------- artboard
def cell(sp, scale):
    w, h = sp['w'] * scale, sp['h'] * scale
    return (f'<div style="display: flex; flex-direction: column; align-items: center; gap: 8px">'
            f'<div class="chk" style="padding: 10px; border-radius: 6px; display: flex; align-items: center; justify-content: center">'
            f'<svg width="{w:g}" height="{h:g}" viewBox="0 0 {sp["w"]} {sp["h"]}" role="img" aria-label="{sp["label"]} sprite">{sp["inner"]}</svg></div>'
            f'<span style="font: 500 12px/1.2 Inter, sans-serif; color: #d6d8cc">{sp["label"]}</span>'
            f'<span style="font: 400 11px/1 Inter, sans-serif; color: #9fa294">{sp["w"]}×{sp["h"]}</span></div>')


def section(title, note, group, scale):
    cells = ''.join(cell(s, scale) for s in SPRITES if s['group'] == group)
    return (f'<div style="display: flex; flex-direction: column; gap: 12px">'
            f'<div style="display: flex; align-items: baseline; gap: 12px"><h2 style="margin: 0; font: 700 22px/1 \'Barlow Condensed\', sans-serif; '
            f'letter-spacing: 0.04em; text-transform: uppercase; color: #f1efe6">{title}</h2>'
            f'<span style="font: 400 12px/1 Inter, sans-serif; color: #9fa294">{note}</span></div>'
            f'<div style="display: flex; flex-wrap: wrap; align-items: flex-end; gap: 16px">{cells}</div></div>')


html = f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Grayhaven sprite sheet</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700&family=Inter:wght@400;500;600&display=swap">
<style>
body{{margin:0;background:#12140f}}
a{{color:#5fd39a}}a:hover{{color:#8fe6b9}}
.chk{{background-color:#2a2d27;background-image:linear-gradient(45deg,#33372f 25%,transparent 25%,transparent 75%,#33372f 75%),linear-gradient(45deg,#33372f 25%,transparent 25%,transparent 75%,#33372f 75%);background-size:16px 16px;background-position:0 0,8px 8px}}
</style>
</helmet>
<div style="width: 1440px; height: 960px; box-sizing: border-box; padding: 40px 48px; background: #12140f; color: #f1efe6; font-family: Inter, sans-serif; display: flex; flex-direction: column; gap: 28px">
<div style="display: flex; flex-direction: column; gap: 6px">
<span style="font: 600 11px/1 Inter, sans-serif; letter-spacing: 0.16em; color: #9fa294">GRAYHAVEN · SPRITE SHEET</span>
<h1 style="margin: 0; font: 700 44px/1 'Barlow Condensed', sans-serif; letter-spacing: 0.02em; color: #f1efe6">Cars and people</h1>
<p style="margin: 0; font: 400 14px/1.4 Inter, sans-serif; color: #c4c6b9">Top-down sprites, all facing up (north). Rotate them in your engine for other directions. Sizes are in px at 1×.</p>
</div>
{section("Vehicles", "Shown at 1.25×", "vehicles", 1.25)}
{section("People", "Shown at 2×", "people", 2)}
{section("Walk cycles", "4 frames each, loop 1-2-3-4 · shown at 2×", "walk", 2)}
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":1440,"height":960}}}}'>
class Component extends DCLogic {{
renderVals() {{
return {{}};
}}
}}
</script>
</body>
</html>
'''
os.makedirs('/home/claude/mapcanvas/project', exist_ok=True)
open('/home/claude/mapcanvas/project/Sprites.dc.html', 'w').write(html)
print(len(SPRITES), 'sprites')
