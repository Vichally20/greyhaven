import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/raid.dart';

import 'raid_bot.dart';

/// Bots for Ash Bay docks, which runs on the raid engine.
void main() {
  final json = jsonDecode(File('assets/maps/docks.json').readAsStringSync()) as Map<String, dynamic>;

  RaidSim docks({Difficulty d = Difficulty.mid, int seed = 3}) => RaidSim.docks(json, difficulty: d, seed: seed);

  test('the yard: ten suspects, Dutch Kovač at the trucks, two dock workers, Bravo at Gate 3', () {
    final sim = docks();
    expect(sim.docks, isTrue);
    expect(sim.floors.length, 1);
    expect(sim.allEnemies.length, 10);
    final d = sim.dutch!;
    expect(d.name, 'Dutch Kovač');
    expect(d.maxhp, 6);
    expect(d.bloodlust, lessThanOrEqualTo(0.45));
    expect(sim.allCivs.length, 2);
    expect(sim.floor.walls.where((w) => w.color != null).length, 28);
    expect((sim.player.x, sim.player.y), (190, 1320));
    expect(sim.squad.map((s) => (s.x, s.y)), [(150, 1360), (180, 1360), (210, 1360)]);
    expect(sim.stair, isNull);
    sim.changeFloor(1);
    expect(sim.fadeTo, isNull, reason: 'no stairs on the docks');
  });

  test('an idle minute at the gate: nobody spots you', () {
    final sim = docks(seed: 9);
    runRaid(sim, 60);
    expect(sim.over, isFalse);
    expect(sim.allEnemies.where((e) => e.alert), isEmpty);
    expect(sim.dutch!.fleeing, isFalse);
  });

  test('Kovač runs for the launch once the shooting has gone on 9 s, and gets away if nobody stops him', () {
    final sim = docks();
    final d = sim.dutch!;
    d.alert = true;
    runRaid(sim, 8.9);
    expect(d.fleeing, isFalse);
    runRaid(sim, 0.3);
    expect(d.fleeing, isTrue);
    runRaid(sim, 60, () => sim.over);
    expect(sim.dutchGone, isTrue);
    expect(sim.endReason, 'dutch');
    runRaid(sim, 2);
    final r = sim.result!;
    expect(r.result, MissionResult.escaped);
    expect(r.title, 'Dutch Kovač reached the launch and slipped away');
    expect(Map.fromEntries(r.rows.map((e) => MapEntry(e.$1, e.$2)))['Kovač'], 'Escaped');
  });

  test('wounding Kovač sends him running at once', () {
    final sim = docks();
    final d = sim.dutch!;
    d.alert = true;
    sim.hurtEnemy(d, 1);
    runRaid(sim, 0.1);
    expect(d.fleeing, isTrue);
    expect(d.path, isNotNull);
  });

  test('cut him off: catch a running Kovač and cuff him', () {
    final sim = docks();
    final d = sim.dutch!;
    d.alert = true;
    sim.hurtEnemy(d, 1);
    runRaid(sim, 0.1);
    // wait for him by the boat
    sim.player
      ..x = sim.boat!.x + 60
      ..y = sim.boat!.y + 40;
    // just you: Bravo would shoot him on sight
    for (final s in sim.squad) {
      s.floor = 9;
    }
    runRaid(sim, 40, () => d.distTo(sim.player) < 120 || sim.over);
    expect(sim.over, isFalse);
    d.stun = 2;
    d.flashed = false;
    final w = Walker(sim);
    runRaid(sim, 3, () => d.cuffed || w.step(d.x, d.y, 2));
    runRaid(sim, 0.1);
    expect(d.cuffed, isTrue);
    expect(sim.dutchGone, isFalse);
  });

  test('freed dock workers head for Gate 3', () {
    final sim = docks();
    for (final e in sim.allEnemies) {
      e.dead = true;
    }
    final c = sim.floor.civs.first;
    sim.player
      ..x = c.x
      ..y = c.y + 24;
    runRaid(sim, 0.1);
    expect(c.state, CivState.flee);
    runRaid(sim, 40, () => c.state == CivState.safe);
    expect(c.distTo(sim.exit), lessThan(20));
  });

  test('swat bot: clears the yard and stops Kovač', () {
    var wins = 0;
    final why = <String>[];
    for (var seed = 1; seed <= 10; seed++) {
      final sim = docks(d: Difficulty.easy, seed: seed);
      final bot = SwatBot(sim);
      runRaid(sim, 300, () {
        bot();
        return sim.result != null;
      });
      runRaid(sim, 2);
      final r = sim.result;
      if (r?.result == MissionResult.win) {
        wins++;
        expect(r!.eyebrow, 'DOCKS SECURE');
        expect(['Dead', 'Arrested'], contains(Map.fromEntries(r.rows.map((e) => MapEntry(e.$1, e.$2)))['Kovač']));
      } else {
        why.add('seed $seed: ${r?.result} ${sim.endReason} left ${sim.leftInBuilding}');
      }
    }
    // ignore: avoid_print
    print('docks swat bot on easy: $wins/10 wins');
    expect(wins, greaterThanOrEqualTo(7), reason: why.join('\n'));
  });

  test('radio lines name the docks, not the building', () {
    final sim = docks();
    final e = sim.allEnemies.firstWhere((e) => !e.dutch);
    sim.hurtEnemy(e, 10);
    expect(sim.msg!.text, contains('on the docks'));
    expect(V2(sim.exit.x, sim.exit.y).distTo(V2(180, 1350)), 0);
  });
}
