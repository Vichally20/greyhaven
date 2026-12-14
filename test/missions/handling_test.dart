import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/missions/standoff.dart';

/// Aiming and movement (phase 1 of the Future features plan): a steady aim slows you and
/// tightens the spread, a full push sprints, and each gun's recoil follows a pattern.
void main() {
  final json = jsonDecode(File('assets/maps/standoff.json').readAsStringSync()) as Map<String, dynamic>;

  StandoffSim standoff([Firearm f = Firearm.pistol]) => StandoffSim.fromJson(json, firearm: f, seed: 7);

  void run(StandoffSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// Pushes the aim stick north: [push] 0.35 aims without firing, 1 fires.
  void aim(StandoffSim sim, [double push = 0.35]) => sim.input
    ..aimX = 0
    ..aimY = -1
    ..aimM = push
    ..touchUsed = true;

  /// Distance walked west in half a second.
  double walk(StandoffSim sim, {bool aiming = false, bool sprint = false}) {
    final x0 = sim.player.x;
    sim.input
      ..moveX = -1
      ..sprint = sprint;
    if (aiming) aim(sim);
    run(sim, 0.5);
    return x0 - sim.player.x;
  }

  test('walking speed: normal, 60% while aiming, 135% sprinting', () {
    expect(walk(standoff()), closeTo(165 * 0.5, 0.01));
    expect(walk(standoff(), aiming: true), closeTo(165 * 0.5 * 0.6, 0.01));
    expect(walk(standoff(), sprint: true), closeTo(165 * 0.5 * 1.35, 0.01));
    // aiming wins over the sprint button
    expect(walk(standoff(), aiming: true, sprint: true), closeTo(165 * 0.5 * 0.6, 0.01));
  });

  test('with the mouse, holding the button is the steady aim; just pointing is not', () {
    final sim = standoff();
    sim.input
      ..mouseActive = true
      ..mouseX = 640
      ..mouseY = 100
      ..moveX = -1;
    var x0 = sim.player.x;
    run(sim, 0.5);
    expect(x0 - sim.player.x, closeTo(82.5, 0.01));
    expect(sim.player.aiming, isTrue);
    sim.input.mouseDown = true;
    x0 = sim.player.x;
    run(sim, 0.5);
    expect(x0 - sim.player.x, closeTo(49.5, 0.01));
  });

  test('a steady aim tightens the spread to 60% over half a second; letting go resets it', () {
    final sim = standoff();
    final base = Firearm.pistol.spread;
    expect(sim.gunSpread(sim.player), closeTo(base, 1e-9));
    aim(sim);
    run(sim, 0.25);
    expect(sim.gunSpread(sim.player), closeTo(base * 0.8, 1e-3));
    run(sim, 0.5);
    expect(sim.gunSpread(sim.player), closeTo(base * 0.6, 1e-9));
    sim.input.aimM = 0;
    run(sim, 1 / 60);
    expect(sim.gunSpread(sim.player), closeTo(base, 1e-9));
  });

  test('after a sprint the gun takes a quarter second to come up', () {
    final sim = standoff();
    sim.input
      ..moveX = -1
      ..sprint = true;
    run(sim, 0.5);
    expect(sim.player.sprinting, isTrue);
    sim.input
      ..moveX = 0
      ..sprint = false;
    aim(sim, 1);
    run(sim, 0.2);
    expect(sim.shots, 0);
    run(sim, 0.1);
    expect(sim.shots, 1);
  });

  test('the assault rifle drifts right for ten shots, then left, and settles when you stop', () {
    final sim = standoff(Firearm.assault);
    final p = sim.player;
    run(sim, 3, () {
      if (sim.shots < 10) {
        aim(sim, 1);
      } else {
        sim.input.aimM = 0;
      }
    });
    expect(sim.shots, 10);
    // the trigger let go after shot ten: the 0.06 rad drift settles within ~0.3 s
    expect(p.recoil, lessThan(0.001));
    expect(p.burst, 10);

    final drift = <double>[];
    double? atEnd;
    run(sim, 2, () {
      if (sim.shots < 25) {
        aim(sim, 1);
        drift.add(p.recoil);
      } else {
        atEnd ??= p.recoil;
        sim.input.aimM = 0;
      }
    });
    // a fresh burst starts the pattern from its first kick
    final peak = drift.reduce((a, b) => a > b ? a : b);
    expect(peak, closeTo(0.06, 1e-9));
    expect(atEnd, closeTo(0.06 - 5 * 0.009, 1e-9)); // fifteen shots: ten right, five left
    expect(p.recoil, lessThan(0.001));
  });

  test('each shot goes where the recoil has pushed the aim', () {
    final sim = standoff(Firearm.pistol);
    final p = sim.player;
    aim(sim, 1);
    run(sim, 0.6); // steady: spread down to 0.021
    final before = sim.bullets.length;
    p
      ..recoil = 0.1
      ..cool = 0;
    sim.useWeapon(p);
    final b = sim.bullets[before];
    final off = wrapAng(angTo(0, 0, b.vx, b.vy) - p.ang);
    expect(off, inInclusiveRange(0.1 - 0.0211, 0.1 + 0.0211));
  });

  test('every gun has a recoil pattern; the sniper kicks hardest, the carbine least', () {
    double biggest(Firearm f) => f.recoil.map((k) => k.abs()).reduce((a, b) => a > b ? a : b);
    expect(Firearm.values.every((f) => f.recoil.isNotEmpty), isTrue);
    expect(biggest(Firearm.sniper), greaterThan(biggest(Firearm.battle)));
    expect(biggest(Firearm.battle), greaterThan(biggest(Firearm.assault)));
    expect(biggest(Firearm.carbine), lessThan(biggest(Firearm.pistol)));
  });
}
