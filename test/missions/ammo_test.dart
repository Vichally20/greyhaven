import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/ammo.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';

/// Ammo and reloads (phase 1 of the Future features plan): magazines, reload times,
/// running dry, and the three ways to restock.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// Holds the aim stick all the way north: firing, at the bank front.
  void holdFire(PlayerSim sim) => sim.input
    ..aimX = 0
    ..aimY = -1
    ..aimM = 1
    ..touchUsed = true;

  void letGo(PlayerSim sim) => sim.input.aimM = 0;

  group('the magazine', () {
    test('every gun starts full with three spare magazines', () {
      for (final g in Firearm.values) {
        final a = Ammo(g);
        expect(a.mag, g.mag);
        expect(a.reserve, g.mag * 3);
      }
      expect(Firearm.values.map((g) => g.mag), [15, 30, 30, 20, 5]);
    });

    test('a reload from empty takes longer than one with a round left, and loses no rounds', () {
      final a = Ammo(Firearm.pistol)..mag = 0;
      expect(a.start(), isTrue);
      expect(a.reloadLen, 1.9);
      expect(a.tick(1.0), isFalse);
      expect(a.progress, closeTo(1 / 1.9, 1e-9));
      expect(a.tick(0.9), isTrue);
      expect((a.mag, a.reserve), (15, 30));

      a.mag = 6;
      expect(a.start(), isTrue);
      expect(a.reloadLen, 1.4);
      a.tick(1.4);
      expect((a.mag, a.reserve), (15, 21)); // only the 9 rounds used came out of the spares
    });

    test('nothing to reload: a full magazine, no spares, or a reload already going', () {
      final a = Ammo(Firearm.carbine);
      expect(a.start(), isFalse);
      a
        ..mag = 3
        ..reserve = 0;
      expect(a.start(), isFalse);
      a.reserve = 10;
      expect(a.start(), isTrue);
      expect(a.start(), isFalse);
    });

    test('the last spares fill the magazine as far as they go', () {
      final a = Ammo(Firearm.battle)
        ..mag = 0
        ..reserve = 7;
      a
        ..start()
        ..tick(5);
      expect((a.mag, a.reserve), (7, 0));
      expect(a.dry, isFalse);
    });

    test('restocking tops up the spares and never past three magazines', () {
      final a = Ammo(Firearm.assault)..reserve = 0;
      expect(a.addMag(), 30);
      expect(a.reserve, 30);
      expect(a.refill(), 60);
      expect(a.reserve, 90);
      expect(a.addMag(), 0);
    });
  });

  group('in a mission', () {
    StandoffSim standoff([Firearm f = Firearm.pistol]) => StandoffSim.fromJson(map('standoff'), firearm: f, seed: 7);

    test('holding the trigger fires one magazine, reloads by itself, then fires again', () {
      final sim = standoff();
      var mostShots = 0;
      run(sim, 15 * 0.22 + 0.2, () => holdFire(sim));
      expect(sim.shots, 15);
      expect(sim.ammo.mag, 0);
      // the next pull starts the 1.9 s reload; no shots while it runs
      run(sim, 1.5, () => holdFire(sim));
      expect(sim.ammo.reloading, isTrue);
      expect(sim.shots, 15);
      run(sim, 0.6, () {
        holdFire(sim);
        mostShots = sim.shots;
      });
      expect(sim.ammo.reloading, isFalse);
      expect(sim.ammo.reserve, 30);
      expect(mostShots, greaterThan(15));
    });

    test('R reloads early and keeps the rounds left; switching weapons cancels it', () {
      final sim = standoff();
      run(sim, 5 * 0.22 - 0.05, () => holdFire(sim));
      letGo(sim);
      expect(sim.ammo.mag, 10);
      sim.input.reload = true;
      run(sim, 0.5);
      expect(sim.ammo.reloading, isTrue);
      expect(sim.ammo.reloadLen, 1.4);
      sim.input.selectWeapon = Weapon.taser;
      run(sim, 2);
      expect(sim.ammo.reloading, isFalse);
      expect((sim.ammo.mag, sim.ammo.reserve), (10, 45));

      sim.input.selectWeapon = Weapon.gun;
      run(sim, 0.3);
      sim.input.reload = true;
      run(sim, 1.5);
      expect((sim.ammo.mag, sim.ammo.reserve), (15, 40));
    });

    test('out of rounds, the gun clicks and says to switch; the taser still works', () {
      final sim = standoff();
      sim.ammo
        ..mag = 0
        ..reserve = 0;
      run(sim, 1, () => holdFire(sim));
      expect(sim.shots, 0);
      expect(sim.bullets, isEmpty);
      expect(sim.msg?.text, 'Out of ammo. Switch to the taser or baton');
      sim.input.selectWeapon = Weapon.taser;
      run(sim, 0.5, () => holdFire(sim));
      expect(sim.shots, 1);
    });

    test('the standoff: a second at a police car boot restocks the spares', () {
      final sim = standoff();
      sim.ammo.reserve = 0;
      sim.player
        ..x = 430
        ..y = 650;
      run(sim, 0.9);
      expect(sim.ammo.reserve, 0);
      run(sim, 0.2);
      expect(sim.ammo.reserve, 45);
      expect(sim.msg?.text, 'Restocked from the car boot');
    });

    test('the chase: getting back in the car restocks the spares', () {
      final sim = ChaseSim.fromJson(map('chase'), seed: 4);
      sim.pcar.vx = sim.pcar.vy = 0; // the chase opens at speed; you can only get out when stopped
      sim.input.toggleCar = true;
      run(sim, 0.1);
      expect(sim.inCar, isFalse);
      sim.ammo.reserve = 3;
      sim.input.toggleCar = true;
      run(sim, 0.1);
      expect(sim.inCar, isTrue);
      expect(sim.ammo.reserve, 45);
    });

    test('the raid: each squad mate hands over one magazine per floor', () {
      final sim = RaidSim.raid(map('raid'), seed: 3);
      sim.ammo.reserve = 0;
      run(sim, 1.1);
      expect(sim.ammo.reserve, 15);
      expect(sim.msg?.text, endsWith(': Here, take a mag'));
      run(sim, 6);
      expect(sim.ammo.reserve, 45); // three squad mates, one each
      sim.ammo.reserve = 0;
      run(sim, 3);
      expect(sim.ammo.reserve, 0); // nobody gives twice on the same floor
    });
  });
}
