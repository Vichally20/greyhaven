import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/vehicles/car.dart';
import 'package:grayhaven/sim/vehicles/city.dart';

/// Bots for the car chase, driving the sim directly with no screen.
void main() {
  final json = jsonDecode(File('assets/maps/chase.json').readAsStringSync()) as Map<String, dynamic>;

  ChaseSim chase({Difficulty d = Difficulty.mid, Firearm f = Firearm.pistol, int seed = 1}) =>
      ChaseSim.fromJson(json, difficulty: d, firearm: f, seed: seed);

  void run(ChaseSim sim, double seconds, [bool Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      if (each != null && each()) return;
      clock.advance(1 / 60, sim.step);
    }
  }

  void clearDrive(ChaseSim sim) => sim.input
    ..keyUp = false
    ..keyDown = false
    ..keyLeft = false
    ..keyRight = false
    ..brake = false
    ..stickM = 0;

  /// The web game's menu-demo driver: aim a little ahead of the truck, floor it, and
  /// back up for 0.9 s after a second stuck.
  bool Function() pursue(ChaseSim sim) {
    var stuck = 0.0, rev = 0.0;
    return () {
      final pc = sim.pcar, g = sim.gcar, inp = sim.input;
      clearDrive(sim);
      final diff = wrapAng(angTo(pc.x, pc.y, g.x + g.vx * 0.25, g.y + g.vy * 0.25) - pc.ang);
      stuck = pc.speed < 2 * pxm ? stuck + 1 / 60 : 0;
      if (rev > 0) {
        rev -= 1 / 60;
        inp
          ..keyDown = true
          ..keyLeft = diff > 0
          ..keyRight = diff < 0;
      } else {
        if (stuck > 1) {
          rev = 0.9;
          stuck = 0;
        }
        // stick pushed toward where the steering should point
        final a = pc.ang + diff.clamp(-1.0, 1.0) / 2.4;
        inp
          ..stickX = dirX(a)
          ..stickY = dirY(a)
          ..stickM = 1;
      }
      return g.crashed || sim.over;
    };
  }

  /// Brakes to a stop and gets out.
  void stopAndGetOut(ChaseSim sim) {
    clearDrive(sim);
    sim.input.brake = true;
    run(sim, 6, () => sim.pcar.speed <= 3 * pxm);
    sim.input
      ..brake = false
      ..toggleCar = true;
    run(sim, 1 / 60);
    expect(sim.inCar, isFalse);
  }

  /// The truck spins out on the spot and crashes; the crew bails.
  void crashNow(ChaseSim sim) {
    sim.spinOut(sim.gcar);
    run(sim, 6, () => sim.gcar.crashed);
    expect(sim.gcar.crashed, isTrue);
  }

  /// Runs at the nearest robber still loose, firing [weapon] at them if given.
  bool Function() chaseOnFoot(ChaseSim sim) => () {
        final p = sim.player;
        final live = sim.runners.where((r) => !r.out && !r.escaped).toList()
          ..sort((a, b) => a.distTo(p).compareTo(b.distTo(p)));
        if (live.isNotEmpty) {
          final a = angTo(p.x, p.y, live.first.x, live.first.y);
          sim.input
            ..moveX = dirX(a)
            ..moveY = dirY(a);
        }
        return sim.over;
      };

  test('the chase starts at the wheel, behind the getaway truck, in city traffic', () {
    final sim = chase();
    expect(sim.inCar, isTrue);
    expect(sim.phase, ChasePhase.drive);
    expect(sim.traffic.length, 24);
    expect((sim.pcar.x, sim.pcar.y, sim.gcar.x, sim.gcar.y), (260.0, 75.0, 1060.0, 25.0));
    expect(sim.gcar.route!.h, const Heading(1, 0));
    expect(sim.msg!.text, 'Chase them down! Ram the getaway truck to run it off the road');
    final t = sim.targets.single;
    expect(t.label, 'Getaway truck');
    expect(t.d, closeTo(40.08, 0.01));
    expect(t.status, 'control 100%');
    // traffic kept off the opening stretch of road
    for (final c in sim.traffic) {
      expect((c.y - 50).abs() >= 120 || c.x <= 0 || c.x >= 1700, isTrue);
    }
    run(sim, 5);
    expect(sim.traffic.length, 24, reason: 'traffic is recycled around you');
    expect(sim.gcar.speed, greaterThan(15 * pxm), reason: 'the truck drives off');
  });

  test('you can only get out when nearly stopped, and back in within 70 px', () {
    final sim = chase();
    sim.input.toggleCar = true;
    run(sim, 1 / 60);
    expect(sim.inCar, isTrue);
    expect(sim.msg!.text, 'Slow down to get out');
    stopAndGetOut(sim);
    final c = sim.pcar;
    // out beside the driver's door
    expect(sim.player.distTo(V2(c.x, c.y)), closeTo(c.wid / 2 + 18, 0.01));
    expect(sim.canEnter, isTrue);
    sim.player.x += 100;
    expect(sim.canEnter, isFalse);
    sim.input.toggleCar = true;
    run(sim, 1 / 60);
    expect(sim.inCar, isFalse);
    sim.player
      ..x = c.x - 40
      ..y = c.y;
    sim.input.toggleCar = true;
    run(sim, 1 / 60);
    expect(sim.inCar, isTrue);
  });

  test('you cannot shoot from the car', () {
    final sim = chase();
    sim.input
      ..aimX = 1
      ..aimY = 0
      ..aimM = 1
      ..touchUsed = true;
    run(sim, 2);
    expect(sim.shots, 0);
    expect(sim.bullets, isEmpty);
  });

  test('hold back and the getaway truck gets away', () {
    final sim = chase();
    sim.input.brake = true;
    run(sim, 120, () => sim.over);
    expect(sim.over, isTrue);
    expect(sim.gcar.escaped, isTrue);
    final r = sim.result!;
    expect(r.result, MissionResult.escaped);
    expect(r.eyebrow, 'CHASE OVER');
    expect(r.title, 'They got away');
    expect(r.rows.map((e) => e.$1), ['Time', 'Taken alive', 'Killed', 'Got away', 'Rams', 'Accuracy', 'Top speed', 'Bystander cars hit']);
    expect(r.rows[3].$2, '3');
    expect(r.rows[4].$2, '0');
  });

  test('ramming the truck costs it control until it spins out, crashes and the crew bails', () {
    final sim = chase(seed: 3);
    run(sim, 60, pursue(sim));
    expect(sim.gcar.crashed, isTrue);
    expect(sim.rams, greaterThan(0));
    expect(sim.gcar.control, 0);
    expect(sim.phase, ChasePhase.foot);
    expect(sim.runners.length, 3);
    expect(sim.msg!.text, 'They crashed and bailed! Get out and chase them on foot');
    for (final r in sim.runners) {
      // they bail 34 px from the wreck and are already running
      expect(r.distTo(V2(sim.gcar.x, sim.gcar.y)), inInclusiveRange(34, 80));
      expect(r.hp, 2);
    }
    expect(sim.targets.map((t) => t.label), ['Robber 1', 'Robber 2', 'Robber 3']);
  });

  test('pursuit bot: run the truck off the road and catch the whole crew on foot', () {
    for (final seed in [1, 2, 3, 7]) {
      final sim = chase(d: Difficulty.easy, seed: seed);
      run(sim, 60, pursue(sim));
      expect(sim.gcar.crashed, isTrue, reason: 'seed $seed');
      stopAndGetOut(sim);
      run(sim, 90, chaseOnFoot(sim));
      final r = sim.result!;
      expect(r.win, isTrue, reason: 'seed $seed: ${r.title}');
      expect(r.title, 'The whole crew is in custody');
      expect(r.rows[1].$2, '3 / 3');
      expect(r.rows[2].$2, '0');
      expect(int.parse(r.rows[6].$2.split(' ').first), greaterThan(100), reason: 'top speed in km/h');
      expect(sim.endDelay, 1.0);
    }
  });

  test('tase a runner, then reach them to arrest', () {
    final sim = chase(f: Firearm.pistol);
    crashNow(sim);
    stopAndGetOut(sim);
    final p = sim.player, r = sim.runners.first;
    r
      ..x = p.x + 120
      ..y = p.y
      ..shootCD = 99;
    sim.setWeapon(p, Weapon.taser, announce: false);
    p.cool = 0;
    sim.input
      ..aimX = 1
      ..aimY = 0
      ..aimM = 1
      ..touchUsed = true;
    run(sim, 1, () => r.stun > 0);
    expect(r.stun, greaterThan(2));
    expect(sim.msg!.text, 'Tased! Run over and cuff them');
    sim.input.aimM = 0;
    run(sim, 2, () {
      final a = angTo(p.x, p.y, r.x, r.y);
      sim.input
        ..moveX = dirX(a)
        ..moveY = dirY(a);
      return r.out;
    });
    expect(r.out, isTrue);
    expect(r.dead, isFalse);
    expect(sim.msg!.text, 'Robber arrested');
  });

  test('the gun is lethal: a runner shot to 0 health dies', () {
    final sim = chase(f: Firearm.battle);
    crashNow(sim);
    stopAndGetOut(sim);
    final p = sim.player, r = sim.runners.first;
    r
      ..x = p.x + 150
      ..y = p.y
      ..shootCD = 99
      ..bloodlust = 1; // never gives up
    sim.input
      ..aimX = 1
      ..aimY = 0
      ..aimM = 1
      ..touchUsed = true;
    run(sim, 3, () {
      r
        ..x = p.x + 150
        ..y = p.y;
      return r.out;
    });
    expect(r.dead, isTrue);
    expect(sim.msg!.text, 'Robber shot dead');
    expect(sim.hits, greaterThan(0));
  });

  test('runners shoot back on foot and can take you down', () {
    final sim = chase(d: Difficulty.hard);
    crashNow(sim);
    stopAndGetOut(sim);
    final p = sim.player;
    p.hp = 9;
    for (final r in sim.runners) {
      r
        ..x = p.x + 200
        ..y = p.y
        ..bloodlust = 1
        ..shootCD = 0;
    }
    run(sim, 20, () => sim.over);
    final res = sim.result!;
    expect(p.out, isTrue);
    expect(res.result, MissionResult.down);
    expect(res.eyebrow, 'OFFICER DOWN');
    expect(res.title, startsWith('You were taken down. '));
    expect(res.title, endsWith(' of 3 caught'));
  });

  test('traffic brakes for someone in the road', () {
    final sim = chase();
    stopAndGetOut(sim);
    final t = sim.traffic.first, p = sim.player;
    // stand 50 px ahead of a car, in its lane
    p
      ..x = t.x + t.fx * (t.len / 2 + 50)
      ..y = t.y + t.fy * (t.len / 2 + 50);
    run(sim, 1 / 60);
    expect(t.brake, 1);
    expect(sim.freeAhead(t, const [], [p]), lessThan(60));
  });

  test('a car hitting you on foot knocks you aside and stuns you', () {
    final sim = chase();
    stopAndGetOut(sim);
    final p = sim.player, t = sim.traffic.first;
    t
      ..vx = t.fx * 200
      ..vy = t.fy * 200
      ..bump = 5; // keeps it from braking
    p
      ..x = t.x + t.fx * (t.len / 2 + 4)
      ..y = t.y + t.fy * (t.len / 2 + 4);
    run(sim, 1 / 60);
    expect(p.stun, greaterThan(0));
    expect(sim.msg!.text, 'Watch the traffic!');
  });

  test('menu demo: the police car chases the truck by itself, silently, and starts over when done', () {
    final sim = ChaseSim.fromJson(json, seed: 4, demo: true);
    expect(sim.msg, isNull);
    var closest = 1e9;
    run(sim, 90, () {
      final d = math.sqrt(math.pow(sim.pcar.x - sim.gcar.x, 2) + math.pow(sim.pcar.y - sim.gcar.y, 2));
      if (d < closest) closest = d;
      return sim.demoDone;
    });
    expect(sim.demoDone, isTrue, reason: 'crash, escape or 75 s, then 2.5 s');
    expect(sim.over, isFalse);
    expect(sim.result, isNull);
    expect(sim.msg, isNull);
    expect(sim.sounds, isEmpty);
    expect(closest, lessThan(200), reason: 'the car catches up with the truck');
  });
}
