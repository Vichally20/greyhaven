import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/input.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';

/// Sniper zoom (phase 1 of the Future features plan): aiming the scoped rifle pulls the
/// camera out, the sight sways, and holding breath steadies it for a few seconds.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final standoffJson = map('standoff'), bankJson = map('bank'), raidJson = map('raid');

  StandoffSim standoff([Firearm f = Firearm.sniper]) => StandoffSim.fromJson(standoffJson, firearm: f, seed: 7);

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// Pushes the aim stick north without firing.
  void aim(PlayerSim sim) => sim.input
    ..aimX = 0
    ..aimY = -1
    ..aimM = 0.35
    ..touchUsed = true;

  /// The largest sway seen over [seconds].
  double maxSway(PlayerSim sim, double seconds) {
    var m = 0.0;
    run(sim, seconds, () => m = math.max(m, sim.player.sway.abs()));
    return m;
  }

  test('the scoped rifle sways while aimed; other guns and a lowered rifle do not', () {
    final sim = standoff();
    expect(maxSway(sim, 1), 0);
    aim(sim);
    expect(sim.scoped, isFalse);
    run(sim, 1 / 60);
    expect(sim.scoped, isTrue);
    final m = maxSway(sim, 4);
    expect(m, greaterThan(Scope.sway * 0.5));
    expect(m, lessThanOrEqualTo(Scope.sway + 1e-9));

    final pistol = standoff(Firearm.pistol);
    aim(pistol);
    expect(maxSway(pistol, 4), 0);
    expect(pistol.scoped, isFalse);

    // lowering the rifle lets the sight settle back to the aim
    sim.input.aimM = 0;
    run(sim, 1);
    expect(sim.player.sway.abs(), lessThan(1e-4));
  });

  test('holding breath steadies the sway for 3 s, then you are winded and it gets worse', () {
    final sim = standoff();
    aim(sim);
    run(sim, 1);
    sim.input.holdBreath = true;
    run(sim, 0.5); // the sight eases in
    expect(sim.holdingBreath, isTrue);
    expect(maxSway(sim, 2), lessThan(Scope.sway * Scope.held * 1.5));
    expect(sim.breath, closeTo(1 - 2.5 / Scope.breathTime, 0.02));

    // run out: winded, the breath cannot be held, and the sway is wider than at rest
    run(sim, 0.6);
    expect(sim.breath, 0);
    expect(sim.windedT, greaterThan(0));
    expect(sim.holdingBreath, isFalse);
    expect(maxSway(sim, Scope.windedTime - 0.2), greaterThan(Scope.sway));

    // let go: once the winded spell ends the breath refills in 2.5 s
    sim.input.holdBreath = false;
    run(sim, 0.3);
    expect(sim.windedT, 0);
    run(sim, Scope.refillTime);
    expect(sim.breath, 1);
  });

  test('holding breath does nothing while the rifle is lowered', () {
    final sim = standoff();
    sim.input.holdBreath = true;
    run(sim, 2);
    expect(sim.holdingBreath, isFalse);
    expect(sim.breath, 1);
  });

  test('the shot follows the swaying sight', () {
    final sim = standoff();
    aim(sim);
    run(sim, 1.3); // past the start of the mission and well into a sway
    final before = sim.bullets.length;
    sim.input.aimM = 1;
    var fired = false;
    final clock = FixedStep();
    for (var i = 0; i < 60 && !fired; i++) {
      clock.advance(1 / 60, sim.step);
      fired = sim.bullets.length > before;
    }
    expect(fired, isTrue);
    final b = sim.bullets.last, p = sim.player;
    final off = wrapAng(angTo(0, 0, b.vx, b.vy) - p.ang);
    expect(p.sway.abs(), greaterThan(0.003)); // the sight really is off the aim
    expect(off, closeTo(p.sway, Firearm.sniper.spread + 0.003));
  });

  test('in the bank, aiming the sniper pulls the camera out to 1.4x and back', () {
    final sim = BankSim.fromJson(bankJson, firearm: Firearm.sniper, seed: 3);
    run(sim, 0.5);
    expect(sim.cam.zoom, 1);
    aim(sim);
    run(sim, 2);
    expect(sim.cam.zoom, closeTo(Scope.zoom, 1e-3));
    // the bigger view stays inside the camera's limits
    expect(sim.cam.x, greaterThanOrEqualTo(-40 - 1e-6));
    expect(sim.cam.y, greaterThanOrEqualTo(-40 - 1e-6));
    expect(sim.cam.x + sim.cam.w, lessThanOrEqualTo(sim.map.width + 40 + 1e-6));
    expect(sim.cam.y + sim.cam.h, lessThanOrEqualTo(sim.map.worldHeight + 1e-6));
    sim.input.aimM = 0;
    run(sim, 2);
    expect(sim.cam.zoom, 1);

    final pistol = BankSim.fromJson(bankJson, firearm: Firearm.pistol, seed: 3);
    aim(pistol);
    run(pistol, 2);
    expect(pistol.cam.zoom, 1);
  });

  test('on a raid floor the zoom is capped so the view never shows past the building', () {
    final sim = RaidSim.raid(raidJson, firearm: Firearm.sniper, seed: 3);
    aim(sim);
    run(sim, 3);
    final room = math.min(1 + (sim.width + 80 - 1280) / 1280, 1 + (sim.height + 80 - 720) / 720);
    expect(room, lessThan(Scope.zoom));
    expect(sim.cam.zoom, closeTo(room, 1e-3));
    expect(sim.cam.x + sim.cam.w, lessThanOrEqualTo(sim.width + 40 + 1e-6));
    expect(sim.cam.y + sim.cam.h, lessThanOrEqualTo(sim.height + 40 + 1e-6));
  });

  test('mouse aim reads through the zoom', () {
    final p = Character('police', Team.cop, 500, 500, 100)..isPlayer = true;
    final input = PlayerInput()
      ..mouseActive = true
      ..mouseX = 640
      ..mouseY = 360;
    steerPlayer(p, input, 0, 1 / 60, (_) {}, camX: 100, camY: 50, zoom: 1.4);
    expect(p.ang, closeTo(angTo(500, 500, 100 + 640 * 1.4, 50 + 360 * 1.4), 1e-9));
  });
}
