import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/combat_sim.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/entities/shots.dart';
import 'package:grayhaven/sim/events.dart';

/// A bare mission for exercising the shared combat rules.
class TestSim extends CombatSim {
  TestSim({super.difficulty, super.firearm}) : super(seed: 42);

  @override
  void step(double dt) => time += dt;
}

Character player() => Character('police', Team.cop, 500, 500, 100)..isPlayer = true;

Character robber({double hp = 3, double bloodlust = 0}) =>
    Character('robber', Team.robber, 500, 500, hp)..bloodlust = bloodlust;

void main() {
  group('surrender pressure matches the web game', () {
    // [hp, maxhp, bloodlust, officers, allies, expected], values from the web game's pressureTick
    final cases = <(double, double, double, List<V2>, int, double)>[
      (3, 3, 0.2, [V2(600, 500)], 0, 0.27999999999999997),
      (3, 3, 0.2, [V2(600, 500), V2(400, 500)], 1, 0.5599999999999999),
      (1, 3, 0.5, [V2(560, 500), V2(500, 700), V2(300, 300)], 0, 0.725),
      (3, 3, 0, [V2(700, 500), V2(720, 520)], 2, 0),
      (3, 3, 0.79, [V2(520, 500), V2(480, 500)], 0, 0.2415),
      (2, 4, 0.1, [V2(600, 600)], 3, 0.27),
    ];
    for (final (hp, maxhp, lust, cops, allies, expected) in cases) {
      test('hp $hp/$maxhp, bloodlust $lust, ${cops.length} officers, $allies allies', () {
        final e = robber(hp: maxhp, bloodlust: lust)..hp = hp;
        expect(surrenderPressure(e, cops, allies), closeTo(expected, 1e-12));
      });
    }

    test('pressureTick ignores officers past 380 px and sets wavering', () {
      final sim = TestSim();
      final e = robber(hp: 4, bloodlust: 0.1)..hp = 2;
      sim.pressureTick(e, 0.016, [V2(900, 500), V2(600, 600)], 3);
      expect(e.wavering, closeTo(0.27, 1e-12));
      expect(e.pressT, 0.5); // next check in half a second
    });

    test('fighters (bloodlust 0.8+) never surrender', () {
      final sim = TestSim();
      final e = robber(bloodlust: 0.9);
      for (var i = 0; i < 200; i++) {
        expect(sim.pressureTick(e, 0.5, [V2(520, 500), V2(480, 500)], 0), isFalse);
      }
      expect(e.wavering, 0);
    });
  });

  test('stun give-up chance matches the web game (Mid)', () {
    final sim = TestSim();
    final got = [for (final b in [0.0, 0.3, 0.79, 0.8]) sim.stunGiveUpChance(robber(bloodlust: b))];
    final want = [0.65, 0.533, 0.34190000000000004, 0.0];
    for (var i = 0; i < 4; i++) {
      expect(got[i], closeTo(want[i], 1e-12));
    }
  });

  group('player weapons', () {
    test('sniper: scaled bullet speed and range, 1.35 s bolt, extra crash sound', () {
      final sim = TestSim(firearm: Firearm.sniper);
      final p = player()..ang = math.pi / 2; // facing east
      sim.useWeapon(p);
      final b = sim.bullets.single;
      expect(math.sqrt(b.vx * b.vx + b.vy * b.vy), closeTo(2400, 1e-6));
      expect(b.life, closeTo(2600 / 2400, 1e-12));
      expect(b.x, closeTo(524, 1e-9)); // muzzle 24 px ahead
      expect(b.gun, Firearm.sniper);
      expect(p.cool, 1.35);
      expect(p.fireT, 0.12);
      expect(sim.sounds, [Sfx.shot, Sfx.crash]);
      expect(sim.shots, 1);
    });

    test('bloom decays 0.2 per second, faster than any gun adds it', () {
      // As in the web game, bloom never accumulates: at the assault rifle's fastest rate,
      // 0.075 s x 0.2 = 0.015 decays between shots. Phase 1 keeps only 30% of each gun's
      // bloom (0.012 -> 0.0036), since recoil now follows a pattern.
      final sim = TestSim(firearm: Firearm.assault);
      final p = player();
      sim.useWeapon(p);
      expect(p.bloom, closeTo(0.0036, 1e-12));
      for (var i = 0; i < 20; i++) {
        sim.time += Firearm.assault.cool;
        sim.useWeapon(p);
      }
      expect(p.bloom, closeTo(0.0036, 1e-12));
      // a test-only shorter gap shows the decay itself
      p.bloom = 0.05;
      sim.time += 0.1;
      sim.useWeapon(p);
      expect(p.bloom, closeTo(0.05 - 0.02 + 0.0036, 1e-12));
    });

    test('taser fires a slow dart that reaches 320 px', () {
      final sim = TestSim();
      final p = player()..weapon = Weapon.taser;
      sim.useWeapon(p);
      final b = sim.bullets.single;
      expect(b.kind, ShotKind.taser);
      expect(b.dmg, 0);
      expect(b.life * 720, closeTo(320, 1e-9));
      expect(p.cool, 1.1);
      expect(sim.sounds, [Sfx.zap]);
    });

    test('baton lands once, halfway through the swing, only in front and close', () {
      final sim = TestSim();
      final p = player()..weapon = Weapon.baton; // facing north
      final inFront = robber()..set(500, 460);
      final behind = robber()..set(500, 540);
      final far = robber()..set(500, 400);
      sim.useWeapon(p);
      expect(p.swingT, 0.26);
      final hit = <Character>[];
      void tick() => sim.batonTick(p, [inFront, behind, far], hit.add, 1 / 60);
      for (var i = 0; i < 7; i++) {
        tick(); // 0.26 - 7/60 = 0.143 s left: still winding up
      }
      expect(hit, isEmpty);
      tick();
      expect(hit, [inFront]);
      for (var i = 0; i < 20; i++) {
        tick();
      }
      expect(hit, [inFront]); // one landing per swing
      expect(sim.hits, 1);
    });

    test('switching weapons announces it and briefly blocks firing', () {
      final sim = TestSim(firearm: Firearm.carbine);
      final p = player();
      sim.setWeapon(p, Weapon.gun);
      expect(p.cool, 0.2);
      expect(sim.msg?.text, startsWith('Carbine: '));
      expect(Weapon.baton.next, Weapon.gun);
    });
  });

  group('criminals', () {
    test('armCriminal: Hard bloodlust 0.3 to 1, rifles become gunmen', () {
      final sim = TestSim(difficulty: Difficulty.hard);
      var rifles = 0;
      for (var i = 0; i < 400; i++) {
        final e = sim.armCriminal(robber());
        expect(e.bloodlust, inInclusiveRange(0.3, 1));
        expect(e.type, e.gun == CrimGun.rifle ? 'gunman' : 'robber');
        if (e.gun == CrimGun.rifle) rifles++;
      }
      expect(rifles / 400, closeTo(0.55, 0.08));
    });

    test('crimFire scales spread and damage by difficulty', () {
      final sim = TestSim(difficulty: Difficulty.easy);
      final e = robber()..gun = CrimGun.rifle;
      final b = sim.crimFire(e, 0)!;
      expect(b.dmg, closeTo(8 * 0.6, 1e-12));
      expect(b.team, Team.robber);
      expect(sim.sounds, [Sfx.eshot]);
      expect(sim.shots, 0); // only the player's shots count
    });

    test('killPerson leaves a body with one of two poses', () {
      final sim = TestSim();
      final e = robber()..path = [V2(1, 1)];
      sim.killPerson(e);
      expect(e.dead && e.out, isTrue);
      expect(e.path, isNull);
      expect(e.deadKey, anyOf('robber/dead', 'robber/dead_2'));
    });
  });

  test('stepBullets moves in 4 sub-steps and drops stopped and expired bullets', () {
    final sim = TestSim();
    final p = player()..ang = math.pi / 2;
    sim.fire(p, math.pi / 2, 0, 1); // east at 950 px/s from x = 524
    sim.fire(p, -math.pi / 2, 0, 1); // west
    final seen = <double>[];
    sim.stepBullets(0.04, (b) {
      if (b.vx > 0) seen.add(b.x);
      return b.vx < 0 && b.x < 520; // the westbound one hits a wall straight away
    });
    expect(seen.length, 4);
    expect(seen.last, closeTo(524 + 950 * 0.04, 1e-9));
    expect(sim.bullets.length, 1);
    for (var i = 0; i < 40; i++) {
      sim.stepBullets(0.04, (_) => false);
    }
    expect(sim.bullets, isEmpty); // 1.4 s life ran out
  });

  test('stepEffects fades sparks and the message line', () {
    final sim = TestSim();
    sim.spark(10, 10, n: 8);
    sim.toast('Robber cuffed', 1.5);
    expect(sim.fx.length, 8);
    for (var i = 0; i < 30; i++) {
      sim.stepEffects(1 / 60);
    }
    expect(sim.fx, isEmpty); // sparks last at most 0.35 s
    expect(sim.msg, isNotNull);
    for (var i = 0; i < 70; i++) {
      sim.stepEffects(1 / 60);
    }
    expect(sim.msg, isNull);
  });

  test('healing waits 3 s after a hit; the raid heals at 0.85x', () {
    final sim = TestSim(difficulty: Difficulty.easy);
    final p = player()..hp = 50;
    sim.time = 2;
    p.lastHit = 0;
    sim.heal(p, 1);
    expect(p.hp, 50);
    sim.time = 4;
    sim.heal(p, 1, k: 0.85);
    expect(p.hp, closeTo(50 + 9 * 0.85, 1e-12));
  });

  test('tacticalSpot flank picks a free spot that sees the target, away from its aim', () {
    final sim = TestSim(difficulty: Difficulty.hard);
    final e = robber()..set(500, 300);
    final cop = player()..ang = 0; // at (500, 500) aiming north, straight at e
    final spot = sim.tacticalSpot(e, cop, [V2(500, 300)], (x, y) => x > 0 && y > 0, (x, y, t) => true, TacticMode.flank);
    expect(spot, isNotNull);
    final d = spot!.distTo(cop);
    expect(d, inInclusiveRange(170, 290));
    expect(spot.y, greaterThan(300)); // not the side the officer is already watching
  });

  test('difficulty and firearm saves read back, with safe defaults', () {
    expect(Difficulty.fromSave('hard'), Difficulty.hard);
    expect(Difficulty.fromSave(null), Difficulty.mid);
    expect(Firearm.fromSave('battle'), Firearm.battle);
    expect(Firearm.fromSave('bazooka'), Firearm.pistol);
    expect([for (final d in Difficulty.values) d.bleedOut], [60, 40, 25]);
  });
}
