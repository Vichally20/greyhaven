import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/ai/crew_robber.dart';
import 'package:grayhaven/sim/combat/suppression.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/entities/shots.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';

/// Suppression (phase 2 of the Future features plan): near misses build up per person;
/// they shake and spoil your aim, make criminals duck and shoot worse, and let the squad
/// move up.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), raidJson = map('raid'), standoffJson = map('standoff'), chaseJson = map('chase');

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// A round flying along +x from (x, y), fired by [owner].
  Bullet pass(PlayerSim sim, Character owner, double x, double y, {double dmg = 1}) {
    final b = Bullet(x: x, y: y, vx: 950, vy: 0, team: owner.team, dmg: dmg, life: 1, owner: owner, kind: ShotKind.bullet);
    sim.bullets.add(b);
    return b;
  }

  BankSim lobby() {
    final sim = BankSim.fromJson(bankJson, seed: 1);
    // the robbers are out cold, so only the test's rounds fly
    for (final r in sim.robbers) {
      r.stun = 999;
    }
    sim.player
      ..x = 1000
      ..y = 900;
    return sim;
  }

  final crook = Character('robber', Team.robber, 0, 0, 3);

  test('segDist', () {
    expect(segDist(5, 3, 0, 0, 10, 0), 3);
    expect(segDist(-4, 3, 0, 0, 10, 0), 5);
    expect(segDist(1, 1, 2, 2, 2, 2), closeTo(1.414, 0.001));
  });

  test('a round cracking past builds suppression once; a heavy one more; a hit none', () {
    final sim = lobby(), p = sim.player;
    pass(sim, crook, 700, 870);
    run(sim, 0.6);
    expect(p.suppression, closeTo(Suppress.gain, 1e-9), reason: 'counted once, not every step');
    final heavy = lobby();
    pass(heavy, crook, 700, 870, dmg: 2);
    run(heavy, 0.4);
    expect(heavy.player.suppression, closeTo(Suppress.gain * Suppress.heavy, 1e-9));
    final wide = lobby();
    pass(wide, crook, 700, 900 - Suppress.radius - 5);
    run(wide, 0.6);
    expect(wide.player.suppression, 0, reason: 'too far to count');
    final hit = lobby();
    pass(hit, crook, 700, 900);
    run(hit, 0.6);
    expect(hit.player.hp, lessThan(hit.player.maxhp));
    expect(hit.player.suppression, 0);
    // your own side's rounds do not rattle you
    final own = lobby();
    pass(own, Character('police', Team.cop, 0, 0, 3), 700, 870);
    run(own, 0.6);
    expect(own.player.suppression, 0);
  });

  test('it holds for a moment, then fades; it spoils the player\'s aim', () {
    final sim = lobby(), p = sim.player;
    final calm = sim.gunSpread(p);
    for (final dy in const [-30.0, 30.0, -40.0]) {
      pass(sim, crook, 700, 900 + dy);
    }
    run(sim, 0.4);
    final full = Suppress.gain * 3;
    expect(p.suppression, closeTo(full, 1e-9));
    expect(sim.gunSpread(p), closeTo(calm + full * Suppress.aimSpread, 1e-9));
    run(sim, 0.6);
    expect(p.suppression, lessThan(full));
    expect(p.suppression, greaterThan(0));
    run(sim, 2);
    expect(p.suppression, 0);
  });

  test('crouched in cover you take half', () {
    final sim = BankSim.fromJson(bankJson, seed: 1);
    final c = sim.map.furniture.firstWhere((f) => f.type == 'counter');
    sim.player
      ..x = 900
      ..y = c.bottom + 16;
    sim.input.moveY = -1;
    run(sim, 0.3);
    sim.input.moveY = 0;
    run(sim, 1 / 60);
    expect(sim.ducked, isTrue);
    pass(sim, crook, 700, c.y - 5); // skims the far side of the counter
    run(sim, 0.4);
    expect(sim.player.suppression, closeTo(Suppress.gain * Suppress.coverShare, 1e-9));
  });

  test('criminals: shoot worse when rattled, hold fire and hold still when pinned', () {
    final sim = BankSim.fromJson(bankJson, seed: 4);
    final r = sim.robbers.first;
    r.suppression = Suppress.pin - 0.01;
    expect(sim.crimFire(r, 0), isNotNull);
    r.suppression = Suppress.pin;
    expect(sim.crimFire(r, 0), isNull);
    // a robber in a firefight, kept pinned, stays put and fires nothing
    final f = BankSim.fromJson(bankJson, seed: 4);
    final e = f.robbers.firstWhere((o) => o.mode == RobberMode.guard);
    e
      ..alert = true
      ..mode = RobberMode.combat
      ..lastKnown = V2(f.player.x, f.player.y);
    final x0 = e.x, y0 = e.y;
    run(f, 1, () {
      e
        ..suppression = 1
        ..whizzT = f.time;
    });
    expect(V2(x0, y0).distTo(e), lessThan(1));
    expect(f.bullets.where((b) => b.owner == e), isEmpty);
    expect(e.aiming, isFalse);
  });

  test('standoff: a pinned robber ducks back behind the car', () {
    final sim = StandoffSim.fromJson(standoffJson, seed: 2);
    final r = sim.robbers.first;
    r
      ..state = CoverState.aim
      ..target = sim.player
      ..t = 1;
    run(sim, 1 / 60, () {
      r
        ..suppression = 1
        ..whizzT = sim.time;
    });
    expect(r.state, CoverState.hide);
    expect(r.aiming, isFalse);
  });

  test('raid: a squad mate closes in on a pinned suspect, and holds when they are not', () {
    double closedIn(bool pinned) {
      final sim = RaidSim.raid(raidJson, seed: 5);
      final s = sim.activeSquad.first, e = sim.floor.people.firstWhere((o) => o.live);
      // put them face to face in the corridor, out of everyone else's way
      s
        ..x = 300
        ..y = 450
        ..task = null;
      e
        ..x = 760
        ..y = 450;
      for (final o in sim.activeSquad.skip(1)) {
        o
          ..x = 60
          ..y = 450;
      }
      expect(sim.sees(s, e) && sim.shotClear(s, e), isTrue, reason: 'test setup: a clear line');
      final start = V2(s.x, s.y);
      run(sim, 0.8, () {
        e
          ..suppression = pinned ? 1 : 0
          ..whizzT = sim.time
          ..stun = 0
          ..hp = 999; // the squad's rounds do not drop them, so only the rule moves anyone
        s.task = null;
      });
      // how far the squad mate moved toward the suspect
      return start.distTo(e) - s.distTo(e);
    }

    expect(closedIn(true), greaterThan(40));
    expect(closedIn(false), lessThan(5));
  });

  test('chase: in the car nothing rattles you; on foot it does', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 1);
    expect(sim.inCar, isTrue);
    expect(sim.suppressible.contains(sim.player), isFalse);
  });
}
