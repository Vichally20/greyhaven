// Exports map layouts from the web game to assets/maps/*.json, so the port uses the exact
// same walls, furniture and spawn points with no hand copying.
//
//   node tools/export_maps/export_maps.js
//
// It finds each map builder in tools/reference/grayhaven_web.html by name, runs it with the
// constants it needs, and writes the result. Boxes are [x, y, w, h]; furniture adds its
// type and whether it is tall (blocks sight as well as movement).
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..', '..');
const html = fs.readFileSync(path.join(root, 'tools', 'reference', 'grayhaven_web.html'), 'utf8');

/** Source of `function <name>(...) { ... }`, found by name and matched braces. */
function fnSource(name) {
  const start = html.indexOf(`function ${name}(`);
  if (start < 0) throw new Error(`${name} not found in the web game`);
  let i = html.indexOf('{', start), depth = 0;
  for (; i < html.length; i++) {
    if (html[i] === '{') depth++;
    else if (html[i] === '}' && --depth === 0) return html.slice(start, i + 1);
  }
  throw new Error(`${name}: unbalanced braces`);
}

/** Value of a top-level `const NAME = ...;` line, e.g. constLine('BW'). */
function constLine(name) {
  const m = html.match(new RegExp(`^const [^\\n]*\\b${name} = [^\\n]*$`, 'm'));
  if (!m) throw new Error(`const ${name} not found`);
  return m[0];
}

const box = b => [b.x, b.y, b.w, b.h];

function exportBank() {
  const src = [
    constLine('BW'),
    'let BANK = null; function buildNav() {}',
    fnSource('buildBank'),
    'buildBank(); return { BANK, BW, BH, BANK_OUT };',
  ].join('\n');
  const { BANK, BW, BH, BANK_OUT } = new Function(src)();
  return {
    name: 'bank',
    width: BW,
    height: BH,
    // the street below the building is part of the playable world
    worldHeight: BANK_OUT,
    walls: BANK.walls.map(box),
    furniture: BANK.furn.map(f => [...box(f), f.t, !!f.tall]),
    exit: [BANK.exit.x, BANK.exit.y],
  };
}

/** Car sprite sizes in web px, from the vehicle atlas (built from the same SVGs). */
function carSizes() {
  const atlas = JSON.parse(fs.readFileSync(path.join(root, 'assets', 'sprites', 'vehicles.json'), 'utf8'));
  const out = {};
  for (const [k, f] of Object.entries(atlas.frames)) out[k] = { w: f.sw / atlas.scale, h: f.sh / atlas.scale };
  return out;
}

/** Varying `const NAME = [` ... `];` block, e.g. constBlock('ROBBER_SPOTS'). */
function constBlock(name) {
  const start = html.indexOf(`const ${name} = `);
  if (start < 0) throw new Error(`const ${name} not found`);
  return html.slice(start, html.indexOf('];', start) + 2);
}

function exportStandoff() {
  const cars = carSizes();
  const src = [
    constLine('W'),
    constLine('CAR_SCALE'),
    constLine('ROAD'),
    constLine('LANES'),
    'const ASSETS = { cars: CARS };',
    constBlock('PARKED'),
    constBlock('ROBBER_SPOTS'),
    constBlock('COP_SPOTS'),
    fnSource('carRect'),
    'let STATIC = [];',
    fnSource('buildStatic'),
    // the traffic list lives inside newGame
    html.match(/const carDefs = \[[^\n]*\];/)[0],
    'buildStatic(); return { W, H, ROAD, LANES, PARKED, STATIC, ROBBER_SPOTS, COP_SPOTS, carDefs };',
  ].join('\n');
  const m = new Function('CARS', src)(cars);
  const spot = s => [s.cover.x, s.cover.y, s.peek.x, s.peek.y];
  const used = new Set([...m.PARKED.map(p => p.key), ...m.carDefs.map(d => d[0])]);
  return {
    name: 'standoff',
    width: m.W,
    height: m.H,
    worldHeight: m.H,
    walls: [],
    // the building front, planters, barriers and parked cars; all block movement and shots
    furniture: m.STATIC.map(s => [...box(s), s.kind, true]),
    road: [m.ROAD.top, m.ROAD.bottom],
    lanes: m.LANES.map(l => [l.y, l.dir]),
    parked: m.PARKED.map(p => [p.key, p.x, p.y, p.ang]),
    robberSpots: m.ROBBER_SPOTS.map(spot),
    copSpots: m.COP_SPOTS.map(spot),
    traffic: m.carDefs,
    carSizes: Object.fromEntries([...used].sort().map(k => [k, [cars[k].w, cars[k].h]])),
  };
}

/** The chase (scene 2) code the port re-implements: city blocks, lanes, car physics. */
function chaseSource() {
  return [
    constLine('CAR_SCALE'),
    'const ASSETS = { cars: CARS };',
    'const clamp = (v, a, b) => Math.max(a, Math.min(b, v));',
    'const angTo = (ax, ay, bx, by) => Math.atan2(bx - ax, -(by - ay));',
    'const spark = () => {}, sfx = () => {}, toast = () => {};',
    'let S2 = { skids: [], shake: 0, rams: 0 };',
    constLine('PXM'),
    constLine('CELL'),
    constLine('LOT'),
    constLine('LANE_OFF'),
    constLine('ROOF_COLS'),
    constLine('TRAFFIC_KEYS'),
    constLine('wrapA'),
    fnSource('mulberry'),
    fnSource('circleRectPush'),
    'const blockCache = new Map();',
    fnSource('block'),
    fnSource('solidsAt'),
    constLine('rightOf'),
    fnSource('laneCoord'),
    fnSource('nextCross'),
    fnSource('turnHeading'),
    fnSource('headingAng'),
    fnSource('makeCar'),
    fnSource('setRoute'),
    constLine('fwd'),
    constLine('carSpeed'),
    fnSource('carCircles'),
    fnSource('stepCar'),
    fnSource('collideCars'),
    fnSource('spinOut'),
    fnSource('collideSolids'),
    fnSource('followRoute'),
  ].join('\n');
}

/** Only the car sizes: the city is generated in code from a fixed hash, like the web game. */
function exportChase() {
  const cars = carSizes();
  const m = new Function('CARS', chaseSource() + '\nreturn { TRAFFIC_KEYS };')(cars);
  const used = [...m.TRAFFIC_KEYS, 'car_police', 'car_armored', 'car_hatch_white'];
  return {
    name: 'chase',
    walls: [],
    furniture: [],
    carSizes: Object.fromEntries([...new Set(used)].sort().map(k => [k, [cars[k].w, cars[k].h]])),
  };
}

/**
 * Reference results from the web game's own chase code, for test/missions/chase_reference.json:
 * generated city blocks, lane maths, and scripted car runs (driving, collisions with each
 * other and with buildings, route following). The Dart port must reproduce them.
 */
function chaseReference() {
  const src = chaseSource() + `
    const st = c => ({ x: c.x, y: c.y, ang: c.ang, vx: c.vx, vy: c.vy, av: c.av, gripT: c.gripT });
    const blocks = [];
    for (let i = -3; i <= 4; i++) for (let j = -3; j <= 4; j++) {
      const b = block(i, j);
      blocks.push({ bi: i, bj: j, kind: b.kind,
        solids: b.solids.map(s => [s.x, s.y, s.w, s.h, !!s.lamp]),
        blds: b.blds.map(d => ({ x: d.x, y: d.y, w: d.w, h: d.h, col: d.col, ac: d.ac.map(a => [a.x, a.y]), sky: d.sky && [d.sky.x, d.sky.y, d.sky.w] })),
        trees: b.trees.map(t => [t.x, t.y, t.r]), parked: b.parked.map(p => [p.key, p.x, p.y, p.ang]), lamps: b.lamps.map(l => [l.x, l.y]) });
    }
    const lanes = [];
    for (const [axis, k, h, lane, x, y] of [['h', 0, [1, 0], 0, 260, 75], ['h', 1, [-1, 0], 1, 900, 700], ['v', -2, [0, 1], 0, -1440, 300], ['v', 3, [0, -1], 1, 2160, -50], ['h', 0, [1, 0], 1, 640, 0], ['v', 0, [0, -1], 0, 0, -700]]) {
      const R = { axis, k, h, lane };
      lanes.push({ axis, k, h, lane, x, y, coord: laneCoord(R), cross: nextCross(R, x, y), L: turnHeading(h, 'L'), R: turnHeading(h, 'R'), ang: headingAng(h) });
    }
    // 1: drive a police car through a script of inputs
    const drives = [];
    const script = [[60, { throttle: 1 }], [30, { throttle: 1, steer: 1 }], [25, { throttle: 0.6, steer: -1, hand: true }], [30, { brake: 1 }], [40, { throttle: -1 }], [30, { throttle: 1, steer: -0.5 }]];
    for (const [key, role, sp, grip] of [['car_police', 'player', 80, 0], ['car_armored', 'getaway', 320, 0], ['car_taxi', 'traffic', 200, 1.5]]) {
      S2.skids = [];
      const c = makeCar(key, 260, 75, Math.PI / 2, role, sp); c.gripT = grip;
      const trace = [];
      let n = 0;
      for (const [steps, inp] of script) for (let s = 0; s < steps; s++) {
        c.throttle = inp.throttle || 0; c.steer = inp.steer || 0; c.brake = inp.brake || 0; c.hand = !!inp.hand;
        stepCar(c, 1 / 60, role === 'player' ? 37 * PXM : role === 'getaway' ? 29 * PXM : 16 * PXM, role === 'player' ? 14 * PXM : role === 'getaway' ? 10.5 * PXM : 6 * PXM);
        if (++n % 5 === 0) trace.push(st(c));
      }
      drives.push({ key, role, sp, grip, L: c.L, Wd: c.Wd, mass: c.mass, trace, skids: S2.skids.length });
    }
    // 2: two cars meeting head on and side on
    const crashes = [];
    for (const [a, b] of [[['car_police', 'player', 0, 75, Math.PI / 2, 500], ['car_sedan_red', 'traffic', 70, 80, -Math.PI / 2, 200]], [['car_suv_grey', 'traffic', 300, 300, 0, 300], ['car_police', 'player', 260, 300, Math.PI / 2, 600]]]) {
      const mk = ([key, role, x, y, ang, sp]) => makeCar(key, x, y, ang, role, sp);
      const ca = mk(a), cb = mk(b);
      const trace = [];
      for (let s = 0; s < 40; s++) {
        stepCar(ca, 1 / 60, 37 * PXM, 14 * PXM); stepCar(cb, 1 / 60, 37 * PXM, 14 * PXM);
        collideCars(ca, cb);
        trace.push([st(ca), st(cb), ca.bump, cb.bump]);
      }
      crashes.push({ a, b, trace });
    }
    // 3: a car driven into the first building block it meets
    const walls = [];
    for (const [x, y, ang, sp] of [[260, 120, Math.PI, 500], [600, 75, Math.PI / 2 + 0.4, 600], [130, 400, -0.3, 450]]) {
      const c = makeCar('car_police', x, y, ang, 'player', sp), trace = [];
      for (let s = 0; s < 60; s++) { c.throttle = 1; stepCar(c, 1 / 60, 37 * PXM, 14 * PXM); collideSolids(c); trace.push(st(c)); }
      walls.push({ start: [x, y, ang, sp], trace });
    }
    // 4: following a route and turning at the next crossing
    const routes = [];
    for (const turn of ['S', 'L', 'R']) {
      const c = makeCar('car_sedan_blue', 260, 25, Math.PI / 2, 'traffic', 220);
      setRoute(c, 'h', 0, [1, 0], 0);
      const trace = [];
      for (let s = 0; s < 240; s++) {
        const diff = followRoute(c, () => turn);
        c.throttle = carSpeed(c) < 220 ? 0.7 : 0;
        stepCar(c, 1 / 60, 16 * PXM, 6 * PXM);
        if (s % 4 === 0) trace.push({ ...st(c), steer: c.steer, diff, axis: c.route.axis, k: c.route.k, h: c.route.h, lane: c.route.lane, cross: c.cross, turn: c.turn });
      }
      routes.push({ turn, trace });
    }
    return { blocks, lanes, drives, crashes, walls, routes };`;
  return new Function('CARS', src)(carSizes());
}

/** Source of `const NAME = { ... };`, found by name and matched braces. */
function objBlock(name) {
  const start = html.indexOf(`const ${name} = {`);
  if (start < 0) throw new Error(`const ${name} not found`);
  let i = html.indexOf('{', start), depth = 0;
  for (; i < html.length; i++) {
    if (html[i] === '{') depth++;
    else if (html[i] === '}' && --depth === 0) return html.slice(start, i + 1) + ';';
  }
  throw new Error(`${name}: unbalanced braces`);
}

/**
 * The subway station (scene 4): every solid in build order with its type, seats, ticket
 * machines, the kiosk, the layout constants, the word lists commuters' IDs are made from,
 * and the wanted subject (Victor Kane, the campaign's subject).
 */
function exportSubway() {
  const names = ['SW_W', 'SUB_TURN_Y', 'SUB_GATES', 'SUB_EXITS', 'CAR_LEN', 'DOOR_OFFS', 'FIRST', 'LAST', 'STREETS', 'MONTHS', 'ITEMS'];
  const src = [
    ...[...new Set(names.map(constLine))],
    objBlock('LOOKS'),
    objBlock('CAST'),
    objBlock('SUBJECTS'),
    'let SUB = null;',
    fnSource('buildSubway'),
    'buildSubway(); return { SW_W, SW_H, SUB_TURN_Y, SUB_PLAT_EDGE, SUB_GATES, SUB_EXITS, CAR_LEN, CAR_GAP, TRAIN_STOP_X, DOOR_OFFS,'
      + ' FIRST, LAST, STREETS, MONTHS, ITEMS, LOOKS, SUB, kane: SUBJECTS.kane };',
  ].join('\n');
  const m = new Function(src)();
  return {
    name: 'subway',
    width: m.SW_W,
    height: m.SW_H,
    walls: [],
    furniture: [],
    // [x, y, w, h, type] in the web game's order, which collision pushes follow
    solids: m.SUB.solids.map(s => [...box(s), s.t]),
    turnY: m.SUB_TURN_Y,
    platEdge: m.SUB_PLAT_EDGE,
    gates: m.SUB_GATES,
    exits: m.SUB_EXITS.map(e => [e.x, e.y]),
    train: { carLen: m.CAR_LEN, carGap: m.CAR_GAP, stopX: m.TRAIN_STOP_X, doors: m.DOOR_OFFS },
    seats: m.SUB.seats,
    machines: m.SUB.machines,
    kiosk: m.SUB.kiosk,
    first: m.FIRST,
    last: m.LAST,
    streets: m.STREETS,
    months: m.MONTHS,
    items: m.ITEMS,
    looks: m.LOOKS,
    subject: m.kane,
  };
}

/** The raid engine's sources: floor constants, specs, the floor builder and the docks builder. */
function raidSource() {
  return [
    html.match(/^let FW = .*$/m)[0],
    constLine('STAIR'),
    constLine('SQUAD_NAMES'),
    constBlock('FLOOR_SPECS'),
    constLine('DOCKS_W'),
    constLine('DOCKS_BOAT'),
    constLine('DOCKS_EXIT'),
    constLine('BOX_COLS'),
    constBlock('DOCKS_BOXES'),
    objBlock('DOCKS_SPEC'),
    'function refreshFloor() {}',
    fnSource('buildFloor'),
    fnSource('buildDocks'),
  ].join('\n');
}

/** One floor as JSON: walls (docks containers carry their colour), doors with the room they open, rooms, furniture. */
function floorJson(F, spec) {
  return {
    name: F.name,
    walls: F.walls.map(w => (w.box ? [...box(w), w.box] : box(w))),
    doors: F.doors.map(d => [...box(d), d.cx, d.side, F.rooms.indexOf(d.room)]),
    rooms: F.rooms.map(r => [...box(r), r.kind]),
    furniture: F.furn.map(f => [...box(f), f.t, !!f.tall, ...(f.key ? [f.key] : [])]),
    // [x, y, mode, look] for guards and the boss, [x, y, 'patrol', [[x, y]...]] for patrols
    enemies: spec.enemies,
    civs: spec.civs,
  };
}

/** The raid building (scene 5): three floors, the stairwell and the squad. */
function exportRaid() {
  const m = new Function(raidSource() + '\nreturn { RAID_W, RAID_H, FWT, COR_TOP, COR_BOT, STAIR, SQUAD_NAMES, FLOOR_SPECS, floors: [0, 1, 2].map(buildFloor) };')();
  return {
    name: 'raid',
    width: m.RAID_W,
    height: m.RAID_H,
    walls: [],
    furniture: [],
    corTop: m.COR_TOP,
    corBot: m.COR_BOT,
    stair: [m.STAIR.x, m.STAIR.y, m.STAIR.w, m.STAIR.h, ...m.STAIR.arrive],
    squad: m.SQUAD_NAMES,
    floors: m.floors.map((F, i) => floorJson(F, m.FLOOR_SPECS[i])),
  };
}

/** Ash Bay docks (scene 6): one open yard of containers on the raid engine, the launch and Gate 3. */
function exportDocks() {
  const cars = carSizes();
  const m = new Function(raidSource() + '\nFW = DOCKS_W; FH = DOCKS_H;\nreturn { DOCKS_W, DOCKS_H, DOCKS_BOAT, DOCKS_EXIT, DOCKS_SPEC, F: buildDocks() };')();
  const keys = [...new Set(m.F.furn.filter(f => f.key).map(f => f.key))].sort();
  return {
    name: 'docks',
    width: m.DOCKS_W,
    height: m.DOCKS_H,
    walls: [],
    furniture: [],
    boat: [m.DOCKS_BOAT.x, m.DOCKS_BOAT.y],
    exit: [m.DOCKS_EXIT.x, m.DOCKS_EXIT.y],
    floor: floorJson(m.F, m.DOCKS_SPEC),
    carSizes: Object.fromEntries(keys.map(k => [k, [cars[k].w, cars[k].h]])),
  };
}

const outDir = path.join(root, 'assets', 'maps');
fs.mkdirSync(outDir, { recursive: true });
const refFile = path.join(root, 'test', 'missions', 'chase_reference.json');
fs.writeFileSync(refFile, JSON.stringify(chaseReference()) + '\n');
console.log(`${refFile}: chase reference results`);
for (const map of [exportBank(), exportStandoff(), exportChase(), exportSubway(), exportRaid(), exportDocks()]) {
  const file = path.join(outDir, `${map.name}.json`);
  fs.writeFileSync(file, JSON.stringify(map) + '\n');
  console.log(`${file}: ${map.walls.length} walls, ${map.furniture.length} furniture`);
}

// Weapon art for the loadout and the HUD weapon button: the web game's GUN_ART SVGs, one
// file each, shown with flutter_svg.
const artDir = path.join(root, 'assets', 'weapons');
fs.mkdirSync(artDir, { recursive: true });
const GUN_ART = new Function(`${objBlock('GUN_ART')} return GUN_ART;`)();
for (const [id, svg] of Object.entries(GUN_ART)) {
  const file = path.join(artDir, `${id}.svg`);
  // flutter_svg wants the SVG namespace; the web game's inline SVGs leave it out
  fs.writeFileSync(file, svg.replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ').replace(' aria-hidden="true"', '') + '\n');
  console.log(`${file}: weapon art`);
}
