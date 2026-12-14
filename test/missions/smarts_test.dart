import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/ai/crew_robber.dart';
import 'package:grayhaven/sim/ai/smarts.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/raid.dart';

import 'raid_bot.dart';

/// Phase 3 "Smarter criminals": human shields, barricades, tripwires, running upstairs
/// and the bank's backup call.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), raidJson = map('raid'), docksJson = map('docks');

  void runBank(BankSim sim, double seconds, [bool Function()? stop]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      if (stop != null && stop()) return;
      clock.advance(1 / 60, sim.step);
    }
  }

  /// A bank with one robber, fighting, next to a hostage, and you in sight 250 px away.
  (BankSim, CrewRobber, Hostage) shieldScene() {
    final sim = BankSim.fromJson(bankJson, difficulty: Difficulty.easy, seed: 4)..enableSmarts();
    final h = sim.hostages.firstWhere((h) => h.x == 1000 && h.y == 930);
    for (final r in sim.robbers) {
      r.out = true;
    }
    final r = sim.robbers.first
      ..out = false
      ..x = h.x
      ..y = h.y - 50
      ..alert = true
      ..mode = RobberMode.combat;
    sim.alarm = true;
    sim.player
      ..x = h.x
      ..y = h.y + 220
      ..hp = 1e6;
    return (sim, r, h);
  }

  test('nothing smart happens unless the game turns it on', () {
    final sim = RaidSim.raid(raidJson, seed: 3);
    expect(sim.smart, isFalse);
    expect(sim.floors.every((f) => f.wires.isEmpty), isTrue);
    final bank = BankSim.fromJson(bankJson, seed: 3)..raiseAlarm('x');
    expect(bank.caller, isNull);
  });

  test('a robber grabs a hostage, holds them in front and backs off firing', () {
    final (sim, r, h) = shieldScene();
    runBank(sim, 10, () => r.hostage != null);
    expect(r.hostage, same(h));
    expect(h.state, HostageState.held);
    expect(sim.freed, 0, reason: 'a held hostage is not freed');
    final p = sim.player, before = r.distTo(p);
    var shots = 0;
    runBank(sim, 2, () {
      shots += sim.bullets.where((b) => b.owner == r).length;
      return false;
    });
    expect(h.distTo(p), lessThan(r.distTo(p)), reason: 'the hostage is between you');
    expect((h.distTo(r) - Smarts.holdGap).abs(), lessThan(2));
    expect(r.distTo(p), greaterThan(before + 40), reason: 'backing away');
    expect(shots, greaterThan(0));
    expect(r.grabbed, isTrue);
  });

  test('a shout or a hit makes them let go; the hostage runs for the door', () {
    var (sim, r, h) = shieldScene();
    runBank(sim, 10, () => r.hostage != null);
    sim.input.shout = true;
    runBank(sim, 0.1);
    expect(r.hostage, isNull);
    expect(h.state, HostageState.flee);

    (sim, r, h) = shieldScene();
    runBank(sim, 10, () => r.hostage != null);
    sim.hurt(r, 1);
    expect(r.hostage, isNull);
    expect(h.state, HostageState.flee);
    runBank(sim, 1);
    expect(r.hostage, isNull, reason: 'once each');
  });

  test('your round into the held hostage kills them and fails the bank', () {
    final (sim, r, h) = shieldScene();
    runBank(sim, 10, () => r.hostage != null);
    sim.robbers.first.shots = 0;
    final p = sim.player;
    sim.fire(p, angTo(p.x, p.y, h.x, h.y), 0, 1);
    runBank(sim, 1.5);
    expect(h.dead, isTrue);
    expect(sim.result?.result, MissionResult.civilian);
  });

  test('raid: Bravo holds fire on a suspect holding a hostage', () {
    final sim = RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: 3)..enableSmarts();
    final f = sim.floor, c = f.civs.first, e = f.people.firstWhere((e) => !e.boss);
    for (final o in f.people) {
      if (o != e) o.dead = true;
    }
    e
      ..x = c.x
      ..y = c.y - 50
      ..alert = true
      ..mode = SuspectMode.combat;
    for (final d in f.doors) {
      sim.openDoor(d);
    }
    sim.player
      ..x = c.x + 220
      ..y = c.y
      ..hp = 1e6;
    runRaid(sim, 10, () => e.hostage != null);
    expect(e.hostage, same(c));
    expect(c.state, CivState.held);
    for (final s in sim.squad) {
      s
        ..x = sim.player.x + 30
        ..y = sim.player.y;
    }
    runRaid(sim, 2);
    expect(e.hp, e.maxhp, reason: 'no squad rounds at him');
  });

  test('raid: once alerted, a suspect barricades their door; three kicks or a breach open it', () {
    final sim = RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: 3)..enableSmarts();
    final f = sim.floor;
    f.wires.clear();
    final e = f.people.firstWhere((e) => e.mode == SuspectMode.guard && f.roomAt(e.x, e.y) != null);
    e
      ..alert = true
      ..mode = SuspectMode.combat;
    runRaid(sim, 8, () => f.doors.any((d) => d.barred));
    final d = f.doors.firstWhere((d) => d.barred);
    expect(d.bars, Smarts.bars);
    expect(f.people.any((o) => o.live && f.roomAt(o.x, o.y) == d.room), isTrue);
    sim.player
      ..x = d.cx
      ..y = d.side < 0 ? sim.corTop + 30 : sim.corBot - 30;
    sim.openQuiet();
    expect(d.open, isFalse);
    for (final s in sim.squad) {
      s.floor = 1; // alone: kicking is the only way
    }
    sim.startBreach();
    sim.kickDoor();
    expect(d.open, isFalse);
    expect(d.bars, 1);
    sim.kickDoor();
    expect(d.open, isTrue);
  });

  test('raid: a breach with the team opens a barricaded door at once', () {
    final sim = RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: 3)..enableSmarts();
    final f = sim.floor, d = f.doors.firstWhere((d) => d.room != null);
    d.bars = Smarts.bars;
    sim.player
      ..x = d.cx
      ..y = d.side < 0 ? sim.corTop + 30 : sim.corBot - 30;
    for (final s in sim.squad) {
      s
        ..x = sim.player.x - 40
        ..y = sim.player.y;
    }
    sim.startBreach();
    runRaid(sim, 6, () => d.open);
    expect(d.open, isTrue);
    expect(d.barred, isFalse);
  });

  test('tripwires: one or two per raid floor on doorways, and gaps at the docks', () {
    final sim = RaidSim.raid(raidJson, seed: 5)..enableSmarts();
    for (final f in sim.floors) {
      expect(f.wires.length, inInclusiveRange(1, 2));
      for (final w in f.wires) {
        expect(f.doors.any((d) => (w.a.y - d.y).abs() < 40 && w.a.x >= d.x && w.b.x <= d.x + d.w), isTrue);
      }
    }
    final docks = RaidSim.docks(docksJson, seed: 5)..enableSmarts();
    final wires = docks.floor.wires;
    expect(wires, isNotEmpty);
    for (final w in wires) {
      expect(w.a.distTo(w.b), lessThan(180));
    }
  });

  test('tripwires: crossing one unseen alerts the floor; a seen one is safe at a walk, not at a sprint', () {
    RaidSim scene() {
      final sim = RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: 3)..enableSmarts();
      for (final s in sim.squad) {
        s.floor = 1;
      }
      final f = sim.floor;
      f.wires
        ..clear()
        ..add(Tripwire(V2(600, 450), V2(600, 480)));
      return sim;
    }

    /// Walks (or sprints) east over the wire, looking ahead or aiming back over a shoulder.
    void cross(RaidSim sim, {required bool facing, bool sprint = false}) {
      sim.player
        ..x = 540
        ..y = 465;
      for (var i = 0; i < 90 && sim.player.x < 660; i++) {
        sim.input
          ..moveX = sprint ? 1 : 0.6
          ..moveY = 0
          ..sprint = sprint
          ..aimX = facing ? 1 : -1
          ..aimY = 0
          ..aimM = facing ? 0 : 0.35
          ..touchUsed = true;
        sim.step(1 / 60);
      }
    }

    var sim = scene();
    cross(sim, facing: false);
    expect(sim.floor.wires.single.tripped, isTrue);
    expect(sim.floor.people.where((e) => e.live).every((e) => e.alert), isTrue);

    sim = scene();
    cross(sim, facing: true);
    expect(sim.floor.wires.single.seen, isTrue);
    expect(sim.floor.wires.single.tripped, isFalse);

    sim = scene();
    cross(sim, facing: true, sprint: true);
    expect(sim.floor.wires.single.tripped, isTrue);
  });

  test('raid: a team broken on a lower floor runs upstairs and waits by the stairs', () {
    final sim = RaidSim.raid(raidJson, difficulty: Difficulty.hard, seed: 3)
      ..formTeams()
      ..enableSmarts();
    final f = sim.floor;
    f.wires.clear();
    final t = sim.teams.firstWhere((t) => t.area == 0);
    final runners = t.members.where((m) => m != t.leader).cast<Suspect>().toList();
    for (final d in f.doors) {
      sim.openDoor(d);
    }
    sim.player
      ..x = 60
      ..y = 860
      ..hp = 1e6;
    sim.hurtEnemy(t.leader as Suspect, 999);
    sim.step(1 / 60);
    expect(runners.every((r) => r.upstairs), isTrue);
    runRaid(sim, 20, () => runners.every((r) => sim.floors[1].people.contains(r)));
    for (final r in runners) {
      expect(sim.floors[1].people, contains(r));
      expect(f.people, isNot(contains(r)));
      expect(r.alert, isTrue);
      expect(r.distTo(sim.arrive!), lessThan(300));
    }
    expect(sim.floors[1].alerted, isTrue);
  });

  test('bank: on the alarm a robber phones for backup; two more come in unless you stop them', () {
    var sim = BankSim.fromJson(bankJson, difficulty: Difficulty.easy, seed: 3)..enableSmarts();
    sim.raiseAlarm('test');
    final c = sim.caller!;
    expect(c.calling, isTrue);
    expect(c.vault, isFalse);
    expect(sim.callT, Smarts.callTime);
    final n = sim.robbers.length;
    sim.callT = 0.01;
    sim.step(1 / 60);
    expect(sim.robbers.length, n + Smarts.backupCount);
    expect(sim.caller, isNull);
    final fresh = sim.robbers.skip(n);
    expect(fresh.every((r) => r.alert && r.mode == RobberMode.combat && r.gun != null), isTrue);
    expect(fresh.every((r) => r.distTo(sim.exit) < 80), isTrue);

    sim = BankSim.fromJson(bankJson, difficulty: Difficulty.easy, seed: 3)..enableSmarts();
    sim.raiseAlarm('test');
    final caller = sim.caller!;
    sim.arrest(caller);
    sim.callT = 0.01;
    sim.step(1 / 60);
    expect(sim.caller, isNull);
    expect(sim.robbers.length, n, reason: 'the call was cut off');
  });

  test('swat bot still wins the raid and docks on Easy with smarter criminals', () {
    for (final (name, make) in [
      ('raid', (int s) => RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: s)),
      ('docks', (int s) => RaidSim.docks(docksJson, difficulty: Difficulty.easy, seed: s)),
    ]) {
      var wins = 0;
      final why = <String>[];
      for (var seed = 1; seed <= 10; seed++) {
        final sim = make(seed)
          ..rollFaction()
          ..formTeams()
          ..enableSmarts();
        final bot = SwatBot(sim);
        runRaid(sim, 300, () {
          bot();
          return sim.result != null;
        });
        runRaid(sim, 2);
        if (sim.result?.result == MissionResult.win) {
          wins++;
        } else {
          why.add('seed $seed: ${sim.result?.result} ${sim.endReason} left ${sim.leftInBuilding}');
        }
      }
      // ignore: avoid_print
      print('$name swat bot on easy with smarter criminals: $wins/10 wins $why');
      expect(wins, greaterThanOrEqualTo(9), reason: name);
    }
  });
}
