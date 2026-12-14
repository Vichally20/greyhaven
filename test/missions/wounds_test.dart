import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/wounds.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/world/movement.dart';

/// Wounds and armour (phase 2 of the Future features plan): gun hits land in the legs, arms
/// or body; leg wounds slow, arm wounds spoil the aim and reloads; plates take most of a
/// body hit until they break; bandages clear wounds.
void main() {
  final bankJson = jsonDecode(File('assets/maps/bank.json').readAsStringSync()) as Map<String, dynamic>;
  final chaseJson = jsonDecode(File('assets/maps/chase.json').readAsStringSync()) as Map<String, dynamic>;

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// The bank lobby with the robbers out cold, so only the test acts.
  BankSim lobby({int seed = 1}) {
    final sim = BankSim.fromJson(bankJson, seed: seed);
    for (final r in sim.robbers) {
      r.stun = 999;
    }
    sim.player
      ..x = 1000
      ..y = 900;
    return sim;
  }

  test('hits land in the legs, arms or body at the set shares, and wound once', () {
    final sim = lobby();
    var legs = 0, arms = 0;
    for (var i = 0; i < 4000; i++) {
      final c = Character('robber', Team.robber, 0, 0, 3);
      sim.gunHit(c, 1);
      if (c.legHit) legs++;
      if (c.armHit) arms++;
      expect(c.legHit && c.armHit, isFalse, reason: 'one place per hit');
    }
    expect(legs / 4000, closeTo(Wounds.legShare, 0.025));
    expect(arms / 4000, closeTo(Wounds.armShare, 0.025));
    // no armour: every hit does its full damage
    final p = sim.player;
    for (var i = 0; i < 50; i++) {
      expect(sim.gunHit(p, 8), 8);
    }
    expect(p.legHit && p.armHit, isTrue);
  });

  test('plates take 60% of body hits until each has soaked 40, then break', () {
    final sim = lobby(), p = sim.player;
    sim.wear(Armour.heavy);
    expect(p.plates, 2);
    expect(p.armourPace, 0.9);
    var soaked = 0, hits = 0;
    while (p.plates > 0 && hits < 500) {
      final took = sim.gunHit(p, 10);
      hits++;
      if (took < 10) {
        expect(took, closeTo(4, 1e-9));
        soaked++;
      }
    }
    // 6 soaked a hit: the 7th body hit breaks a plate
    expect(soaked, 14);
    expect(p.plateWear, 0);
    // limb hits never touch the plates, and once they are gone body hits do full damage
    for (var i = 0; i < 30; i++) {
      expect(sim.gunHit(p, 10), 10);
    }
    sim.wear(Armour.none);
    expect(p.plates, 0);
    expect(p.armourPace, 1);
  });

  double walked(BankSim sim, double seconds, {bool sprint = false}) {
    final x0 = sim.player.x;
    sim.input
      ..moveX = 1
      ..sprint = sprint;
    run(sim, seconds);
    sim.input
      ..moveX = 0
      ..sprint = false;
    return sim.player.x - x0;
  }

  test('a leg wound slows you to 70% and stops you sprinting; heavy armour to 90%', () {
    final full = walked(lobby(), 0.5);
    final legSim = lobby();
    legSim.player.legHit = true;
    expect(walked(legSim, 0.5) / full, closeTo(Wounds.playerLegPace, 0.01));
    final sprintLeg = lobby()..player.legHit = true;
    expect(walked(sprintLeg, 0.5, sprint: true) / full, closeTo(Wounds.playerLegPace, 0.01));
    expect(sprintLeg.player.sprinting, isFalse);
    final heavy = lobby()..wear(Armour.heavy);
    expect(walked(heavy, 0.5) / full, closeTo(0.9, 0.01));
  });

  test('a wounded criminal walks at 60%', () {
    final a = Character('robber', Team.robber, 0, 0, 3), b = Character('robber', Team.robber, 0, 0, 3)..legHit = true;
    moveToward(a, 1000, 0, 100, 0.5, (_) {});
    moveToward(b, 1000, 0, 100, 0.5, (_) {});
    expect(a.x, closeTo(50, 1e-9));
    expect(b.x, closeTo(50 * Wounds.legPace, 1e-9));
  });

  test('an arm wound widens your spread and slows your reloads', () {
    final sim = lobby(), p = sim.player;
    final calm = sim.gunSpread(p);
    p.armHit = true;
    expect(sim.gunSpread(p), closeTo(calm + Wounds.armSpread, 1e-9));
    double reloadTime(bool arm) {
      final s = lobby();
      s.player.armHit = arm;
      s.ammo.mag = 0;
      s.reload(s.player);
      var t = 0.0;
      while (s.ammo.reloading && t < 20) {
        run(s, 1 / 60);
        t += 1 / 60;
      }
      return t;
    }

    expect(reloadTime(true) / reloadTime(false), closeTo(Wounds.armReload, 0.03));
  });

  test('a bandage: hold still for 2 s, wounds clear, 20 health back; two a scene', () {
    final sim = lobby(), p = sim.player;
    expect(sim.canBandage, isFalse, reason: 'not hurt yet');
    p
      ..legHit = true
      ..armHit = true
      ..hp = 50;
    expect(sim.canBandage, isTrue);
    final x0 = p.x;
    // let go part way: it starts again
    run(sim, 1, () => sim.input
      ..bandage = true
      ..moveX = 1
      ..aimX = 0
      ..aimY = -1
      ..aimM = 1);
    expect(sim.bandaging, isTrue);
    expect(p.x, x0, reason: 'you stand still while bandaging');
    expect(sim.bullets, isEmpty, reason: 'and hold fire');
    sim.input
      ..bandage = false
      ..aimM = 0
      ..moveX = 0;
    run(sim, 1 / 60);
    expect(sim.bandaging, isFalse);
    expect(p.legHit, isTrue);
    // the whole 2 s
    run(sim, Wounds.bandageTime + 0.1, () => sim.input.bandage = true);
    expect(p.legHit || p.armHit, isFalse);
    expect(p.hp, greaterThanOrEqualTo(70));
    expect(sim.bandages, 1);
    // still holding: nothing more until it is let go
    p.armHit = true;
    run(sim, 2.5, () => sim.input.bandage = true);
    expect(sim.bandages, 1);
    expect(p.armHit, isTrue);
    sim.input.bandage = false;
    run(sim, 1 / 60);
    run(sim, Wounds.bandageTime + 0.1, () => sim.input.bandage = true);
    expect(sim.bandages, 0);
    expect(p.armHit, isFalse);
    p.legHit = true;
    expect(sim.canBandage, isFalse, reason: 'none left');
  });

  test('no bandaging in the car', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 1);
    sim.player
      ..legHit = true
      ..hp = 40;
    expect(sim.inCar, isTrue);
    expect(sim.canBandage, isFalse);
  });
}
