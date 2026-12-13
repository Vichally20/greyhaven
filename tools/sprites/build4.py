"""Grayhaven character and vehicle sprite definitions (SVG builders), used by export_assets.py."""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
import os, json, math, re, subprocess, zipfile, shutil
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

# ---- reuse the vehicle builders from build.py, with shadows marked so they can be swapped for a rotation-safe one
src = open(os.path.join(HERE, 'build.py')).read().split('# ---------------------------------------------------------------- people')[0]
src = src.replace("OUT = '/home/claude/sprites_out'", "OUT = os.path.join(HERE, '_unused')")
src = src.replace("os.makedirs(f'{OUT}/svg', exist_ok=True)\nos.makedirs(f'{OUT}/png', exist_ok=True)", "")
src = src.replace(
    """s.append(f'<rect x="{bx + 2}" y="{by + 3}" width="{bw}" height="{bh}" rx="{rx}" fill="#000" opacity="0.3"/>')""",
    """s.append(f'<g data-shadow="1"><rect x="{bx + 2}" y="{by + 3}" width="{bw}" height="{bh}" rx="{rx}" fill="#000" opacity="0.3"/></g>')""")
src = src.replace("""'<rect x="7" y="7" width="50" height="158" rx="6" fill="#000" opacity="0.3"/>'""",
                  """'<g data-shadow="1"><rect x="7" y="7" width="50" height="158" rx="6" fill="#000" opacity="0.3"/></g>'""")
src = src.replace('bus-g', 'car_bus-g')
exec(src)
VEHICLES = [s for s in SPRITES if s['group'] == 'vehicles']
assert all('data-shadow' in v['inner'] for v in VEHICLES)

OUT = os.path.join(HERE, '_out')
TMP = os.path.join(HERE, '_tmp')
for d in (OUT, TMP):
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)

DIRS = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW']


def noshadow(inner):
    return re.sub(r'<g data-shadow="1">.*?</g>', '', inner)


def star(cx, cy, r1, r2, n=8, fill='#ffd27a'):
    pts = []
    for i in range(n * 2):
        r = r1 if i % 2 == 0 else r2
        a = math.pi * i / n - math.pi / 2
        pts.append(f'{cx + r * math.cos(a):.2f},{cy + r * math.sin(a):.2f}')
    return f'<polygon points="{" ".join(pts)}" fill="{fill}"/>'


# ---------------------------------------------------------------- characters
def limb(x1, y1, x2, y2, fill, rx=3.1):
    dx, dy = x2 - x1, y2 - y1
    L = math.hypot(dx, dy)
    ang = math.degrees(math.atan2(-dx, dy))
    cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
    return (f'<ellipse cx="{cx:.2f}" cy="{cy:.2f}" rx="{rx}" ry="{L / 2 + 1.2:.2f}" fill="{fill}" '
            f'transform="rotate({ang:.2f} {cx:.2f} {cy:.2f})"/>')


def arms_svg(kind, sinp, skin, sleeve, v=0):
    e = lambda cx, cy, rot=0: (f'<ellipse cx="{cx:.2f}" cy="{cy:.2f}" rx="3.3" ry="6" fill="{sleeve}"'
                               + (f' transform="rotate({rot} {cx:.2f} {cy:.2f})"' if rot else '') + '/>')
    hnd = lambda cx, cy: f'<circle cx="{cx:.2f}" cy="{cy:.2f}" r="2.5" fill="{skin}"/>'
    if kind == 'side':
        la, ra = 21 + 3.5 * sinp, 21 - 3.5 * sinp
        return e(8, la) + e(32, ra) + hnd(8.5, la + 5) + hnd(31.5, ra + 5), (31.5, ra + 5)
    if kind == 'fwd':
        lo, ro = -1.5 * sinp, 1.5 * sinp
        return e(12.5, 9 + lo) + e(27.5, 9 + ro) + hnd(12.5, 3 + lo) + hnd(27.5, 3 + ro), None
    if kind == 'back':
        lo = 1.5 * sinp
        return e(9, 27 + lo) + e(31, 27 - lo) + hnd(9, 32 + lo) + hnd(31, 32 - lo), None
    if kind == 'rifle':
        # right hand on the pistol grip, left arm reaching forward to the handguard
        return (limb(30, 19, 32.5, 14, sleeve) + limb(32.5, 14, 29.2, 11.5, sleeve) +
                limb(10, 18, 16, 6, sleeve) + limb(16, 6, 28.3, -4.5, sleeve) +
                hnd(29.2, 11.5) + hnd(28.3, -4.5)), None
    if kind == 'aim':
        return e(15, 13, 20) + e(28, 14) + hnd(17.5, 7.5) + hnd(28, 8.5), None
    if kind == 'aim2':
        return e(16, 13, 25) + e(24, 13, -25) + hnd(18.8, 7.5) + hnd(21.2, 7.5), None
    if kind == 'up':
        return e(11, 15, -30) + e(29, 15, 30) + hnd(9, 10 - v) + hnd(31, 10 + v), None
    if kind == 'lunge':
        return e(10, 8, -20) + e(30, 8, 20) + hnd(7.5, 2) + hnd(32.5, 2), None
    if kind == 'claw':
        return e(16, 7, 15) + e(24, 7, -15) + hnd(18, 1.5) + hnd(22, 1.5), None
    if kind == 'windup':
        return e(8, 21) + e(31, 25, 30) + hnd(8.5, 26) + hnd(33, 29), (33, 29)
    if kind == 'swing':
        return e(8, 21) + e(25, 11, -40) + hnd(8.5, 26) + hnd(21, 6), (21, 6)
    raise ValueError(kind)


def bat(hx, hy, rot):
    return (f'<rect x="{hx - 1.5:.2f}" y="{hy:.2f}" width="3" height="16" rx="1.3" fill="#7a5a3a" '
            f'stroke="#4a3622" stroke-width="0.6" transform="rotate({rot} {hx:.2f} {hy:.2f})"/>')


PISTOL = '<rect x="19" y="1.5" width="2.2" height="6" rx="0.6" fill="#1e1f1a"/>'
RIFLE = '<rect x="26.5" y="0.5" width="3" height="20" rx="1" fill="#1e1f1a"/>'
RIFLE2 = ('<rect x="26.3" y="12.5" width="4.4" height="8.5" rx="1.2" fill="#2a2b26"/>'
          '<rect x="26.8" y="-1" width="3.4" height="13.5" rx="0.8" fill="#1e1f1a"/>'
          '<rect x="27.4" y="-0.5" width="1" height="12" fill="#4a4c45"/>'
          '<rect x="29.9" y="4" width="2.8" height="4.8" rx="0.6" fill="#2a2b26"/>'
          '<rect x="27" y="-8" width="3" height="7" rx="0.6" fill="#33352f"/>'
          '<rect x="27.8" y="-13" width="1.4" height="5" fill="#141512"/>'
          '<rect x="27.5" y="9" width="2" height="3" rx="0.5" fill="#141512"/>')
MEDKIT = ('<rect x="15" y="-0.5" width="10" height="7" rx="1" fill="#f2f0ea" stroke="#8d8b84" stroke-width="0.8"/>'
          '<rect x="19.2" y="0.5" width="1.6" height="5" fill="#c0392b"/><rect x="17.5" y="2.2" width="5" height="1.6" fill="#c0392b"/>')


def person_svg(c, phase=None, pose=None, breathe=False, v=0, fx=''):
    sc = c.get('scale', 1)
    torso, skin, hair = c['torso'], c['skin'], c.get('hair', '#3b2a1e')
    sh = c.get('sh', (12, 7.5))
    if breathe:
        sh = (sh[0] * 1.04, sh[1] * 1.1)
    sleeve = adj(torso, 0.85)
    sinp = math.sin(phase) if phase is not None else 0.0
    kind = pose or c['arms']
    s = [f'<g transform="scale({sc})"><g transform="translate(20 19)">',
         '<g data-shadow="1"><ellipse cx="22" cy="23" rx="13" ry="11" fill="#000" opacity="0.28"/></g>']
    for fxp, fyp in ((15, 23 - 11 * sinp), (25, 23 + 11 * sinp)):
        s.append(f'<ellipse cx="{fxp}" cy="{fyp:.2f}" rx="3" ry="4.2" fill="#2a2622"/>')
    dy = -2 if kind in ('lunge', 'claw') else 0
    s.append(f'<g transform="translate(0 {dy}) rotate({3 * sinp:.2f} 20 21)">')
    arms, hand = arms_svg(kind, sinp, skin, sleeve, v)
    gear = c.get('gear')
    under = ''
    if gear == 'rifle' and kind == 'rifle':
        under += RIFLE2
    if gear == 'rifle' and kind == 'aim':
        under += RIFLE
    if gear == 'bat' and hand:
        under += bat(hand[0], hand[1], {'side': -20, 'windup': -45, 'swing': 135}[kind])
    if kind == 'aim2' and gear != 'medkit':
        under += PISTOL
    if kind == 'aim2' and gear == 'medkit':
        under += MEDKIT
    if kind != 'rifle':
        s.append(under + arms)
    s.append(f'<ellipse cx="20" cy="21" rx="{sh[0]:.2f}" ry="{sh[1]:.2f}" fill="{torso}" stroke="{adj(torso, 0.6)}" stroke-width="0.8"/>')
    s.append(f'<ellipse cx="20" cy="19" rx="{sh[0] - 3:.2f}" ry="{sh[1] - 4:.2f}" fill="#fff" opacity="0.07"/>')
    s.append(c.get('stains', ''))
    pack = c.get('pack')
    if pack:
        s.append(f'<rect x="13" y="23" width="14" height="9" rx="3" fill="{pack}" stroke="{adj(pack, 0.6)}" stroke-width="0.8"/>'
                 f'<path d="M15 23V19M25 23V19" stroke="{adj(pack, 0.6)}" stroke-width="1.2"/>')
    if kind == 'rifle':
        s.append(under + arms)
    elif gear == 'rifle':
        s.append('<path d="M12 14L29 27" stroke="#3a3226" stroke-width="1.1" opacity="0.9"/>'
                 f'<g transform="translate(19 22) rotate(-37) scale(0.9) translate(-28.5 -4)">{RIFLE2}</g>')
    if c.get('hat'):
        s.append(c['hat'])
    elif c.get('helmet'):
        hm = c['helmet']
        s.append(f'<circle cx="20" cy="19" r="7.6" fill="{hm}" stroke="{adj(hm, 0.6)}" stroke-width="1.2"/>'
                 f'<circle cx="18" cy="17" r="2.5" fill="#fff" opacity="0.12"/>')
    elif c.get('hood'):
        hd = c['hood']
        s.append(f'<circle cx="20" cy="19.5" r="7.4" fill="{hd}" stroke="{adj(hd, 0.6)}" stroke-width="1"/>'
                 f'<ellipse cx="20" cy="13.5" rx="3.6" ry="1.8" fill="{skin}"/>')
    else:
        s.append(f'<ellipse cx="20" cy="13.4" rx="3.3" ry="1.8" fill="{skin}"/>')
        s.append(f'<circle cx="20" cy="18.5" r="{c.get("head_r", 6.5)}" fill="{hair}"/>')
        if c.get('zombie'):
            s.append(f'<circle cx="17.5" cy="20" r="2" fill="{skin}"/><circle cx="23" cy="16.5" r="1.4" fill="{skin}"/>')
        else:
            s.append('<circle cx="18" cy="16.5" r="2.2" fill="#fff" opacity="0.1"/>')
    s.append(c.get('over', ''))
    s.append(fx)
    s.append('</g></g></g>')
    return ''.join(s)


FLASH_PISTOL = star(20.1, -2, 5, 2) + star(20.1, -2, 2.6, 1.1, fill='#fff6c8')
FLASH_RIFLE = star(28, -3, 5.5, 2.2) + star(28, -3, 2.8, 1.2, fill='#fff6c8') + \
    '<rect x="33" y="11" width="1.5" height="3" fill="#d6b44a" transform="rotate(30 33.7 12.5)"/>'
HEAL = ('<circle cx="20" cy="3" r="9" fill="#5fd39a" opacity="0.35"/>'
        '<rect x="26.6" y="-7" width="1.8" height="6" fill="#5fd39a"/><rect x="24.5" y="-4.9" width="6" height="1.8" fill="#5fd39a"/>')
FLASH_RIFLE2 = star(28.5, -15, 4, 1.6) + star(28.5, -15, 2.1, 0.9, fill='#fff6c8') + \
    '<rect x="33" y="6" width="1.5" height="3" fill="#d6b44a" transform="rotate(30 33.7 7.5)"/>'
SWOOSH = '<path d="M36 26Q40 2 12 -4" fill="none" stroke="#fff" stroke-width="2.5" opacity="0.35" stroke-linecap="round"/>'
SLASH = ('<path d="M11 -1Q20 -7 29 -1" fill="none" stroke="#c0392b" stroke-width="1.6" stroke-linecap="round"/>'
         '<path d="M13 2Q20 -3 27 2" fill="none" stroke="#c0392b" stroke-width="1.2" stroke-linecap="round" opacity="0.8"/>')
SMASH = ('<circle cx="20" cy="0" r="10" fill="none" stroke="#b8ad8f" stroke-width="2.5" stroke-dasharray="4 3" opacity="0.7"/>'
         '<path d="M20 0l-6 -4M20 0l5 -5M20 0l7 2M20 0l-4 6" stroke="#2a2622" stroke-width="1.1"/>')

def _stripes(rx=12, ry=7.5, ys=(15.5, 18.5, 21.5, 24.5, 27.5)):
    out = ''
    for y in ys:
        t = 1 - ((y - 21) / ry) ** 2
        if t <= 0:
            continue
        hw = rx * math.sqrt(t) - 0.6
        out += f'<path d="M{20 - hw:.2f} {y}H{20 + hw:.2f}" stroke="#d8d4c8" stroke-width="1.2" opacity="0.85"/>'
    return out


ROBBER_STRIPES = _stripes()

CHARS = [
    dict(id='survivor', label='Survivor', action='Pistol: aim, fire', torso='#4d6b3a', skin='#c68a5e', hair='#3b2a1e',
         pack='#6e5a42', arms='side', actions=[dict(pose='aim2'), dict(pose='aim2', fx=FLASH_PISTOL)]),
    dict(id='soldier', label='Soldier', action='Rifle: aim, fire', torso='#5b6438', skin='#c68a5e', helmet='#4a5230',
         arms='side', gear='rifle', pack='#4d5530',
         stains='<ellipse cx="15" cy="19" rx="3" ry="2" fill="#3f4627"/><ellipse cx="25" cy="23" rx="3.5" ry="2" fill="#3f4627"/>',
         actions=[dict(pose='rifle'), dict(pose='rifle', fx=FLASH_RIFLE2)]),
    dict(id='medic', label='Medic', action='Medkit: use, heal', torso='#e6e2d6', skin='#8d5a3c', hair='#1e1a16', pack='#f2f0ea',
         arms='side', gear='medkit',
         over='<rect x="18.8" y="24.5" width="2.4" height="6" fill="#c0392b"/><rect x="17" y="26.3" width="6" height="2.4" fill="#c0392b"/>',
         actions=[dict(pose='aim2'), dict(pose='aim2', fx=HEAL)]),
    dict(id='raider', label='Raider', action='Bat: wind up, swing', torso='#26262a', skin='#b07a52', hood='#2e2e33', arms='side', gear='bat',
         over='<rect x="14" y="12.6" width="12" height="2.4" rx="1" fill="#a8322a"/>',
         actions=[dict(pose='windup'), dict(pose='swing', fx=SWOOSH)]),
    dict(id='police', label='Police officer', action='Pistol: aim, fire', torso='#24324f', skin='#a8724e', arms='side',
         hat='<circle cx="20" cy="18.6" r="7" fill="#1b2438" stroke="#0f1524" stroke-width="1"/>'
             '<ellipse cx="20" cy="12.4" rx="5.2" ry="2.3" fill="#10172a"/><circle cx="20" cy="14.6" r="1.2" fill="#d6b44a"/>',
         over='<rect x="9.5" y="16" width="3" height="4" rx="0.8" fill="#141516"/><circle cx="27.5" cy="17.5" r="1.1" fill="#d6b44a"/>',
         actions=[dict(pose='aim2'), dict(pose='aim2', fx=FLASH_PISTOL)]),
    dict(id='swat', label='SWAT', action='Rifle: aim, fire', torso='#1f2226', skin='#c68a5e', helmet='#15171a',
         arms='side', gear='rifle',
         stains='<rect x="12.5" y="15.5" width="15" height="11.5" rx="3" fill="#2c3036" stroke="#16181b" stroke-width="0.7"/>'
                '<rect x="13.5" y="24" width="3" height="3.2" rx="0.6" fill="#3a3f46"/><rect x="18.5" y="24" width="3" height="3.2" rx="0.6" fill="#3a3f46"/>'
                '<rect x="23.5" y="24" width="3" height="3.2" rx="0.6" fill="#3a3f46"/>',
         over='<text x="20" y="31.6" text-anchor="middle" font-family="Arial, sans-serif" font-weight="700" font-size="3.6" fill="#e8e4d8">SWAT</text>',
         actions=[dict(pose='rifle'), dict(pose='rifle', fx=FLASH_RIFLE2)]),
    dict(id='robber', label='Robber', action='Pistol: aim, fire', torso='#2a2a2e', skin='#d29a70', arms='side',
         hat='<circle cx="20" cy="18.8" r="6.9" fill="#151517" stroke="#000" stroke-width="0.8"/>'
             '<ellipse cx="20" cy="13.2" rx="3.4" ry="1.6" fill="#151517"/><circle cx="20" cy="18.8" r="2" fill="#2a2a2e"/>',
         stains=ROBBER_STRIPES,
         over='<path d="M14 23L20 26L26 23" fill="none" stroke="#8a7348" stroke-width="1.2"/>'
              '<ellipse cx="20" cy="30" rx="6.5" ry="5.5" fill="#b49a64" stroke="#7a6438" stroke-width="0.9"/>'
              '<circle cx="20" cy="25.3" r="1.6" fill="#8a7348"/>'
              '<text x="20" y="32.4" text-anchor="middle" font-family="Arial, sans-serif" font-weight="700" font-size="6" fill="#5a4a2a">$</text>',
         actions=[dict(pose='aim2'), dict(pose='aim2', fx=FLASH_PISTOL)]),
    dict(id='civilian', label='Civilian', action='Panic: hands up', torso='#2f5d8a', skin='#e0b48a', hair='#c49a52', arms='side',
         actions=[dict(pose='up', v=0), dict(pose='up', v=1.5)]),
    dict(id='zombie', label='Zombie', action='Attack: lunge, claw', torso='#7a7466', skin='#8a9a6a', hair='#3a3a2a', arms='fwd',
         head_r=5.8, zombie=True,
         stains='<ellipse cx="16" cy="22" rx="3" ry="2.2" fill="#5a2a22" opacity="0.8"/><ellipse cx="25" cy="19" rx="2" ry="1.5" fill="#5a2a22" opacity="0.7"/>',
         actions=[dict(pose='lunge'), dict(pose='claw', fx=SLASH)]),
    dict(id='zombie_runner', label='Zombie runner', action='Attack: lunge, claw', torso='#4a4f5a', skin='#9aa37a', hair='#2a2a22',
         arms='back', head_r=5.6, zombie=True,
         stains='<ellipse cx="22" cy="23" rx="4" ry="2.2" fill="#6b1e1a" opacity="0.85"/>',
         actions=[dict(pose='lunge'), dict(pose='claw', fx=SLASH)]),
    dict(id='zombie_brute', label='Zombie brute', action='Ground smash', torso='#5a4a3e', skin='#7d8b5a', hair='#2f2f24', arms='fwd',
         sh=(14, 9), head_r=5.8, zombie=True, scale=1.4,
         stains='<ellipse cx="14" cy="20" rx="3" ry="2" fill="#6b1e1a" opacity="0.8"/><path d="M12 24L28 18" stroke="#8a8c8f" stroke-width="1.4"/>',
         actions=[dict(pose='up', v=0), dict(pose='fwd', fx=SMASH)]),
]

FRAME_NAMES = ['idle_1', 'idle_2'] + [f'walk_{i}' for i in range(1, 9)] + ['action_1', 'action_2']
for c in CHARS:
    S = 80 if c.get('scale', 1) == 1 else 112
    c['size'] = S
    frames = [person_svg(c), person_svg(c, breathe=True)]
    frames += [person_svg(c, phase=2 * math.pi * i / 8) for i in range(8)]
    frames += [person_svg(c, **a) for a in c['actions']]
    c['frames'] = frames

