import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/events.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/standoff.dart';

/// Bots for the standoff, driving the sim directly with no screen.
void main() {
  final json = jsonDecode(File('assets/maps/standoff.json').readAsStringSync()) as Map<String, dynamic>;

  StandoffSim standoff({Difficulty d = Difficulty.mid, Firearm f = Firearm.pistol, int seed = 7}) =>
      StandoffSim.fromJson(json, difficulty: d, firearm: f, seed: seed);

  void run(StandoffSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  void aimAt(StandoffSim sim, double x, double y) {
    final a = angTo(sim.player.x, sim.player.y, x, y);
    sim.input
      ..aimX = dirX(a)
      ..aimY = dirY(a)
      ..aimM = 1
      ..touchUsed = true;
  }

  void stopAiming(StandoffSim sim) => sim.input.aimM = 0;

  test('the street loads with its cover, crew, officers and traffic, and keeps everyone on it', () {
    final sim = standoff();
    expect(sim.map.solids.length, 8);
    // the parked police car's box, from the web game's carRect
    final car = sim.map.solids[6];
    expect([car.x, car.y, car.w, car.h].map((v) => v.toStringAsFixed(1)), ['389.8', '582.4', '80.4', '35.2']);
    expect(sim.robbers.length, 4);
    expect(sim.cops.length, 2);
    expect(sim.cars.length, 5);
    expect(sim.robbers.every((r) => r.ang == 3.141592653589793), isTrue);
    final x0 = sim.cars.map((c) => c.x).toList();
    run(sim, 30);
    for (final c in sim.people) {
      expect(c.x, inInclusiveRange(0, 1280));
      expect(c.y, inInclusiveRange(0, 720));
    }
    for (var i = 0; i < sim.cars.length; i++) {
      expect(sim.cars[i].x, isNot(x0[i]));
    }
  });

  test('the robbers step out, shoot and duck back; the officers shoot back at exposed robbers', () {
    final sim = standoff();
    var robberShot = false, copShot = false;
    run(sim, 30, () {
      robberShot |= sim.robbers.any((r) => r.state == CoverState.shoot);
      copShot |= sim.cops.any((c) => c.state == CoverState.shoot);
    });
    expect(robberShot, isTrue);
    expect(copShot, isTrue);
    expect(sim.sounds, contains(Sfx.eshot));
  });

  test('a gunshot is lethal', () {
    final sim = standoff(f: Firearm.sniper);
    final r = sim.robbers[2]; // behind the west planter at (440, 152)
    sim.player.set(300, 160); // beside it on the pavement
    aimAt(sim, r.x, r.y);
    run(sim, 0.3);
    expect(r.dead, isTrue);
    expect(sim.killed, 1);
    expect(sim.hits, 1);
    expect(sim.msg?.text, 'Robber shot dead');
  });

  test('the taser stuns and the player cuffs them before they come round', () {
    final sim = standoff();
    final r = sim.robbers[2];
    sim.player
      ..weapon = Weapon.taser
      ..set(300, 160);
    aimAt(sim, r.x, r.y);
    run(sim, 0.3);
    expect(r.stun, greaterThan(2.5));
    expect(sim.msg?.text, 'Tased! Run over and cuff them');
    stopAiming(sim);
    run(sim, 1.5, () {
      final a = angTo(sim.player.x, sim.player.y, r.x, r.y);
      sim.input
        ..moveX = dirX(a)
        ..moveY = dirY(a);
    });
    expect(r.out && !r.dead, isTrue);
    expect(sim.takenAlive, 1);
  });

  test('a baton hit stuns, and a robber within reach is cuffed', () {
    final sim = standoff();
    final r = sim.robbers[2];
    sim.player
      ..weapon = Weapon.baton
      ..set(r.x - 30, r.y);
    aimAt(sim, r.x, r.y);
    run(sim, 0.3);
    expect(r.out && !r.dead, isTrue);
    expect(sim.msg?.text, 'Robber cuffed');
  });

  test('a lone, wounded robber with an officer on top of them gives up', () {
    final sim = standoff();
    final r = sim.robbers[2];
    for (final o in sim.robbers) {
      if (o != r) sim.killPerson(o);
    }
    r
      ..bloodlust = 0
      ..hp = 1;
    sim.player.set(r.x - 60, r.y);
    var gaveUp = false;
    run(sim, 10, () => gaveUp |= sim.msg?.text == 'Robber threw down the gun and surrendered');
    expect(gaveUp, isTrue);
    expect(r.out && !r.dead, isTrue);
    expect(sim.result?.result, MissionResult.win);
    expect(sim.result?.title, 'Standoff over: 1 taken alive, 3 dead. The rest of the crew is fleeing!');
  });

  test('a passing car stops your bullet and counts it', () {
    final sim = standoff();
    final car = sim.cars[0]; // lane 0, driving west
    car.x = 640;
    sim.player.set(640, 540);
    aimAt(sim, 640, 0);
    run(sim, 0.05);
    stopAiming(sim);
    run(sim, 0.4);
    expect(sim.carBlocks, 1);
    expect(sim.robbers.every((r) => r.hp == r.maxhp), isTrue);
  });

  test('traffic brakes and honks for someone in the road, and a moving car hurts you', () {
    final braking = standoff();
    final car = braking.cars[2]; // lane 2 at x 120, driving east
    braking.player.set(300, car.y);
    run(braking, 3);
    expect(car.speed, lessThan(5));
    expect(car.x + car.len / 2, lessThan(braking.player.x));
    expect(braking.sounds, contains(Sfx.ping));

    final hit = standoff();
    final c0 = hit.cars[0];
    c0.x = 640;
    hit.player.set(640, c0.y); // standing where its middle is
    run(hit, 1 / 60);
    expect(hit.player.hp, 88);
  });

  test('a player who stands in the road without backup is taken out on Hard', () {
    final sim = standoff(d: Difficulty.hard, seed: 3);
    for (final c in sim.cops) {
      c
        ..out = true
        ..hp = 0;
    }
    sim.player.set(640, 300);
    run(sim, 120);
    expect(sim.result?.result, MissionResult.down);
    expect(sim.result?.eyebrow, 'OFFICER DOWN');
    expect(sim.result?.title, 'You were taken out');
  });

  test('the end screen says how the standoff was won', () {
    final dead = standoff();
    for (final r in dead.robbers) {
      dead.killPerson(r);
    }
    run(dead, 0.05);
    expect(dead.result?.eyebrow, 'STANDOFF OVER');
    expect(dead.result?.title, 'Standoff over: 0 taken alive, 4 dead. The rest of the crew is fleeing!');

    final alive = standoff();
    for (final r in alive.robbers) {
      alive.damage(r, r.hp, null, lethal: false);
    }
    run(alive, 0.05);
    expect(alive.result?.title, 'All robbers in custody. The rest of the crew is fleeing!');
    expect(alive.result?.rows, [
      ('Time', '0s'),
      ('Taken alive', '4 / 4'),
      ('Killed', '0'),
      ('Accuracy', '0%'),
      ('Shots blocked by cars', '0'),
      ('Bystander cars hit', '0'),
    ]);
  });
}
