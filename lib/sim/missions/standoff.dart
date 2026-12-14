import 'dart:math' as math;

import '../ai/fireteam.dart';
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
import '../vehicles/damage.dart';
import '../world/map_data.dart';
import '../world/movement.dart';
import 'mission_stats.dart';
import 'player_sim.dart';

/// Where a fighter hides, and where they step out to shoot from.
class CoverSpot {
  const CoverSpot(this.cover, this.peek);

  final V2 cover, peek;
}

enum CoverState { hide, peek, aim, shoot }

/// A robber or an allied officer in the standoff: hides behind cover, steps out to a
/// peek spot, aims, fires a burst and ducks back. Fields of the web game's `makeChar`
/// that `updateRobber` and `updateCop` use.
class CoverFighter extends Character with TeamMember {
  CoverFighter(super.type, super.team, super.x, super.y, super.hp, {required this.spot, required this.t, super.anim});

  CoverSpot spot;
  CoverState state = CoverState.hide;

  /// Countdown for the current state.
  double t;
  int shots = 0;
  Character? target;
}

/// A car driving along one lane of the street between the two sides.
class TrafficCar {
  TrafficCar(this.key, this.lane, this.x, this.y, this.dir, this.base, this.len, this.wid) : speed = base;

  final String key;
  final int lane;
  double x;
  final double y;

  /// +1 drives east, -1 west.
  final int dir;

  /// Cruising speed, current speed, and seconds until it may honk again.
  final double base;
  double speed, horn = 0;

  /// Length and width in px.
  final double len, wid;

  /// Its body this step; blocks people and bullets. A wreck keeps the same box, as cover.
  Box rect = const Box(0, 0, 0, 0);

  /// Health and tyres (phase 2 "Destructible cars"): traffic weighs 1.
  final Hull hull = Hull(1);
}

/// The standoff street from assets/maps/standoff.json: the static obstacles plus the
/// road, lanes, parked cars, cover spots and the traffic list.
class StandoffLayout {
  StandoffLayout.fromJson(Map<String, dynamic> j)
    : map = MapData.fromJson(j),
      roadTop = _n((j['road'] as List)[0]),
      roadBottom = _n((j['road'] as List)[1]),
      lanes = [for (final l in j['lanes'] as List) (y: _n(l[0]), dir: (l[1] as num).toInt())],
      parked = [for (final p in j['parked'] as List) (key: p[0] as String, x: _n(p[1]), y: _n(p[2]), ang: _n(p[3]))],
      robberSpots = [for (final s in j['robberSpots'] as List) _spot(s as List)],
      copSpots = [for (final s in j['copSpots'] as List) _spot(s as List)],
      traffic = [
        for (final t in j['traffic'] as List)
          (key: t[0] as String, lane: (t[1] as num).toInt(), x: _n(t[2]), speed: _n(t[3])),
      ],
      carSizes = {
        for (final e in (j['carSizes'] as Map<String, dynamic>).entries) e.key: (w: _n(e.value[0]), h: _n(e.value[1])),
      };

  final MapData map;
  final double roadTop, roadBottom;
  final List<({double y, int dir})> lanes;
  final List<({String key, double x, double y, double ang})> parked;
  final List<CoverSpot> robberSpots, copSpots;
  final List<({String key, int lane, double x, double speed})> traffic;

  /// Car sprite sizes in px, unscaled.
  final Map<String, ({double w, double h})> carSizes;

  static double _n(Object? v) => (v as num).toDouble();
  static CoverSpot _spot(List s) => CoverSpot(V2(_n(s[0]), _n(s[1])), V2(_n(s[2]), _n(s[3])));
}

/// Scene 1, the standoff outside Grayhaven Savings: four robbers fire from cover by the
/// bank's front while you and two officers hold the car park across a live street.
/// Port of the web game's `newGame`, `updateRobber`, `updateCop`, `update`, `damage`
/// and `endGame`.
class StandoffSim extends PlayerSim with Fireteams {
  StandoffSim(this.layout, {super.difficulty, super.firearm, super.seed}) {
    player = Character('police', Team.cop, 640, 664, 100, anim: rng.next() * 3)..isPlayer = true;
    final rs = layout.robberSpots;
    for (var i = 0; i < rs.length; i++) {
      final r = CoverFighter(
        'robber',
        Team.robber,
        rs[i].cover.x,
        rs[i].cover.y,
        3,
        spot: rs[i],
        t: rand(1, 2.5) + i * 0.6,
        anim: rng.next() * 3,
      );
      armCriminal(r);
      robbers.add(r);
    }
    for (final s in layout.copSpots) {
      cops.add(
        CoverFighter('police', Team.cop, s.cover.x, s.cover.y, 10, spot: s, t: rand(2, 4), anim: rng.next() * 3),
      );
    }
    for (final d in layout.traffic) {
      final lane = layout.lanes[d.lane], size = layout.carSizes[d.key]!;
      cars.add(TrafficCar(d.key, d.lane, d.x, lane.y, lane.dir, d.speed, size.h * carScale, size.w * carScale));
    }
  }

  /// Loads the street from its decoded JSON (assets/maps/standoff.json).
  factory StandoffSim.fromJson(
    Map<String, dynamic> json, {
    Difficulty difficulty = Difficulty.mid,
    Firearm firearm = Firearm.pistol,
    int? seed,
  }) => StandoffSim(StandoffLayout.fromJson(json), difficulty: difficulty, firearm: firearm, seed: seed);

  /// Scale of car sprites, which sets their size on the road.
  static const double carScale = 0.9;

  final StandoffLayout layout;
  final List<CoverFighter> robbers = [];

  /// Allied officers behind the two police cars.
  final List<CoverFighter> cops = [];
  final List<TrafficCar> cars = [];

  /// Your bullets stopped by a passing car.
  int carBlocks = 0;

  /// The parked cars' bodies (the truck and the two police cars), by the box each fills.
  late final Map<Box, Hull> parkedHulls = {
    for (final c in layout.parked)
      for (final b in map.solids)
        if (c.x > b.x && c.x < b.x + b.w && c.y > b.y && c.y < b.y + b.h)
          b: Hull(
            c.key == 'car_armored'
                ? 1.5
                : c.key == 'car_police'
                ? 1.2
                : 1,
          ),
  };

  /// Traffic you have shot (bystander damage counts against you).
  final Set<TrafficCar> bystanders = {};

  /// Smoke and flame off damaged cars.
  final List<Smoke> smoke = [];

  /// Wrecked traffic, stopped in the road: cover and a wall for bullets and sight.
  Iterable<Box> get wrecks => [
    for (final c in cars)
      if (c.hull.wrecked) c.rect,
  ];

  MapData get map => layout.map;
  int get takenAlive => robbers.where((r) => r.out && !r.dead).length;
  int get killed => robbers.where((r) => r.dead).length;

  @override
  double get endDelay => 0.9;

  @override
  Iterable<Character> get suppressible => people;

  @override
  Iterable<Character> get criminals => robbers;

  @override
  String crewLine(Faction f) => f.are('dug in behind their truck');

  /// Everyone on foot, for traffic and bullets.
  Iterable<Character> get people sync* {
    yield player;
    yield* robbers;
    yield* cops;
  }

  /// Pushes [ch] out of the static obstacles and keeps them on the plaza. Port of `collideStatic`.
  void collide(Character ch) => collideBoxes(ch, map.solids, 14, 130, map.width - 14, map.height - 12);

  /// Nothing static in the way. Port of `clearShot`.
  bool clearShot(V2 a, V2 b) => coverClear(a, b, [...map.solids, ...wrecks]);

  /// The barriers, planters and parked cars on the plaza.
  @override
  Iterable<Box> get coverBoxes => [...map.furniture.where((f) => f.cover), ...wrecks];

  /// Out of cover and shootable: stepped out to aim or shoot, or the player north of the cars.
  bool exposed(Character ch) {
    if (ch.out) return false;
    if (ch is CoverFighter) return ch.state == CoverState.aim || ch.state == CoverState.shoot;
    // the player: crouched in cover is safe, leaning out of it is not; otherwise anywhere
    // north of the police cars
    if (!ch.isPlayer) return false;
    if (cover != null) return leaning;
    return ch.y < 640;
  }

  /// Damage from a bullet ([from] is who fired), a car or a baton. Port of `damage`.
  void damage(Character ch, double dmg, Character? from, {bool lethal = true}) {
    if (ch.out) return;
    ch
      ..hp -= dmg
      ..hitT = 0.18;
    if (ch.isPlayer) {
      ch.lastHit = time;
      sfx(Sfx.hit);
      notePain(from);
    }
    if (from != null && from.isPlayer) {
      hits++;
      markHit(ch, stun: !lethal);
    }
    if (ch is CoverFighter && ch.team == Team.robber && ch.state != CoverState.hide) {
      ch
        ..state = CoverState.hide
        ..aiming = false
        ..t = rand(1.2, 2.4);
    }
    if (ch.hp > 0) return;
    ch
      ..hp = 0
      ..out = true
      ..aiming = false
      ..moving = false;
    if (ch.team == Team.robber && lethal) {
      killPerson(ch);
      toast('Robber shot dead', 1.6);
    } else if (ch.team == Team.robber) {
      ch.ang = math.pi;
      sfx(Sfx.arrest);
      toast('Robber taken in alive', 1.6);
    } else if (!ch.isPlayer) {
      toast('Officer down: hold the line', 1.8);
      radioIn('Officer', Phrase.officerDown, 'Hold the line.');
      if (!_backupCalled && cops.where((c) => c.out).length >= 2) {
        _backupCalled = true;
        radioIn('Officer', Phrase.backup, 'Two of us are down.', true);
      }
    }
  }

  // ------------------------------------------------------------------ fireteams

  /// The crew behind the truck is one team; only the leader rule applies here (they hold
  /// their cover, so there are no orders).
  @override
  Iterable<(int, List<TeamMember>)> teamPools() => [(0, robbers)];

  @override
  int get teamCap => robbers.length;

  @override
  bool get teamOrders => false;

  @override
  bool teamFighting(TeamMember e) => !e.out && !e.surrendered;

  @override
  bool teamSees(TeamMember e, Character foe) => true;

  @override
  bool teamOpenLine(V2 e, V2 at) => true;

  @override
  bool teamFree(double x, double y) => true;

  @override
  List<V2> teamRoute(TeamMember e, V2 to) => const [];

  // ------------------------------------------------------------------ radio

  /// Seconds left of "Need backup" (officers fire faster), "Cover me" (they shoot your
  /// target) and "Hold position" (they stay down).
  double fastT = 0, focusT = 0, downT = 0;

  /// The robber the officers shoot at under "Cover me".
  CoverFighter? focus;

  /// "Hold fire": officers keep watch but do not shoot.
  bool holdFire = false;
  bool _backupCalled = false;

  @override
  String get radioPartner => 'Officer';

  @override
  String statusReport() {
    final firing = robbers.where((r) => !r.out).length, down = cops.where((c) => c.out).length;
    return '$firing robbers still firing, $takenAlive in custody, $down of ${cops.length} officers down.';
  }

  @override
  (String, String) hearRadio(Phrase p) {
    switch (p) {
      case Phrase.backup:
        fastT = Radio.standoffOrder;
        return ('Officer', 'Picking up the pace.');
      case Phrase.cover:
        // the robber nearest where you are aiming
        CoverFighter? best;
        var bd = 0.6;
        for (final r in robbers) {
          if (r.out) continue;
          final d = wrapAng(angTo(player.x, player.y, r.x, r.y) - player.ang).abs();
          if (d < bd) {
            bd = d;
            best = r;
          }
        }
        if (best == null) return ('Officer', 'Nobody where you are aiming.');
        focus = best;
        focusT = Radio.standoffOrder;
        return ('Officer', 'On your target.');
      case Phrase.hold:
        downT = Radio.standoffOrder;
        return ('Officer', 'Getting down.');
      case Phrase.holdFire:
        holdFire = true;
        return ('Officer', 'Holding fire. Watching them.');
      case Phrase.weaponsFree:
        holdFire = false;
        return ('Officer', 'Weapons free.');
      default:
        return super.hearRadio(p);
    }
  }

  @override
  void step(double dt) {
    time += dt;
    final p = player;
    for (final c in people) {
      c.tickTimers(dt);
    }
    if (!p.out) _stepPlayer(dt);
    stepTeams(dt);
    for (final r in robbers) {
      _robber(r, dt);
    }
    fastT = math.max(0, fastT - dt);
    focusT = math.max(0, focusT - dt);
    downT = math.max(0, downT - dt);
    for (final c in cops) {
      _cop(c, dt);
    }
    _traffic(dt);
    stepBullets(dt, _bullet);
    _burn(dt);
    stepEffects(dt);
    if (!over) {
      if (robbers.every((r) => r.out)) {
        _end(true);
      } else if (p.out) {
        _end(false);
      }
    }
    input.clearOneShots();
  }

  void _stepPlayer(double dt) {
    final p = player;
    handleWeaponInput(dt);
    if (steer(165, dt, collide) && p.cool <= 0) useWeapon(p);
    // restock from a police car's boot by standing at it for a second
    final atCar = layout.parked.any((c) => c.key == 'car_police' && p.distTo(V2(c.x, c.y)) < 75);
    if (standToResupply(atCar && ammo.reserve < ammo.maxReserve, dt)) {
      ammo.refill();
      toast('Restocked from the car boot', 1.4);
      sfx(Sfx.ping);
    }
    batonTick(p, robbers, (t) {
      t.stun = math.max(t.stun, 1.3);
      damage(t, t.maxhp / 2, null, lethal: false);
    }, dt);
    // cuff a stunned robber by reaching them
    for (final r in robbers) {
      if (!r.out && r.stun > 0 && r.distTo(p) < p.r + r.r + 6) {
        damage(r, r.hp, null, lethal: false);
        toast('Robber cuffed', 1.5);
      }
    }
    heal(p, dt, k: 1.2);
  }

  /// [r] throws down the gun and is taken alive on the spot.
  void _surrender(CoverFighter r) {
    r
      ..out = true
      ..aiming = false
      ..moving = false
      ..ang = angTo(r.x, r.y, player.x, player.y);
    sfx(Sfx.arrest);
    toast('Robber threw down the gun and surrendered', 1.8);
  }

  // ------------------------------------------------------------------ shout

  @override
  bool get canShout => true;

  /// Out in the open street a shout carries past the cars, so cover does not stop it.
  /// They are already fighting, so none is caught off guard.
  @override
  List<(Character, bool)> hearShout() => [
    for (final r in robbers)
      if (!r.out && r.stun <= 0 && r.distTo(player) < Shout.range) (r, true),
  ];

  @override
  void complied(Character e) => _surrender(e as CoverFighter);

  void _robber(CoverFighter r, double dt) {
    if (r.out) return;
    if (r.stun > 0) {
      r
        ..stun -= dt
        ..aiming = false
        ..moving = false;
      if (r.state == CoverState.shoot || r.state == CoverState.aim) {
        r
          ..state = CoverState.hide
          ..t = rand(1.5, 2.5);
      }
      return;
    }
    final peekers = robbers.where((o) => o != r && !o.out && o.state != CoverState.hide).length;
    // surrender: officers close enough with eyes on them (you flanking the cover counts most)
    final watchers = [
      for (final c in people)
        if (c.team == Team.cop && !c.out && c.distTo(r) < 380 && clearShot(c, r)) c,
    ];
    final allies = robbers.where((o) => o != r && !o.out).length;
    if (pressureTick(r, dt, watchers, allies)) {
      _surrender(r);
      return;
    }
    if (pinned(r)) {
      // rounds cracking past: duck back behind the car and stay there
      if (r.state != CoverState.hide) {
        r
          ..state = CoverState.hide
          ..aiming = false;
      }
      r.t = math.max(r.t, 0.6);
    }
    final maxPeek = coord ? 3 : 2;
    switch (r.state) {
      case CoverState.hide:
        r.aiming = false;
        moveToward(r, r.spot.cover.x, r.spot.cover.y, 120, dt, collide);
        if (!r.moving) r.ang = math.pi;
        r.t -= dt;
        if (r.t <= 0) {
          if (peekers < maxPeek) {
            r.state = CoverState.peek;
          } else {
            r.t = rand(0.6, 1.2);
          }
        } else if (coord &&
            peekers > 0 &&
            r.t < 1.2 &&
            robbers.any((o) => o != r && !o.out && o.state == CoverState.peek)) {
          // on Hard they pop up together for a volley
          r.t = 0;
        }
      case CoverState.peek:
        if (moveToward(r, r.spot.peek.x, r.spot.peek.y, 130, dt, collide)) {
          final vis = [
            for (final c in people)
              if (c.team == Team.cop && !c.out && clearShot(r, c)) c,
          ];
          r
            ..target = vis.isNotEmpty ? vis[(rng.next() * vis.length).floor()] : player
            ..state = CoverState.aim
            ..t = crimAim(r, 0.8);
        }
      case CoverState.aim:
        final tg = r.target!;
        r
          ..aiming = true
          ..moving = false
          ..ang = angTo(r.x, r.y, tg.x, tg.y)
          ..t -= dt;
        if (r.t <= 0) {
          r
            ..state = CoverState.shoot
            ..shots = crimBurst(r)
            ..t = 0;
        }
      case CoverState.shoot:
        if (r.target!.out) r.target = player;
        final tg = r.target!;
        r
          ..ang = angTo(r.x, r.y, tg.x, tg.y)
          ..t -= dt;
        if (r.t <= 0 && r.shots > 0) {
          crimFire(r, r.ang, -0.02);
          r
            ..shots -= 1
            ..t = r.gun!.cycle;
        }
        if (r.shots == 0 && r.t <= 0) {
          r
            ..state = CoverState.hide
            ..aiming = false
            ..t = rand(1.6, 3.4) * crimReact;
          if (rng.next() < 0.3) {
            // swap spot with a free one
            final free = [
              for (final s in layout.robberSpots)
                if (!robbers.any((o) => o.spot == s && !o.out)) s,
            ];
            if (free.isNotEmpty) r.spot = free[(rng.next() * free.length).floor()];
          }
        }
    }
  }

  void _cop(CoverFighter c, double dt) {
    if (c.out) return;
    final hasTargets = robbers.any((r) => exposed(r) && clearShot(c.spot.peek, r));
    switch (c.state) {
      case CoverState.hide:
        c.aiming = false;
        moveToward(c, c.spot.cover.x, c.spot.cover.y, 110, dt, collide);
        if (!c.moving) c.ang = 0;
        c.t -= fastT > 0 ? dt * 2 : dt;
        if (downT > 0) {
          c.t = math.max(c.t, 0.3); // "Hold position": stay down
        } else if (c.t <= 0 && hasTargets) {
          c.state = CoverState.peek;
        } else if (c.t <= 0) {
          c.t = rand(0.4, 0.8);
        }
      case CoverState.peek:
        if (moveToward(c, c.spot.peek.x, c.spot.peek.y, 120, dt, collide)) {
          final vis = [
            for (final r in robbers)
              if (!r.out && clearShot(c, r)) r,
          ];
          if (vis.isEmpty) {
            c
              ..state = CoverState.hide
              ..t = rand(1, 2);
            break;
          }
          final f = focus;
          c
            ..target = focusT > 0 && f != null && !f.out && vis.contains(f) ? f : vis[(rng.next() * vis.length).floor()]
            ..state = CoverState.shoot
            ..shots = 2
            ..t = 0.4;
        }
      case CoverState.aim:
        break; // officers go straight from peeking to shooting
      case CoverState.shoot:
        c
          ..aiming = true
          ..moving = false;
        final tg = c.target!;
        if (tg.out) {
          c
            ..state = CoverState.hide
            ..t = rand(1.5, 3);
          break;
        }
        c
          ..ang = angTo(c.x, c.y, tg.x, tg.y)
          ..t -= dt;
        if (holdFire) {
          // keep eyes on them (it still counts toward their giving up), then duck back
          if (c.t <= -2.5) {
            c
              ..state = CoverState.hide
              ..aiming = false
              ..t = rand(1, 2);
          }
          break;
        }
        if (c.t <= 0 && c.shots > 0) {
          fire(c, c.ang, exposed(tg) ? 0.12 : 0.2, 1);
          c
            ..shots -= 1
            ..t = fastT > 0 ? 0.22 : 0.45;
        }
        if (c.shots == 0 && c.t <= 0) {
          c
            ..state = CoverState.hide
            ..aiming = false
            ..t = rand(2.2, 4.2);
        }
    }
  }

  /// Cars slow for anyone in the road and for the car ahead, honk when stopped, wrap
  /// around at the edges, and shove people aside (hurting you if moving fast).
  void _traffic(double dt) {
    final w = map.width;
    for (final car in cars) {
      final front = car.x + car.dir * car.len / 2;
      var blocked = false;
      for (final ch in people) {
        if ((ch.y - car.y).abs() < car.wid / 2 + 16) {
          final ahead = (ch.x - front) * car.dir;
          if (ahead > -10 && ahead < 70) blocked = true;
        }
      }
      for (final o in cars) {
        if (o != car && o.lane == car.lane) {
          final gap = (o.x - car.x) * car.dir - (o.len + car.len) / 2;
          if (gap > -5 && gap < 26) blocked = true;
        }
      }
      if (car.hull.wrecked) {
        // stopped for good, in the same box
        car.speed = 0;
        for (final ch in people) {
          if (circleRectPush(ch, ch.r, car.rect)) collide(ch);
        }
        continue;
      }
      final target = blocked ? 0.0 : car.base * car.hull.pace;
      car.speed += (target - car.speed).clamp(-420 * dt, 160 * dt);
      if (blocked && car.speed < 5 && car.horn <= 0) {
        car.horn = rand(2.5, 4);
        sfx(Sfx.ping);
      }
      car
        ..horn -= dt
        ..x += car.dir * car.speed * dt;
      if (car.dir > 0 && car.x - car.len / 2 > w + 30) car.x = -car.len / 2 - rand(30, 160);
      if (car.dir < 0 && car.x + car.len / 2 < -30) car.x = w + car.len / 2 + rand(30, 160);
      car.rect = Box(car.x - car.len / 2, car.y - car.wid / 2, car.len, car.wid);
      for (final ch in people) {
        if (circleRectPush(ch, ch.r, car.rect)) {
          if (car.speed > 40 && ch.isPlayer && ch.hitT <= 0) damage(ch, 12, null);
          collide(ch);
        }
      }
    }
  }

  /// A round hit a passing car: damage by the gun, and a tyre near either end, a third
  /// of the time. Your rounds count against you.
  void _shootCar(TrafficCar c, Bullet b) {
    final dmg = CarDamage.ofRound(b);
    if (dmg <= 0) return;
    final mine = b.owner.isPlayer;
    if (mine && bystanders.add(c) && bystanders.length == 1) toast('Civilian car hit: watch your fire', 1.6);
    if (c.hull.hit(dmg, player: mine)) _wrecked(c);
    if ((b.x - c.x).abs() > c.len / 2 * (1 - CarDamage.tyreZone) && rng.next() < CarDamage.tyreChance) {
      c.hull.blowTyre((b.y - c.y) * c.dir);
    }
  }

  void _wrecked(TrafficCar c) {
    c.speed = 0;
    spark(c.x, c.y, color: SparkColors.car, n: 12);
    sfx(Sfx.crash);
  }

  /// Burning cars burn out; smoke and flame rise off damaged ones.
  void _burn(double dt) {
    for (final c in cars) {
      if (c.hull.tick(dt)) _wrecked(c);
      _smokeOff(c.hull, c.x + c.dir * c.len * 0.3, c.y);
    }
    for (final e in parkedHulls.entries) {
      e.value.tick(dt);
      _smokeOff(e.value, e.key.x + e.key.w / 2, e.key.y + e.key.h / 2);
    }
    for (final p in smoke) {
      p
        ..t -= dt
        ..r += 16 * dt
        ..y -= 6 * dt;
    }
    smoke.removeWhere((p) => p.t <= 0);
  }

  void _smokeOff(Hull h, double x, double y) {
    switch (h.stage) {
      case CarStage.smoking:
        if (rng.next() < 0.15) smoke.add(Smoke(x + rand(-6, 6), y + rand(-6, 6), 5, 1.2));
      case CarStage.burning:
        if (rng.next() < 0.5) smoke.add(Smoke(x + rand(-10, 10), y + rand(-10, 10), 4, 0.45, fire: true));
        if (rng.next() < 0.3) smoke.add(Smoke(x + rand(-8, 8), y + rand(-8, 8), 7, 1.6, dark: true));
      case CarStage.wreck:
        if (rng.next() < 0.12) smoke.add(Smoke(x + rand(-12, 12), y + rand(-12, 12), 6, 1.8, dark: true));
      case CarStage.fine || CarStage.dented:
        break;
    }
  }

  /// One bullet sub-step: off the map, into cover, into a passing car, or into someone.
  bool _bullet(Bullet b) {
    if (b.x < -20 || b.x > map.width + 20 || b.y < -20 || b.y > map.height + 20) return true;
    for (final s in map.solids) {
      if (pointInRect(b.x, b.y, s) && stopsBullet(b, s)) {
        final hull = parkedHulls[s];
        if (hull != null) {
          spark(b.x, b.y, color: SparkColors.car);
          hull.hit(CarDamage.ofRound(b));
        } else {
          spark(b.x, b.y);
        }
        return true;
      }
    }
    for (final c in cars) {
      if (pointInRect(b.x, b.y, c.rect)) {
        if (c.hull.wrecked && !stopsBullet(b, c.rect)) continue;
        spark(b.x, b.y, color: SparkColors.car);
        if (b.team == Team.cop && b.owner.isPlayer) carBlocks++;
        _shootCar(c, b);
        return true;
      }
    }
    for (final ch in people) {
      if (ch.team == b.team || ch.out) continue;
      final dx = ch.x - b.x, dy = ch.y - b.y;
      if (dx * dx + dy * dy >= (ch.r + 1) * (ch.r + 1)) continue;
      if (b.kind == ShotKind.taser) {
        ch
          ..stun = 3
          ..hitT = 0.18;
        hits++;
        markHit(ch, stun: true);
        spark(b.x, b.y, color: SparkColors.taser, n: 8);
        sfx(Sfx.zap);
        toast('Tased! Run over and cuff them', 1.5);
      } else {
        damage(ch, gunHit(ch, b.dmg), b.owner);
        spark(b.x, b.y, color: SparkColors.hit, n: 5);
      }
      return true;
    }
    return false;
  }

  void _end(bool win) {
    over = true;
    final n = robbers.length, dead = killed;
    result = MissionStats(
      result: win ? MissionResult.win : MissionResult.down,
      time: time,
      takenAlive: takenAlive,
      killed: dead,
      shots: shots,
      hits: hits,
      eyebrow: win ? 'STANDOFF OVER' : 'OFFICER DOWN',
      title: !win
          ? 'You were taken out'
          : dead > 0
          ? 'Standoff over: ${n - dead} taken alive, $dead dead. The rest of the crew is fleeing!'
          : 'All robbers in custody. The rest of the crew is fleeing!',
      rows: [
        ('Time', '${time.floor()}s'),
        ('Taken alive', '$takenAlive / $n'),
        ('Killed', '$dead'),
        ('Accuracy', '${MissionStats.accuracyOf(shots, hits)}%'),
        ('Shots blocked by cars', '$carBlocks'),
        ('Bystander cars hit', '${bystanders.length}'),
        if (faction != Faction.none) ('Crew', faction.label),
      ],
    );
  }
}
