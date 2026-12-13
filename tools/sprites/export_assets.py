"""Exports every sprite frame as SVG into assets.json. Then run build_atlas.py to make the PNG atlases."""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
import json, math
src = open(os.path.join(HERE, 'build4.py')).read()
pre = src.split('# ---------------------------------------------------------------- rendering')[0]
g = {'__file__': os.path.join(HERE, 'build4.py')}
exec(pre, g)
noshadow, person_svg, CHARS, VEHICLES = g['noshadow'], g['person_svg'], g['CHARS'], g['VEHICLES']
FLASH_PISTOL = g['FLASH_PISTOL']


def doc(inner, w, h):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{noshadow(inner)}</svg>'


chars = {}
for cid in ('police', 'robber'):
    c = next(x for x in CHARS if x['id'] == cid)
    S = c['size']
    fr = {}
    fr['idle_1'] = person_svg(c)
    fr['idle_2'] = person_svg(c, breathe=True)
    for i in range(8):
        fr[f'walk_{i + 1}'] = person_svg(c, phase=2 * math.pi * i / 8)
        fr[f'aimwalk_{i + 1}'] = person_svg(c, phase=2 * math.pi * i / 8, pose='aim2')
    fr['aim'] = person_svg(c, pose='aim2')
    fr['fire'] = person_svg(c, pose='aim2', fx=FLASH_PISTOL)
    if cid == 'robber':
        fr['surrender'] = person_svg(c, pose='up', v=0.8)
    if cid == 'police':
        PISTOL = '<rect x="19" y="1.5" width="2.2" height="6" rx="0.6" fill="#1e1f1a"/>'
        TASER = '<rect x="18.6" y="1" width="3" height="6.6" rx="0.8" fill="#e0b23a" stroke="#6b5414" stroke-width="0.5"/><rect x="19.3" y="0.2" width="1.6" height="1.3" fill="#1e1f1a"/>'
        for k in list(fr):
            if k == 'aim' or k == 'fire' or k.startswith('aimwalk_'):
                assert PISTOL in fr[k], k
                fr['taser_' + k] = fr[k].replace(PISTOL, TASER).replace('#ffd27a', '#8fd3ff').replace('#fff6c8', '#ffffff')
        cb = dict(c, gear='bat')
        recol = lambda x: x.replace('#7a5a3a', '#1b1c1e').replace('#4a3622', '#000000')
        fr['baton_idle_1'] = recol(person_svg(cb))
        fr['baton_idle_2'] = recol(person_svg(cb, breathe=True))
        for i in range(8):
            fr[f'baton_walk_{i + 1}'] = recol(person_svg(cb, phase=2 * math.pi * i / 8))
        fr['baton_windup'] = recol(person_svg(cb, pose='windup'))
        fr['baton_swing'] = recol(person_svg(cb, pose='swing', fx=g['SWOOSH']))
        assert '#1b1c1e' in fr['baton_swing']
    chars[cid] = dict(size=S, frames={k: doc(v, S, S) for k, v in fr.items()})

swat = next(x for x in CHARS if x['id'] == 'swat')
assert swat['arms'] == 'side' and swat.get('gear') == 'rifle'
fr = {'idle_1': person_svg(swat), 'idle_2': person_svg(swat, breathe=True), 'aim': person_svg(swat, pose='rifle'),
      'fire': person_svg(swat, pose='rifle', fx=g['FLASH_RIFLE2'])}
for i in range(8):
    fr[f'walk_{i + 1}'] = person_svg(swat, phase=2 * math.pi * i / 8)
    fr[f'aimwalk_{i + 1}'] = person_svg(swat, phase=2 * math.pi * i / 8, pose='rifle')
chars['swat'] = dict(size=swat['size'], frames={k: doc(v, swat['size'], swat['size']) for k, v in fr.items()})


# ---- criminal with a rifle (same mask and stripes as the robbers, no cash bag)
rob = next(x for x in CHARS if x['id'] == 'robber')
gun = dict(rob, id='gunman', gear='rifle', torso='#2b2f2a', over='<rect x="13" y="22" width="14" height="5" rx="1.5" fill="#3a3f35" stroke="#1c1f1a" stroke-width="0.6"/>')
fr = {'idle_1': person_svg(gun), 'idle_2': person_svg(gun, breathe=True), 'aim': person_svg(gun, pose='rifle'),
      'fire': person_svg(gun, pose='rifle', fx=g['FLASH_RIFLE2']), 'surrender': person_svg(gun, pose='up', v=0.8)}
for i in range(8):
    fr[f'walk_{i + 1}'] = person_svg(gun, phase=2 * math.pi * i / 8)
    fr[f'aimwalk_{i + 1}'] = person_svg(gun, phase=2 * math.pi * i / 8, pose='rifle')
chars['gunman'] = dict(size=gun['size'], frames={k: doc(v, gun['size'], gun['size']) for k, v in fr.items()})


def adjc(h, k):
    h = h.lstrip('#'); r, gg, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return '#%02x%02x%02x' % tuple(max(0, min(255, int(v * k))) for v in (r, gg, b))


def lying(c, weapon=None, flip=False):
    """Top-down view of someone lying on their back: head toward the facing direction, arms out, legs back.
    Non-graphic: no blood, just a still body."""
    t, sk = c['torso'], c['skin']
    head = c.get('helmet') or c.get('hood') or c.get('hair', '#3b2a1e')
    if c.get('hat'):
        head = '#151517' if c['id'] in ('robber', 'gunman') else '#1b2438'
    sl = adjc(t, 0.85); legs = '#2a2622' if c['id'] not in ('swat', 'police') else adjc(t, 0.75)
    m = -1 if flip else 1
    o = ['<g transform="translate(40 41) scale(0.62)">', '<ellipse cx="2" cy="4" rx="15" ry="24" fill="#000" opacity="0.22"/>']
    # legs
    o.append(f'<path d="M-4 8 L{-7 * m} 30" stroke="{legs}" stroke-width="6.5" stroke-linecap="round"/>')
    o.append(f'<path d="M4 8 L{9 * m} 29" stroke="{legs}" stroke-width="6.5" stroke-linecap="round"/>')
    o.append(f'<ellipse cx="{-7 * m}" cy="31" rx="3.2" ry="2.6" fill="#1e1b18"/><ellipse cx="{9 * m}" cy="30" rx="3.2" ry="2.6" fill="#1e1b18"/>')
    # arms flung out
    o.append(f'<path d="M-8 -6 L{-21 * m} {-2 if not flip else -14}" stroke="{sl}" stroke-width="5" stroke-linecap="round"/>')
    o.append(f'<path d="M8 -6 L{19 * m} {-15 if not flip else 0}" stroke="{sl}" stroke-width="5" stroke-linecap="round"/>')
    o.append(f'<circle cx="{-22 * m}" cy="{-2 if not flip else -14}" r="2.6" fill="{sk}"/><circle cx="{20 * m}" cy="{-16 if not flip else 0}" r="2.6" fill="{sk}"/>')
    # torso
    o.append(f'<rect x="-10" y="-12" width="20" height="24" rx="8" fill="{t}" stroke="{adjc(t, 0.6)}" stroke-width="0.8"/>')
    if c['id'] == 'swat':
        o.append('<rect x="-7" y="-9" width="14" height="15" rx="3" fill="#2c3036" stroke="#16181b" stroke-width="0.7"/>')
    if c['id'] == 'police':
        o.append('<circle cx="4.5" cy="-6" r="1.2" fill="#d6b44a"/>')
    if c['id'] in ('robber', 'gunman'):
        for y in (-7, -2, 3, 8):
            o.append(f'<path d="M-8.6 {y}H8.6" stroke="#d8d4c8" stroke-width="1.1" opacity="0.8"/>')
    # head (face up)
    o.append(f'<circle cx="0" cy="-19" r="7" fill="{head}" stroke="{adjc(head, 0.6)}" stroke-width="0.9"/>')
    if not (c.get('helmet') or c['id'] in ('robber', 'gunman')):
        o.append(f'<ellipse cx="0" cy="-17.5" rx="4.4" ry="4.6" fill="{sk}"/>')
    elif c['id'] in ('robber', 'gunman'):
        o.append('<ellipse cx="-2.2" cy="-19" rx="1.3" ry="1" fill="#d29a70"/><ellipse cx="2.2" cy="-19" rx="1.3" ry="1" fill="#d29a70"/>')
    # dropped weapon
    if weapon == 'rifle':
        o.append(f'<g transform="translate({26 * m} 12) rotate({60 * m})"><rect x="-2" y="-15" width="4" height="30" rx="1" fill="#1f201c"/><rect x="-1.6" y="2" width="3.2" height="6" fill="#2f312b"/></g>')
    elif weapon == 'pistol':
        o.append(f'<g transform="translate({-27 * m} 8) rotate({-30 * m})"><rect x="-1.6" y="-5" width="3.2" height="10" rx="0.8" fill="#1e1f1a"/></g>')
    o.append('</g>')
    return ''.join(o)


LY = {'robber': (rob, 'pistol'), 'gunman': (gun, 'rifle'), 'police': (next(x for x in CHARS if x['id'] == 'police'), None),
      'swat': (swat, 'rifle')}
for cid, (c, w) in LY.items():
    S = c['size']
    chars[cid]['frames']['dead'] = doc(lying(c, w), S, S)
    chars[cid]['frames']['dead_2'] = doc(lying(c, w, True), S, S)


# ---- the officer with each long gun (top-down, muzzle toward -y like RIFLE2)
def long_gun(model):
    if model == 'carbine':
        body, furn, muz, extra = (-6, 11.5), '#2a2b26', -10, '<circle cx="28.5" cy="2.5" r="1.3" fill="#c0392b"/><rect x="27.6" y="1" width="1.8" height="3" rx="0.5" fill="#141512"/>'
    elif model == 'assault':
        body, furn, muz, extra = (-8, 13.5), '#8a7a5a', -13, '<path d="M30 4.5q3.2 1.5 3.6 6l-2.4.4q-.4-3.6-1.9-4.8z" fill="#5a4e38"/>'
    elif model == 'battle':
        body, furn, muz, extra = (-10, 14), '#7a4e2a', -15, '<rect x="29.9" y="3.5" width="2.6" height="5.6" rx="0.5" fill="#2a2b26"/>'
    else:  # sniper
        body, furn, muz, extra = (-12, 15), '#4d5530', -17.5, ('<rect x="27.1" y="-3.5" width="2.8" height="10" rx="1.2" fill="#141512"/><circle cx="28.5" cy="-3.6" r="1.5" fill="#3a5a7a"/>'
                                                            '<path d="M27 -8l-2.2 2.4M30 -8l2.2 2.4" stroke="#2a2b26" stroke-width="0.8"/>')
    top, stock = body
    o = (f'<rect x="26.3" y="12.5" width="4.4" height="{stock - 4:.1f}" rx="1.2" fill="{furn}"/>'
         f'<rect x="26.8" y="{top + 5}" width="3.4" height="{12.5 - top - 5:.1f}" rx="0.8" fill="#1e1f1a"/>'
         f'<rect x="27" y="{top}" width="3" height="5.5" rx="0.6" fill="{furn if model in ("battle", "sniper") else "#33352f"}"/>'
         f'<rect x="27.8" y="{muz}" width="1.4" height="{top - muz + 0.5}" fill="#141512"/>'
         '<rect x="27.5" y="9" width="2" height="3" rx="0.5" fill="#141512"/>' + extra)
    return o, muz


pol = next(x for x in CHARS if x['id'] == 'police')
polr = dict(pol, gear='rifle')
RIFLE2 = g['RIFLE2']
pf = chars['police']['frames']
for model in ('carbine', 'assault', 'battle', 'sniper'):
    art, muz = long_gun(model)
    flash = g['star'](28.5, muz + 0.5, 3.6 if model != 'sniper' else 4.2, 1.5) + g['star'](28.5, muz + 0.5, 1.9, 0.8, fill='#fff6c8')
    def fix(svg): assert RIFLE2 in svg; return svg.replace(RIFLE2, art)
    pf[f'{model}_aim'] = doc(fix(person_svg(polr, pose='rifle')), 80, 80)
    pf[f'{model}_fire'] = doc(fix(person_svg(polr, pose='rifle', fx=flash)), 80, 80)
    for i in range(8):
        pf[f'{model}_aimwalk_{i + 1}'] = doc(fix(person_svg(polr, phase=2 * math.pi * i / 8, pose='rifle')), 80, 80)
pf['slung_idle_1'] = doc(person_svg(polr), 80, 80)
pf['slung_idle_2'] = doc(person_svg(polr, breathe=True), 80, 80)
for i in range(8):
    pf[f'slung_walk_{i + 1}'] = doc(person_svg(polr, phase=2 * math.pi * i / 8), 80, 80)

civ_base = next(x for x in CHARS if x['id'] == 'civilian')
CIVS = {
    'civ1': dict(civ_base),
    'civ2': dict(civ_base, torso='#8a3b4a', skin='#8d5a3c', hair='#1e1a16'),
    'civ3': dict(civ_base, torso='#d9d6cc', skin='#c68a5e', hair='#6b4a2a'),
    'civ4': dict(civ_base, torso='#4d6b3a', skin='#c68a5e', hair='#1e1a16'),
    'civ5': dict(civ_base, torso='#6f7478', skin='#e0b48a', hair='#a9a59a'),
    'civ6': dict(civ_base, torso='#c49a3a', skin='#a8724e', hair='#3b2a1e'),
}
for cid, c in CIVS.items():
    S = c['size']
    fr = {'idle_1': person_svg(c), 'idle_2': person_svg(c, breathe=True), 'up': person_svg(c, pose='up', v=0), 'up_2': person_svg(c, pose='up', v=1.2)}
    for i in range(8):
        fr[f'walk_{i + 1}'] = person_svg(c, phase=2 * math.pi * i / 8)
    fr['dead'] = lying(c)
    fr['dead_2'] = lying(c, None, True)
    chars[cid] = dict(size=S, frames={k: doc(v, S, S) for k, v in fr.items()})

cars = {}
for v in VEHICLES:
    if v['name'] in ('car_sedan_red', 'car_sedan_blue', 'car_taxi', 'car_hatch_white', 'car_suv_grey', 'car_police', 'car_armored'):
        cars[v['name']] = dict(w=v['w'], h=v['h'], svg=doc(v['inner'], v['w'], v['h']))

js = json.dumps(dict(chars=chars, cars=cars), separators=(',', ':'))
open(os.path.join(HERE, 'assets.json'), 'w').write(js)
print(len(js) // 1024, 'KB', list(chars), list(cars))
