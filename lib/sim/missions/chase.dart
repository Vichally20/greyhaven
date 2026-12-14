import 'dart:math' as math;

import '../combat/faction.dart';
import '../combat/radio.dart';
import '../combat/shout.dart';
import '../combat/weapons.dart';
import '../config/difficulty.dart';
import '../core/angles.dart';
import '../core/geometry.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../entities/shots.dart';
import '../events.dart';
import '../vehicles/car.dart';
import '../vehicles/city.dart';
import '../vehicles/damage.dart';
import 'mission_stats.dart';
import 'player_sim.dart';

/// Further than this from you (in metres) and they got away.
const double escapeM = 700;

/// View size, for the camera and for spawning traffic out of sight.
const double _w = 1280, _h = 720;

/// A robber running from the crashed getaway car. Fields the web game's
/// `crashGetaway` and `runnerAI` add to a character.
class Runner extends Character {
  Runner(double x, double y, {required this.headA, required this.base, required this.shootCD, super.anim})
    : super('robber', Team.robber, x, y, 2);

  /// Seconds until they may stop and shoot, and the burst in progress.
  double shootCD;
  bool shooting = false;
  int shots = 0;
  double shotT = 0;

  /// Running direction, and where they want to turn it.
  double headA;
  double? wantA;

  /// Running speed when fresh (px/s), current speed, seconds running.
  final double base;
  double speed = 0, runT = 0;

  /// Seconds until the next escape-direction pick; juke timers.
  double pickT = 0, juke = 1.5, jukeT = 0, jukeA = 0;

  /// Which way they last swerved round an obstacle (0 = not yet).
  double side = 0;

  /// Stuck check every 2 s, and a short wander to get out of a corner.
  double chkT = 0, wanderT = 0, wanderA = 0;
  V2? lastPos;
}

/// Something the HUD tracks: the getaway car, then each runner.
class ChaseTarget {
  const ChaseTarget(this.label, this.d, this.x, this.y, this.status);

  final String label;

  /// Metres from you, or null once caught or gone.
  final double? d;
  final double x, y;
  final String status;
}

enum ChasePhase { drive, foot }

/// Scene 2, the car chase through an endless city grid: ram the getaway truck until it
/// spins out and crashes, then catch the three robbers who bail out, on foot. Port of the
/// web game's `chaseNew`, `chaseUpdate`, the traffic, getaway and runner AI, `toggleCar`
/// and `chaseEnd`. Story mode and the menu demo are not part of this port yet.
class ChaseSim extends PlayerSim {
  ChaseSim(this.carSizes, {this.demo = false, super.difficulty, super.firearm, super.seed})
    : city = CityGrid(carSizes) {
    const east = Heading(1, 0);
    pcar = Car('car_police', 260, 75, math.pi / 2, CarRole.player, carSizes, 4 * pxm);
    gcar = Car('car_armored', 1060, 25, math.pi / 2, CarRole.getaway, carSizes, 16 * pxm)..setRoute(Axis.h, 0, east, 0);
    player = Character('police', Team.cop, pcar.x, pcar.y, 100, anim: rng.next() * 3)..isPlayer = true;
    camX = pcar.x - _w / 2;
    camY = pcar.y - _h / 2;
    for (var k = 0; k < 24; k++) {
      _spawnTraffic(true);
    }
    toast('Chase them down! Ram the getaway truck to run it off the road', 3.2);
  }

  /// Loads car sizes from assets/maps/chase.json.
  factory ChaseSim.fromJson(
    Map<String, dynamic> json, {
    Difficulty difficulty = Difficulty.mid,
    Firearm firearm = Firearm.pistol,
    int? seed,
    bool demo = false,
  }) => ChaseSim(
    {
      for (final e in (json['carSizes'] as Map<String, dynamic>).entries)
        e.key: (w: (e.value[0] as num).toDouble(), h: (e.value[1] as num).toDouble()),
    },
    demo: demo,
    difficulty: difficulty,
    firearm: firearm,
    seed: seed,
  );

  final CarSizes carSizes;
  final CityGrid city;

  /// The main menu's background: the police car chases the truck by itself, with no
  /// messages, sounds or end. Port of the web game's `G.demo`.
  final bool demo;
  double _demoStuck = 0, _demoRev = 0, _demoEnd = 0;

  /// The demo has played out (crash, escape or 75 s, then 2.5 s more): start a new one.
  bool get demoDone => _demoEnd > 2.5;

  @override
  void toast(String text, double t) {
    if (!demo) super.toast(text, t);
  }

  @override
  void sfx(Sfx s) {
    if (!demo) super.sfx(s);
  }

  late final Car pcar, gcar;
  final List<Car> traffic = [];
  final List<Runner> runners = [];

  @override
  Iterable<Character> get suppressible => [if (!inCar) player, ...runners];

  @override
  Iterable<Character> get criminals => runners;

  /// The menu demo stays a plain crew.
  @override
  bool get hasCrew => !demo;

  @override
  String crewLine(Faction f) => f.are('in the getaway truck');

  @override
  bool get bandageHere => !inCar;

  /// Cover on foot: parked cars and wrecks near you.
  @override
  Iterable<Box> get coverBoxes => [
    for (final s in city.solidsAt(player.x, player.y))
      if (s.car) s,
    for (final c in cars)
      if (c.coverBox != null && (c.x - player.x).abs() < 400 && (c.y - player.y).abs() < 400) c.coverBox!,
  ];

  /// Traffic you have damaged, by ramming or shooting (bystander damage counts against you).
  final Set<Car> bystanders = {};
  final List<Skid> skids = [];
  final List<Smoke> smoke = [];

  /// You are driving (true) or on foot.
  bool inCar = true;
  ChasePhase phase = ChasePhase.drive;

  /// Camera top-left in world px, and screen shake left (px).
  double camX = 0, camY = 0, shake = 0;

  /// Rams that cost the getaway driver control, and your top speed in m/s.
  int rams = 0;
  double topSpeed = 0;

  @override
  double get endDelay => 1.0;

  /// Where you are: the police car while driving, else on foot.
  double get px => inCar ? pcar.x : player.x;
  double get py => inCar ? pcar.y : player.y;

  bool get canExit => inCar && pcar.speed <= 3 * pxm;
  bool get canEnter => !inCar && !pcar.hull.wrecked && _hyp(player.x - pcar.x, player.y - pcar.y) < 70;

  bool inView(double x, double y, [double m = 120]) =>
      x > camX - m && x < camX + _w + m && y > camY - m && y < camY + _h + m;

  Iterable<Car> get cars sync* {
    yield pcar;
    yield gcar;
    yield* traffic;
  }

  // ------------------------------------------------------------------ the player

  /// Gets out (only when nearly stopped) or back in (within 70 px). Port of `toggleCar`.
  void toggleCar() {
    if (over) return;
    final p = player, c = pcar;
    if (inCar) {
      if (c.speed > 3 * pxm) {
        toast('Slow down to get out', 1);
        return;
      }
      final rx = math.cos(c.ang), ry = math.sin(c.ang);
      inCar = false;
      p
        ..x = c.x - rx * (c.wid / 2 + 18)
        ..y = c.y - ry * (c.wid / 2 + 18)
        ..ang = c.ang;
      c
        ..throttle = 0
        ..steer = 0
        ..brake = 1
        ..hand = false;
    } else if (_hyp(p.x - c.x, p.y - c.y) < 70) {
      if (c.hull.wrecked) {
        toast('Your car is wrecked', 1.2);
        return;
      }
      inCar = true;
      if (ammo.refill() > 0) toast('Restocked from the car', 1.4);
    }
  }

  void _drive() {
    final pc = pcar, i = input;
    pc
      ..throttle = i.keyUp
          ? 1
          : i.keyDown
          ? -1
          : 0
      ..steer = (i.keyRight ? 1 : 0) - (i.keyLeft ? 1.0 : 0)
      ..brake = i.brake ? 1 : 0
      ..hand = i.handbrake;
    if (i.stickM > 0.15) {
      final diff = wrapAng(angTo(0, 0, i.stickX, i.stickY) - pc.ang);
      if (diff.abs() < 2.3) {
        pc
          ..steer = clampTo(diff * 2.4, -1, 1)
          ..throttle = i.stickM;
      } else {
        pc
          ..steer = 0
          ..throttle = -i.stickM;
      }
    }
    player
      ..x = pc.x
      ..y = pc.y;
  }

  /// The demo's driver: aim a quarter second ahead of the truck, floor it, and back up
  /// for 0.9 s after a second stuck against something.
  void _demoDrive(double dt) {
    final pc = pcar, g = gcar;
    final tx = g.x + g.vx * 0.25, ty = g.y + g.vy * 0.25, diff = wrapAng(angTo(pc.x, pc.y, tx, ty) - pc.ang);
    pc
      ..steer = clampTo(diff * 2.5, -1, 1)
      ..throttle = 1
      ..brake = 0
      ..hand = false;
    _demoStuck = pc.speed < 2 * pxm ? _demoStuck + dt : 0;
    if (_demoRev > 0) {
      _demoRev -= dt;
      pc
        ..throttle = -1
        ..steer = -pc.steer;
    } else if (_demoStuck > 1) {
      _demoRev = 0.9;
      _demoStuck = 0;
    }
  }

  void _onFoot(double dt) {
    final p = player, pc = pcar;
    pc
      ..throttle = 0
      ..steer = 0
      ..brake = 1
      ..hand = false;
    if (p.stun > 0) p.stun -= dt;
    // on foot at 7.7 m/s; aim and fire with the right thumb on a phone, the mouse on a computer
    // steer() so parked cars and wrecks work as cover
    final firing = steer(7.7 * pxm, dt, (_) {}, camX: camX, camY: camY, canMove: p.stun <= 0);
    p
      ..cool = math.max(0, p.cool - dt)
      ..fireT = math.max(0, p.fireT - dt);
    if (firing && p.cool <= 0 && p.stun <= 0 && !p.out) useWeapon(p);
    batonTick(p, runners, (t) {
      final r = t as Runner;
      r
        ..hp = math.max(0, r.hp - 1)
        ..hitT = 0.18
        ..stun = math.max(r.stun, 1.3)
        ..shooting = false;
      if (r.hp <= 0) {
        r
          ..out = true
          ..moving = false;
        sfx(Sfx.arrest);
        toast('Robber gave up and surrendered', 1.6);
      }
    }, dt);
    heal(p, dt, k: 1.2);
    p.hitT = math.max(0, p.hitT - dt);
  }

  // ------------------------------------------------------------------ step

  @override
  void step(double dt) {
    time += dt;
    final p = player, pc = pcar, g = gcar;
    p.anim += dt;
    handleWeaponInput(dt);
    if (input.toggleCar) toggleCar();
    if (inCar) {
      _drive();
      if (demo) _demoDrive(dt);
      p.aiming = false;
    } else if (!p.out) {
      _onFoot(dt);
    }
    final walkers = <Character>[
      for (final r in runners)
        if (!r.escaped && !r.out) r,
      if (!inCar) p,
    ];
    _getawayAI(g, dt);
    for (final t in traffic) {
      if (t.bump > 0) t.bump -= dt;
      _trafficAI(t, walkers);
    }
    final all = [pc, g, ...traffic];
    // flat tyres pull the steering
    for (final c in all) {
      if (c.hull.flats > 0) c.steer = clampTo(c.steer + c.hull.pull, -1, 1);
    }
    boxT = math.max(0, boxT - dt);
    if (spikeT > 0) {
      spikeT -= dt;
      if (spikeT <= 0) _spikes();
    }
    final boxed = boxT > 0 ? Radio.boxPace : 1.0;
    if (!g.crashed) stepCar(g, dt, (g.top ?? 29 * pxm) * g.hull.pace * boxed, 10.5 * pxm, skids);
    if (!pc.hull.wrecked) stepCar(pc, dt, 37 * pxm * pc.hull.pace, 14 * pxm, skids);
    for (final t in traffic) {
      if (!t.hull.wrecked) stepCar(t, dt, 16 * pxm * t.hull.pace, 6 * pxm, skids);
    }
    _still(all);
    for (var i = 0; i < all.length; i++) {
      for (var j = i + 1; j < all.length; j++) {
        collideCars(all[i], all[j]);
      }
    }
    _still(all);
    for (final c in all) {
      collideSolids(c);
    }
    // burning cars burn out; a new wreck keeps its place as cover
    for (final c in all) {
      if (c.hull.tick(dt)) _wrecked(c);
      if (c.hull.wrecked) c.coverBox ??= c.bounds;
    }
    if (pc.hull.wrecked && inCar) _bailOut();
    topSpeed = math.max(topSpeed, pc.speed / pxm);

    // people
    for (final r in runners) {
      r
        ..anim += dt
        ..fireT = math.max(0, r.fireT - dt);
      _runnerAI(r, dt);
    }
    if (!inCar) {
      for (final s in city.solidsAt(p.x, p.y)) {
        circleRectPush(p, p.r, s);
      }
    }
    final people = <Character>[
      for (final r in runners)
        if (!r.escaped) r,
      if (!inCar) p,
    ];
    for (final ch in people) {
      for (final c in all) {
        if ((ch.x - c.x).abs() > 120 || (ch.y - c.y).abs() > 120) continue;
        for (final q in c.circles()) {
          final dx = ch.x - q[0], dy = ch.y - q[1], d = _hyp(dx, dy), m = ch.r + c.wid / 2;
          if (d < m && d > 0.01) {
            ch
              ..x += dx / d * (m - d)
              ..y += dy / d * (m - d);
            if (c.speed > 4 * pxm && !ch.out) {
              ch.stun = 0.9;
              if (ch.isPlayer) toast('Watch the traffic!', 1);
            }
          }
        }
      }
    }

    stepBullets(dt, (b) => _bullet(b, all));
    for (final r in runners) {
      r.hitT = math.max(0, r.hitT - dt);
    }

    // arrests and escapes
    final x0 = px, y0 = py;
    for (final r in runners) {
      if (r.out || r.escaped) continue;
      if (!inCar && !p.out && _hyp(r.x - p.x, r.y - p.y) < p.r + r.r + 4) {
        r
          ..out = true
          ..moving = false
          ..ang = angTo(r.x, r.y, p.x, p.y);
        sfx(Sfx.arrest);
        toast('Robber arrested', 1.5);
      } else if (_hyp(r.x - x0, r.y - y0) / pxm > escapeM) {
        r.escaped = true;
        toast('A robber got away', 2);
      }
    }
    if (!g.crashed && !g.escaped && _hyp(g.x - x0, g.y - y0) / pxm > escapeM) {
      g.escaped = true;
      toast('The getaway truck got away', 2.5);
    }

    // camera (both axes, looking ahead in the direction of travel)
    final lx = inCar ? clampTo(pc.vx * 0.45, -380, 380) : 0.0, ly = inCar ? clampTo(pc.vy * 0.35, -170, 170) : 0.0;
    final k = math.min(1.0, 3.5 * dt);
    camX += (x0 - _w / 2 + lx - camX) * k;
    camY += (y0 - _h / 2 + ly - camY) * k;
    shake = math.max(0, shake - 30 * dt);

    // traffic recycling
    final ccx = camX + _w / 2, ccy = camY + _h / 2;
    for (var i = traffic.length - 1; i >= 0; i--) {
      final t = traffic[i];
      if (t.dead || _hyp(t.x - ccx, t.y - ccy) > 2600) {
        traffic.removeAt(i);
        _spawnTraffic(false);
      }
    }
    while (traffic.length < 24) {
      if (_spawnTraffic(false) == null) break;
    }

    // smoke
    if (g.crashed && rng.next() < 0.4) smoke.add(Smoke(g.x + rand(-10, 10), g.y + rand(-10, 10), 6, 1.6));
    for (final c in all) {
      if (c.hull.stage.index >= CarStage.smoking.index && inView(c.x, c.y)) _carSmoke(c);
    }
    if (g.spin && rng.next() < 0.6) smoke.add(Smoke(g.x, g.y, 5, 0.9));
    for (final s in smoke) {
      s
        ..t -= dt
        ..r += 16 * dt
        ..y -= 6 * dt;
    }
    smoke.removeWhere((s) => s.t <= 0);
    stepEffects(dt);

    if (demo) {
      if (g.crashed || g.escaped || pc.hull.wrecked || time > 75) _demoEnd += dt;
      input.clearOneShots();
      return;
    }
    if (!over) {
      if (p.out) {
        _end(downed: true);
      } else if (g.escaped) {
        _end();
      } else if (g.crashed && runners.every((r) => r.out || r.escaped)) {
        _end();
      }
    }
    input.clearOneShots();
  }

  /// One bullet sub-step: buildings, cars, then people. Port of the bullet loop in
  /// `chaseUpdate`.
  bool _bullet(Bullet b, List<Car> all) {
    // your rounds pass over the parked car you are in cover behind
    for (final s in city.solidsAt(b.x, b.y, 0)) {
      if (b.x > s.x && b.x < s.x + s.w && b.y > s.y && b.y < s.y + s.h && stopsBullet(b, s)) {
        spark(b.x, b.y);
        return true;
      }
    }
    for (final c in all) {
      if ((c.x - b.x).abs() < 60 &&
          (c.y - b.y).abs() < 60 &&
          c.circles().any((q) => _hyp(q[0] - b.x, q[1] - b.y) < c.wid / 2)) {
        final box = c.coverBox;
        if (box != null && !stopsBullet(b, box)) continue;
        spark(b.x, b.y, color: SparkColors.car);
        _shootCar(c, b);
        return true;
      }
    }
    final p = player;
    if (b.team == Team.robber) {
      if (!inCar && !p.out && _hyp(p.x - b.x, p.y - b.y) < p.r + 1) {
        p
          ..hp -= gunHit(p, b.dmg)
          ..hitT = 0.18
          ..lastHit = time;
        notePain(b.owner);
        spark(b.x, b.y, color: SparkColors.hit, n: 5);
        sfx(Sfx.hit);
        if (p.hp <= 0) {
          p
            ..hp = 0
            ..out = true
            ..moving = false
            ..aiming = false;
          toast('Officer down', 2);
        }
        return true;
      }
      return false;
    }
    for (final r in runners) {
      if (r.out || r.escaped) continue;
      if (_hyp(r.x - b.x, r.y - b.y) < r.r + 1) {
        r.hitT = 0.18;
        hits++;
        markHit(r, stun: b.kind == ShotKind.taser);
        if (b.kind == ShotKind.taser) {
          r
            ..stun = 3
            ..shooting = false;
          spark(b.x, b.y, color: SparkColors.taser, n: 8);
          sfx(Sfx.zap);
          toast('Tased! Run over and cuff them', 1.5);
          return true;
        }
        r
          ..hp -= gunHit(r, b.dmg)
          ..stun = math.max(r.stun, 0.35)
          ..shooting = false;
        spark(b.x, b.y, color: SparkColors.hit, n: 5);
        sfx(Sfx.hit);
        if (r.hp <= 0) {
          killPerson(r);
          toast('Robber shot dead', 1.6);
        }
        return true;
      }
    }
    return false;
  }

  // ------------------------------------------------------------------ collisions

  /// Two cars bump: pushed apart by mass, bounce, spin, lose grip on a hard hit. A ram
  /// from you costs the getaway driver control until they spin out. Port of `collideCars`.
  void collideCars(Car a, Car b) {
    if ((a.x - b.x).abs() > 140 || (a.y - b.y).abs() > 140) return;
    final ra = a.wid / 2, rb = b.wid / 2;
    for (final p in a.circles()) {
      for (final q in b.circles()) {
        final dx = q[0] - p[0], dy = q[1] - p[1], d = _hyp(dx, dy), m = ra + rb;
        if (d >= m || d < 0.01) continue;
        // wrecks and the crashed truck do not budge
        final ia = a.hull.wrecked || a.crashed ? 0.0 : 1 / a.mass,
            ib = b.hull.wrecked || b.crashed ? 0.0 : 1 / b.mass,
            s = ia + ib;
        if (s == 0) continue;
        final nx = dx / d, ny = dy / d, pen = m - d;
        a
          ..x -= nx * pen * ia / s
          ..y -= ny * pen * ia / s;
        b
          ..x += nx * pen * ib / s
          ..y += ny * pen * ib / s;
        final rv = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny;
        if (rv >= 0) continue;
        final j = -1.35 * rv / s;
        a
          ..vx -= nx * j * ia
          ..vy -= ny * j * ia;
        b
          ..vx += nx * j * ib
          ..vy += ny * j * ib;
        final imp = -rv / pxm;
        final ta = (p[0] - a.x) * ny - (p[1] - a.y) * nx, tb = (q[0] - b.x) * ny - (q[1] - b.y) * nx;
        a.av -= ta * imp * 0.006;
        b.av += tb * imp * 0.006;
        if (imp > 4) {
          a.gripT = math.max(a.gripT, 0.25 + imp * 0.02);
          b.gripT = math.max(b.gripT, 0.25 + imp * 0.02);
        }
        if (imp > 2) {
          spark((p[0] + q[0]) / 2, (p[1] + q[1]) / 2, n: 8);
          if (imp > 4) {
            sfx(Sfx.crash);
            if (a.role == CarRole.player || b.role == CarRole.player) shake = math.min(10, imp);
          }
        }
        for (final (me, other) in [(a, b), (b, a)]) {
          // a crash dents both cars; traffic you hit counts against you
          if (imp > CarDamage.ramMin) _damageCar(me, imp * CarDamage.ram, byPlayer: other.role == CarRole.player);
          if (me.role == CarRole.getaway && other.role == CarRole.player && !me.spin && !me.crashed && imp > 2.5) {
            final dmg = (imp * 5.5).roundToDouble();
            me.control = math.max(0, me.control - dmg);
            rams++;
            me
              ..gripT = math.max(me.gripT, 0.5 + imp * 0.04)
              ..av += (rng.next() < 0.5 ? -1 : 1) * imp * 0.08;
            if (me.control <= 0) {
              spinOut(me);
            } else {
              toast('Hit! Getaway control ${me.control.ceil()}%', 1.1);
            }
          }
          if (me.role == CarRole.traffic) me.bump = 1.6;
        }
      }
    }
  }

  void spinOut(Car g) {
    if (g.spin || g.crashed) return;
    g
      ..spin = true
      ..gripT = 2.2
      ..av += (g.av >= 0 ? 1 : -1) * 4.5
      ..throttle = 0;
    toast('They spun out! Stay on them', 1.6);
  }

  /// A car hits buildings, trees, parked cars and lamp posts: pushed out and bounced, and
  /// the getaway driver loses control on a hard hit. Port of `collideSolids`.
  void collideSolids(Car c) {
    final solids = city.solidsAt(c.x, c.y);
    final r = c.wid / 2;
    for (final p in c.circles()) {
      for (final s in solids) {
        if ((p[0] - (s.x + s.w / 2)).abs() > s.w / 2 + r + 2 || (p[1] - (s.y + s.h / 2)).abs() > s.h / 2 + r + 2) {
          continue;
        }
        final o = V2(p[0], p[1]);
        if (!circleRectPush(o, r, s)) continue;
        final dx = o.x - p[0], dy = o.y - p[1], d = _hyp(dx, dy) == 0 ? 1.0 : _hyp(dx, dy), nx = dx / d, ny = dy / d;
        c
          ..x += dx
          ..y += dy;
        p[0] += dx;
        p[1] += dy;
        final vn = c.vx * nx + c.vy * ny;
        if (vn < 0) {
          c
            ..vx -= 1.3 * vn * nx
            ..vy -= 1.3 * vn * ny;
          final imp = -vn / pxm;
          c.av += ((p[0] - c.x) * ny - (p[1] - c.y) * nx) * imp * 0.004;
          if (imp > CarDamage.wallMin) _damageCar(c, imp * CarDamage.wall);
          if (imp > 5) {
            spark(o.x - nx * r, o.y - ny * r, n: 10);
            sfx(Sfx.crash);
            if (c.role == CarRole.player) shake = math.min(10, imp);
          }
          if (c.role == CarRole.getaway && !c.spin && !c.crashed && imp > 6) {
            c.control = math.max(0, c.control - (imp * 4).roundToDouble());
            if (c.control <= 0) {
              spinOut(c);
            } else {
              toast('They hit a wall! Control ${c.control.ceil()}%', 1.1);
            }
          }
          if (c.role == CarRole.getaway && c.spin && imp > 3) {
            c
              ..vx *= 0.4
              ..vy *= 0.4
              ..av *= 0.5;
          }
        }
      }
    }
  }

  // ------------------------------------------------------------------ traffic

  /// Adds a car on a random lane 1100-1900 px away and out of sight (250-2200 px at the
  /// start, keeping the opening stretch clear). Returns null after 12 failed tries.
  /// Port of `spawnTraffic`.
  Car? _spawnTraffic(bool initial) {
    final cx = camX + _w / 2, cy = camY + _h / 2;
    for (var tries = 0; tries < 12; tries++) {
      final axis = rng.next() < 0.5 ? Axis.h : Axis.v;
      final dist = initial ? rand(250, 2200) : rand(1100, 1900), a = rand(0, math.pi * 2);
      var x = cx + math.cos(a) * dist, y = cy + math.sin(a) * dist;
      final k = ((axis == Axis.h ? y : x) / cell).round();
      final h = axis == Axis.h ? Heading(rng.next() < 0.5 ? 1 : -1, 0) : Heading(0, rng.next() < 0.5 ? 1 : -1);
      final lane = rng.next() < 0.5 ? 0 : 1;
      final route = Route(axis, k, h, lane);
      if (axis == Axis.h) {
        y = route.coord;
      } else {
        x = route.coord;
      }
      final along = axis == Axis.h ? x : y, toCross = (along - (along / cell).round() * cell).abs();
      if (toCross < roadHalf + 50) continue;
      if (!initial && x > camX - 120 && x < camX + _w + 120 && y > camY - 120 && y < camY + _h + 120) continue;
      if (initial && (y - 50).abs() < 120 && x > 0 && x < 1700) continue;
      if ([...traffic, pcar, gcar].any((c) => _hyp(c.x - x, c.y - y) < 200)) continue;
      final key = trafficKeys[(rng.next() * trafficKeys.length).floor()];
      final cruise = rand(10, 14) * pxm;
      final t = Car(key, x, y, h.ang, CarRole.traffic, carSizes, cruise * 0.8)
        ..cruise = cruise
        ..setRoute(axis, k, h, lane);
      traffic.add(t);
      return t;
    }
    return null;
  }

  /// Free road ahead of [c] in px, looking at cars in [list] within its lane band (or
  /// the band [laneOffset] px to its right) and [people] in its path. Port of `freeAhead`.
  double freeAhead(Car c, Iterable<Car> list, Iterable<Character> people, [double? laneOffset]) {
    final fx = c.fx, fy = c.fy, rx = -fy, ry = fx;
    var best = 9999.0;
    for (final o in list) {
      if (identical(o, c)) continue;
      final dx = o.x - c.x, dy = o.y - c.y;
      if (dx.abs() > 600 || dy.abs() > 600) continue;
      final along = dx * fx + dy * fy, lat = dx * rx + dy * ry;
      final band = laneOffset != null ? (lat - laneOffset).abs() : lat.abs();
      if (band > 30 || along < -c.len * 0.4) continue;
      best = math.min(best, along - (o.len + c.len) / 2);
    }
    for (final ch in people) {
      final dx = ch.x - c.x, dy = ch.y - c.y, along = dx * fx + dy * fy, lat = dx * rx + dy * ry;
      if (lat.abs() < 34 && along > 0) best = math.min(best, along - c.len / 2 - 10);
    }
    return best;
  }

  Turn _trafficTurn(Car c) {
    final r = rng.next();
    return r < 0.5
        ? Turn.s
        : r < 0.75
        ? Turn.l
        : Turn.r;
  }

  void _trafficAI(Car t, List<Character> people) {
    if (t.hull.wrecked) {
      t
        ..throttle = 0
        ..brake = 1
        ..steer = 0;
      return;
    }
    if (t.bump > 0) {
      t
        ..throttle = 0
        ..brake = 0.6
        ..steer = 0;
      return;
    }
    if (t.route == null) return;
    final diff = followRoute(t, _trafficTurn);
    final sp0 = t.speed;
    t.waitT = sp0 < 0.5 * pxm ? t.waitT + 1 / 60 : 0;
    if (t.waitT > 4) {
      if (!inView(t.x, t.y, 200)) {
        t.dead = true;
      } else {
        t
          ..creepT = 1.2
          ..waitT = 0;
      }
    }
    if (t.creepT > 0) t.creepT -= 1 / 60;
    final free = t.creepT > 0
        ? math.max(70.0, freeAhead(t, [pcar], people))
        : freeAhead(t, [...traffic, pcar, gcar], people);
    final target = t.cruise * (diff > 0.35 || t.turn == Turn.l || t.turn == Turn.r ? 0.55 : 1), sp = t.speed;
    if (free < 60) {
      t
        ..throttle = 0
        ..brake = 1;
    } else if (free < 140) {
      t
        ..throttle = 0
        ..brake = 0.45;
    } else {
      t
        ..brake = sp > target * 1.15 ? 0.3 : 0
        ..throttle = sp < target ? 0.7 : 0;
    }
    if (t.brake == 1 && sp < 10) {
      t.horn -= 1 / 60;
      if (t.horn <= 0) {
        t.horn = rand(2.5, 4);
        sfx(Sfx.ping);
      }
    }
  }

  // ------------------------------------------------------------------ the getaway car

  /// The driver's turn, called out by dispatch now and then.
  Turn _callTurn(Car g) {
    final t = _getawayTurn(g);
    if (t != Turn.s && time - _turnCalled > 4) {
      _turnCalled = time;
      radioIn('Dispatch', Phrase.status, 'Suspect turning ${t == Turn.l ? 'left' : 'right'} ahead.');
    }
    return t;
  }

  double _turnCalled = -9;

  // ------------------------------------------------------------------ radio

  /// Seconds left of "Need backup" (units boxing the truck in) and until the spike strip.
  double boxT = 0, spikeT = 0;

  /// The menu demo stays off the air.
  @override
  void radioIn(String who, Phrase phrase, [String detail = '', bool urgent = false]) {
    if (!demo) super.radioIn(who, phrase, detail, urgent);
  }

  @override
  String statusReport() {
    final g = gcar;
    if (!g.crashed && !g.escaped) {
      final d = _hyp(g.x - pcar.x, g.y - pcar.y) / pxm;
      return 'Truck ${d.round()} m ahead of your car, ${g.control.round()}% control.';
    }
    final free = runners.where((r) => !r.out && !r.escaped).length,
        caught = runners.where((r) => r.out && !r.dead).length;
    return '$free of the crew running, $caught in custody.';
  }

  @override
  (String, String) hearRadio(Phrase p) {
    final g = gcar, rolling = !g.crashed && !g.escaped;
    switch (p) {
      case Phrase.backup:
        if (!rolling) return ('Dispatch', "They're out of the truck. You're on your own.");
        if (!spend(p)) return ('Dispatch', 'Every unit is already on them.');
        boxT = Radio.boxTime;
        return ('Dispatch', 'Units boxing them in for ${Radio.boxTime.round()} s.');
      case Phrase.lockdown:
        if (!rolling) return ('Dispatch', "They're out of the truck.");
        if (!spend(p)) return ('Dispatch', 'The spike strip is used.');
        spikeT = Radio.spikeTime;
        return ('Dispatch', 'Spike strip going down ahead of them.');
      default:
        return super.hearRadio(p);
    }
  }

  /// The spike strip: one of the truck's tyres goes, if it is still rolling.
  void _spikes() {
    final g = gcar;
    if (g.crashed || g.escaped) return;
    g.hull.blowTyre(rng.next() < 0.5 ? -1 : 1);
    radioIn('Dispatch', Phrase.lockdown, 'Spikes got them: a tyre is gone.', true);
  }

  /// At each crossing the driver mostly turns away from you, preferring straight on.
  Turn _getawayTurn(Car g) {
    var ax = g.x - px, ay = g.y - py;
    final l = _hyp(ax, ay) == 0 ? 1.0 : _hyp(ax, ay);
    ax /= l;
    ay /= l;
    var best = Turn.s;
    var bs = -1e9;
    for (final t in Turn.values) {
      final h = turnHeading(g.route!.h, t);
      final s = (h.dx * ax + h.dy * ay) * 2 + (t == Turn.s ? 0.35 : 0) + rand(0, 0.9);
      if (s > bs) {
        bs = s;
        best = t;
      }
    }
    return best;
  }

  void _getawayAI(Car g, double dt) {
    if (g.crashed || g.escaped) {
      g
        ..throttle = 0
        ..steer = 0
        ..brake = 1;
      return;
    }
    if (g.spin) {
      g
        ..throttle = 0
        ..steer = 0
        ..brake = 0.35;
      if (g.speed < 1.2 * pxm && g.gripT < 1.6) _crashGetaway(g);
      return;
    }
    final pc = pcar, sp = g.speed;
    g.stuckT = sp < 3 * pxm ? g.stuckT + dt : 0;
    final pinned = _hyp(pc.x - g.x, pc.y - g.y) < (g.len + pc.len) / 2 + 12;
    if (g.stuckT > 0.6 && pinned) {
      g.control = math.max(0, g.control - 32 * dt);
      toast('Boxed in! Getaway control ${g.control.ceil()}%', 0.4);
      if (g.control <= 0) {
        _crashGetaway(g);
        return;
      }
    }
    if (g.revT > 0) {
      g
        ..revT -= dt
        ..throttle = -1
        ..brake = 0
        ..steer = g.revSteer;
      return;
    }
    if (g.stuckT > 1.2 && !pinned) {
      g
        ..revT = 0.9
        ..revSteer = rng.next() < 0.5 ? -1 : 1
        ..stuckT = 0;
      // after backing out, pick up the nearest road again
      final horiz = math.sin(g.ang).abs() > math.cos(g.ang).abs();
      final sx = math.sin(g.ang).sign, sy = -math.cos(g.ang).sign;
      final h = horiz ? Heading(sx == 0 ? 1 : sx.toInt(), 0) : Heading(0, sy == 0 ? 1 : sy.toInt());
      g.setRoute(horiz ? Axis.h : Axis.v, ((horiz ? g.y : g.x) / cell).round(), h, 0);
      return;
    }
    final others = [...traffic, pc];
    // pick the freer of its two lanes
    g.laneT -= dt;
    if (g.laneT <= 0 && g.turn == null) {
      g.laneT = 0.35;
      final route = g.route!;
      final rt = route.h.right, cur = route.axis == Axis.h ? g.y : g.x;
      var bestLane = route.lane;
      var bestFree = -1.0;
      for (final lane in const [0, 1]) {
        final lc = Route(route.axis, route.k, route.h, lane).coord;
        final off = (lc - cur) * (route.axis == Axis.h ? rt.dy : rt.dx);
        final f = math.min(500.0, freeAhead(g, others, const [], off)) + (lane == route.lane ? 40 : 0);
        if (f > bestFree) {
          bestFree = f;
          bestLane = lane;
        }
      }
      route.lane = bestLane;
    }
    final diff = followRoute(g, _callTurn);
    final free = freeAhead(g, others, const []);
    final turning = g.turn == Turn.l || g.turn == Turn.r;
    final gap = _hyp(g.x - px, g.y - py) / pxm;
    g.top =
        (gap < 150
            ? 27
            : gap < 350
            ? 24
            : 22) *
        pxm;
    final target = turning || diff > 0.4 ? 12 * pxm : g.top!;
    if (free < 80) {
      g
        ..throttle = 0
        ..brake = 0.8;
    } else if (sp > target) {
      g
        ..throttle = 0
        ..brake = 0.6;
    } else {
      g
        ..throttle = 1
        ..brake = 0;
    }
    // nudge away from the police car when side by side
    final dx = pc.x - g.x, dy = pc.y - g.y, fx = g.fx, fy = g.fy;
    final lat = dx * -fy + dy * fx, al = dx * fx + dy * fy;
    if (al.abs() < g.len && lat.abs() < 70) g.steer = clampTo(g.steer - lat.sign * 0.5, -1, 1);
  }

  /// The getaway car is wrecked: three robbers bail out, running away from you.
  void _crashGetaway(Car g) {
    if (g.crashed) return;
    g
      ..crashed = true
      ..spin = false
      ..vx = 0
      ..vy = 0
      ..av = 0;
    phase = ChasePhase.foot;
    sfx(Sfx.crash);
    shake = 10;
    toast('They crashed and bailed! Get out and chase them on foot', 3);
    radioIn('Dispatch', Phrase.status, "They've bailed. Three on foot.");
    final away = angTo(px, py, g.x, g.y);
    const offs = [-1.1, 1.1, math.pi];
    for (var i = 0; i < 3; i++) {
      final a = away + offs[i];
      final anim = rng.next() * 3;
      final gun = i == 2 && rng.next() < difficulty.rifle * 1.5 ? CrimGun.rifle : CrimGun.pistol;
      final r = Runner(
        g.x + dirX(a) * 34,
        g.y + dirY(a) * 34,
        headA: a,
        shootCD: rand(1.5, 3),
        base: rand(6.0, 6.5) * pxm,
        anim: anim,
      );
      runners.add(armCriminal(r, gun) as Runner);
    }
  }

  // ------------------------------------------------------------------ the runners

  /// [r] stops running and puts their hands up: taken alive on the spot.
  void _surrender(Runner r) {
    r
      ..out = true
      ..moving = false
      ..aiming = false
      ..shooting = false
      ..ang = angTo(r.x, r.y, player.x, player.y);
    sfx(Sfx.arrest);
    toast('Robber stopped and put their hands up', 1.6);
  }

  // ------------------------------------------------------------------ shout

  /// Only on foot: from the car the siren does the talking.
  @override
  bool get canShout => !inCar && !demo;

  /// Runners in range with a clear line between the buildings. They know they are being
  /// chased, so none is caught off guard.
  @override
  List<(Character, bool)> hearShout() {
    final p = player;
    return [
      for (final r in runners)
        if (!r.out && !r.escaped && r.stun <= 0 && r.distTo(p) < Shout.range && city.lineClear(r.x, r.y, p.x, p.y))
          (r, true),
    ];
  }

  @override
  void complied(Character e) => _surrender(e as Runner);

  void _runnerAI(Runner r, double dt) {
    if (r.out || r.escaped) return;
    if (r.stun > 0) {
      r
        ..stun -= dt
        ..moving = false
        ..aiming = false
        ..shooting = false;
      return;
    }
    final p = player;
    final x0 = px, y0 = py;
    final d = _hyp(r.x - x0, r.y - y0);
    // turn and fire a short burst when the officer is close on foot with a clear line of sight
    r.shootCD -= dt;
    if (r.shooting) {
      r
        ..moving = false
        ..aiming = true
        ..ang = angTo(r.x, r.y, p.x, p.y)
        ..headA = r.ang
        ..shotT -= dt;
      if (r.shotT <= 0 && r.shots > 0 && !p.out) {
        crimFire(r, r.ang, 0.01);
        r
          ..shots -= 1
          ..shotT = r.gun!.cycle;
      }
      if (r.shots <= 0 && r.shotT <= 0) {
        r
          ..shooting = false
          ..aiming = false
          ..shootCD = rand(2.6, 4.6) * crimReact;
      }
      return;
    }
    // cornered: officer close, runner tired or hurt, nowhere to go. Most give up; the
    // bloodthirsty turn and fight
    if (!inCar && !p.out && d < 330 && city.lineClear(r.x, r.y, p.x, p.y)) {
      final allies = runners.where((o) => o != r && !o.out && !o.escaped && _hyp(o.x - r.x, o.y - r.y) < 300).length;
      if (pressureTick(r, dt, [p, if (d < 140) p], allies)) {
        _surrender(r);
        return;
      }
    }
    if (!inCar &&
        !p.out &&
        r.shootCD <= 0 &&
        d > 50 &&
        d < (r.gun == CrimGun.rifle ? 420 : 330) &&
        city.lineClear(r.x, r.y, p.x, p.y) &&
        coverClear(r, p, const [])) {
      r
        ..shooting = true
        ..shots = r.gun == CrimGun.rifle ? 3 : 2
        ..shotT = crimAim(r, 0.7)
        ..moving = false;
      return;
    }
    r
      ..runT += dt
      ..speed = r.base * (1 - 0.2 * math.min(1, r.runT / 22)); // they tire out
    final solids = city.solidsAt(r.x, r.y);
    r
      ..pickT -= dt
      ..juke -= dt;
    if (d < 110 && r.juke <= 0) {
      r
        ..jukeT = 0.6
        ..jukeA = rng.next() < 0.5 ? -1.3 : 1.3
        ..juke = rand(2.5, 4);
    }
    if (r.pickT <= 0) {
      r.pickT = 0.15;
      final flee = angTo(x0, y0, r.x, r.y);
      final base = flee + (r.jukeT > 0 ? r.jukeA : 0);
      for (final off in const [0.0, 0.45, -0.45, 0.9, -0.9, 1.4, -1.4, 2.1, -2.1, 2.8]) {
        final a = base + off * (r.side == 0 ? 1 : r.side);
        if (!pointBlocked(r.x + dirX(a) * 36, r.y + dirY(a) * 36, r.r, solids)) {
          r.wantA = a;
          if (off != 0) r.side = off.sign;
          break;
        }
      }
    }
    r.jukeT -= dt;
    // trapped in a corner: wander off in a fresh direction for a moment
    r.chkT += dt;
    if (r.chkT > 2) {
      final last = r.lastPos;
      if (last != null && _hyp(r.x - last.x, r.y - last.y) < 1.5 * pxm) {
        r
          ..wanderT = 1.2
          ..wanderA = rand(0, math.pi * 2);
      }
      r
        ..lastPos = V2(r.x, r.y)
        ..chkT = 0;
    }
    if (r.wanderT > 0) {
      r
        ..wanderT -= dt
        ..wantA = r.wanderA;
    }
    final want = r.wantA;
    if (want != null) r.headA += clampTo(wrapAng(want - r.headA), -7 * dt, 7 * dt);
    r
      ..x += dirX(r.headA) * r.speed * r.pace * dt
      ..y += dirY(r.headA) * r.speed * r.pace * dt
      ..moving = true
      ..aiming = false
      ..ang = r.headA;
    for (final s in solids) {
      circleRectPush(r, r.r, s);
    }
  }

  // ------------------------------------------------------------------ car damage

  /// Wrecks and the crashed truck stay where they are.
  void _still(List<Car> all) {
    for (final c in all) {
      if (c.crashed || c.hull.wrecked) c.vx = c.vy = c.av = 0;
    }
  }

  /// [c] takes [dmg]; damage you do to traffic counts against you.
  void _damageCar(Car c, double dmg, {bool byPlayer = false}) {
    final bystander = byPlayer && c.role == CarRole.traffic;
    if (bystander && bystanders.add(c) && bystanders.length == 1) toast('Civilian car hit: careful', 1.6);
    if (c.hull.hit(dmg, player: bystander)) _wrecked(c);
  }

  /// A round hit [c]: damage by the gun, and a tyre near either end, a third of the time.
  void _shootCar(Car c, Bullet b) {
    final dmg = CarDamage.ofRound(b);
    if (dmg <= 0) return;
    _damageCar(c, dmg, byPlayer: b.owner.isPlayer);
    final dx = b.x - c.x, dy = b.y - c.y, along = dx * c.fx + dy * c.fy;
    if (along.abs() > c.len / 2 * (1 - CarDamage.tyreZone) && rng.next() < CarDamage.tyreChance) {
      final side = dx * math.cos(c.ang) + dy * math.sin(c.ang);
      if (c.hull.blowTyre(side) && b.owner.isPlayer && c.role == CarRole.getaway) toast('Tyre hit!', 1.1);
    }
  }

  /// [c] is burnt out or smashed: it stops for good. Your car leaves you on foot; the
  /// truck's crew bail out.
  void _wrecked(Car c) {
    c
      ..vx = 0
      ..vy = 0
      ..av = 0
      ..throttle = 0;
    spark(c.x, c.y, color: SparkColors.car, n: 12);
    sfx(Sfx.crash);
    if (identical(c, gcar)) {
      _crashGetaway(c);
    } else if (identical(c, pcar)) {
      _bailOut();
    }
  }

  /// Your car is wrecked: out you get, wherever it is.
  void _bailOut() {
    if (!inCar) return;
    final c = pcar, rx = math.cos(c.ang), ry = math.sin(c.ang);
    inCar = false;
    player
      ..x = c.x - rx * (c.wid / 2 + 18)
      ..y = c.y - ry * (c.wid / 2 + 18)
      ..ang = c.ang;
    toast('Your car is wrecked. Go after them on foot', 2.4);
  }

  /// Smoke off a smoking car, flame and black smoke off a burning one, a wisp off a wreck.
  void _carSmoke(Car c) {
    final stage = c.hull.stage;
    final x = c.x + c.fx * c.len * 0.3, y = c.y + c.fy * c.len * 0.3; // the engine, at the front
    if (stage == CarStage.smoking && rng.next() < 0.15) {
      smoke.add(Smoke(x + rand(-6, 6), y + rand(-6, 6), 5, 1.2));
    } else if (stage == CarStage.burning) {
      if (rng.next() < 0.5) smoke.add(Smoke(x + rand(-10, 10), y + rand(-10, 10), 4, 0.45, fire: true));
      if (rng.next() < 0.3) smoke.add(Smoke(x + rand(-8, 8), y + rand(-8, 8), 7, 1.6, dark: true));
    } else if (stage == CarStage.wreck && rng.next() < 0.12) {
      smoke.add(Smoke(c.x + rand(-12, 12), c.y + rand(-12, 12), 6, 1.8, dark: true));
    }
  }

  // ------------------------------------------------------------------ HUD data

  /// What the HUD lists: the getaway car until it crashes, then each runner. Port of
  /// `chaseTargets`.
  List<ChaseTarget> get targets {
    final g = gcar, x0 = px, y0 = py;
    if (!g.crashed) {
      return [
        ChaseTarget(
          'Getaway truck',
          g.escaped ? null : _hyp(g.x - x0, g.y - y0) / pxm,
          g.x,
          g.y,
          g.escaped ? 'got away' : 'control ${g.control.ceil()}%',
        ),
      ];
    }
    return [
      for (var i = 0; i < runners.length; i++)
        ChaseTarget(
          'Robber ${i + 1}',
          runners[i].out || runners[i].escaped ? null : _hyp(runners[i].x - x0, runners[i].y - y0) / pxm,
          runners[i].x,
          runners[i].y,
          runners[i].out
              ? 'arrested'
              : runners[i].escaped
              ? 'got away'
              : '',
        ),
    ];
  }

  // ------------------------------------------------------------------ the end

  void _end({bool downed = false}) {
    over = true;
    const total = 3;
    final caught = runners.where((r) => r.out && !r.dead).length, killed = runners.where((r) => r.dead).length;
    final away = gcar.escaped ? total : runners.where((r) => r.escaped).length;
    final win = !downed && caught + killed == total;
    result = MissionStats(
      result: win
          ? MissionResult.win
          : downed
          ? MissionResult.down
          : MissionResult.escaped,
      time: time,
      takenAlive: caught,
      killed: killed,
      shots: shots,
      hits: hits,
      eyebrow: downed ? 'OFFICER DOWN' : 'CHASE OVER',
      title: downed
          ? 'You were taken down. $caught of $total caught'
          : caught == total
          ? 'The whole crew is in custody'
          : caught + killed == total
          ? 'Crew stopped: $caught in custody, $killed dead'
          : caught + killed > 0
          ? '${caught + killed} of $total robbers stopped'
          : 'They got away',
      rows: [
        ('Time', '${time.floor()}s'),
        ('Taken alive', '$caught / $total'),
        ('Killed', '$killed'),
        ('Got away', '$away'),
        ('Rams', '$rams'),
        ('Accuracy', '${MissionStats.accuracyOf(shots, hits)}%'),
        ('Top speed', '${(topSpeed * 3.6).round()} km/h'),
        ('Bystander cars hit', '${bystanders.length}'),
        if (faction != Faction.none) ('Crew', faction.label),
      ],
    );
  }
}

double _hyp(double x, double y) => math.sqrt(x * x + y * y);
