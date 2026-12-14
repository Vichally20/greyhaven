import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/shout.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/missions/subway.dart';

/// Shout button (phase 1 of the Future features plan): "Police! Drop it!" gives armed
/// criminals who hear it one chance to give up; shooting someone who has given up is
/// unauthorized force.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), raidJson = map('raid'), standoffJson = map('standoff');

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// One step with the shout pressed.
  void shoutOnce(PlayerSim sim) {
    sim.input.shout = true;
    run(sim, 1 / 60);
  }

  /// Puts the player [d] px from [e], at a free spot they can see [e] from.
  void standBy(PlayerSim sim, Character e, double d, bool Function(V2 a, V2 b) sees) {
    for (var k = 0; k < 32; k++) {
      final a = k / 32 * math.pi * 2;
      final spot = V2(e.x + dirX(a) * d, e.y + dirY(a) * d);
      if (!sees(spot, e)) continue;
      sim.player
        ..x = spot.x
        ..y = spot.y;
      return;
    }
    fail('no spot with a view of the target');
  }

  group('shoutChance', () {
    Character crook({double lust = 0, double wavering = 0}) => Character('robber', Team.robber, 0, 0, 100)
      ..bloodlust = lust
      ..wavering = wavering;

    test('fighters never comply; calm ones often do', () {
      expect(shoutChance(crook(lust: bloodlustFighter), aware: false), 0);
      expect(shoutChance(crook(lust: 0.95, wavering: 1), aware: false), 0);
      expect(shoutChance(crook(), aware: true), closeTo(Shout.base, 1e-9));
    });

    test('caught off guard, or wavering, makes it likelier; never above the cap', () {
      final aware = shoutChance(crook(lust: 0.3), aware: true);
      final unaware = shoutChance(crook(lust: 0.3), aware: false);
      final wavering = shoutChance(crook(lust: 0.3, wavering: 0.2), aware: true);
      expect(unaware, greaterThan(aware));
      expect(wavering, closeTo(aware + 0.2, 1e-9));
      expect(shoutChance(crook(wavering: 5), aware: false), Shout.maxChance);
    });
  });

  group('bank', () {
    BankSim bank(int seed) => BankSim.fromJson(bankJson, seed: seed);

    test('a calm robber caught off guard usually puts their hands up; a fighter never does', () {
      var gave = 0;
      for (var seed = 1; seed <= 20; seed++) {
        final sim = bank(seed);
        final r = sim.robbers.first..bloodlust = 0;
        standBy(sim, r, 200, sim.sees);
        shoutOnce(sim);
        if (r.surrendered) gave++;
      }
      // 0.4 + 0.3 = 0.7 per try
      expect(gave, inInclusiveRange(9, 19));

      for (var seed = 1; seed <= 10; seed++) {
        final sim = bank(seed);
        final r = sim.robbers.first..bloodlust = 0.9;
        standBy(sim, r, 200, sim.sees);
        expect(r.alert, isFalse);
        shoutOnce(sim);
        expect(r.surrendered, isFalse);
        expect(r.alert, isTrue, reason: 'refusing means they have seen you');
      }
    });

    test('out of earshot or out of sight, nobody hears', () {
      final sim = bank(3);
      final r = sim.robbers.first..bloodlust = 0;
      standBy(sim, r, Shout.range + 40, (a, b) => true);
      expect(sim.hearShout().map((h) => h.$1), isNot(contains(r)));
      standBy(sim, r, 200, sim.sees);
      expect(sim.hearShout().map((h) => h.$1), contains(r));
    });

    test('a shout cools down for 4 s', () {
      final sim = bank(2);
      shoutOnce(sim);
      shoutOnce(sim);
      expect(sim.shouts, 1);
      expect(sim.shoutT, greaterThan(0));
      run(sim, Shout.cooldown);
      shoutOnce(sim);
      expect(sim.shouts, 2);
    });

    test('shooting a robber with their hands up is unauthorized force; the taser is not', () {
      final sim = bank(5);
      final p = sim.player;
      final r = sim.robbers.first;
      standBy(sim, r, 110, sim.shotClear);
      sim.giveUp(r, 'test');
      void fireAt() {
        final a = angTo(p.x, p.y, r.x, r.y);
        sim.input
          ..aimX = dirX(a)
          ..aimY = dirY(a)
          ..aimM = 1
          ..touchUsed = true;
      }

      // the taser's darts pass over someone already giving up
      p.weapon = Weapon.taser;
      run(sim, 0.8, fireAt);
      expect(sim.unauthorized, 0);
      expect(r.hp, r.maxhp);

      p.weapon = Weapon.gun;
      run(sim, 1.5, fireAt);
      expect(sim.unauthorized, 1, reason: 'counted once per person, however many rounds');
      expect(r.hp < r.maxhp || r.dead, isTrue);
    });
  });

  group('raid', () {
    test('suspects who hear a shout may give up; one with hands up stops your rounds', () {
      var gave = 0;
      for (var seed = 1; seed <= 12; seed++) {
        final sim = RaidSim.raid(raidJson, seed: seed);
        final e = sim.floor.people.first..bloodlust = 0;
        standBy(sim, e, 160, sim.sees);
        shoutOnce(sim);
        if (e.surrendered) gave++;
      }
      expect(gave, inInclusiveRange(4, 12));

      final sim = RaidSim.raid(raidJson, seed: 2);
      final e = sim.floor.people.first;
      standBy(sim, e, 110, sim.shotClear);
      sim.giveUp(e);
      final p = sim.player;
      run(sim, 1.5, () {
        final a = angTo(p.x, p.y, e.x, e.y);
        sim.input
          ..aimX = dirX(a)
          ..aimY = dirY(a)
          ..aimM = 1
          ..touchUsed = true;
      });
      expect(sim.unauthorized, 1);
    });
  });

  group('standoff', () {
    test('robbers in range may throw down their guns; out of range they do not hear', () {
      final sim = StandoffSim.fromJson(standoffJson, seed: 4);
      for (final r in sim.robbers) {
        r
          ..bloodlust = 0
          ..wavering = 1; // chance at the cap
      }
      final r = sim.robbers.first;
      sim.player
        ..x = r.x + 300
        ..y = r.y;
      final heard = sim.hearShout().map((h) => h.$1).toList();
      expect(heard, contains(r));
      expect(heard.every((e) => e.distTo(sim.player) < Shout.range), isTrue);
      sim.shout();
      final out = heard.where((e) => e.out).length;
      expect(out, greaterThan(0));
      expect(sim.takenAlive, out);
    });
  });

  test('no shout in the subway, or from the chase car', () {
    final sub = SubwaySim.fromJson(map('subway'), seed: 2)..hideBulletin();
    shoutOnce(sub);
    expect(sub.shouts, 0);
    final chase = ChaseSim.fromJson(map('chase'), seed: 4);
    expect(chase.inCar, isTrue);
    shoutOnce(chase);
    expect(chase.shouts, 0);
  });
}
