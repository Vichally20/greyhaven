import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/missions/subway.dart';

import 'raid_bot.dart';

/// The plan's performance target: the simulation under 4 ms per frame on a 3 GB Android
/// phone. This runs every mission on Hard (the most enemies and the most AI work) and
/// times each 60 Hz step on the machine running the tests.
///
/// A desktop is several times faster than a budget phone, so the step must stay well under
/// the budget here: on average under [meanBudgetMs], and 99 steps in 100 under
/// [p99BudgetMs]. The numbers are printed so a slow change shows up before it fails.
const meanBudgetMs = 1.0;
const p99BudgetMs = 4.0;

Map<String, dynamic> map(String name) =>
    jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;

/// Steps [step] for [seconds] of game time (or until [done]), timing each step in ms.
List<double> timeSteps(
  void Function(double dt) step, {
  double seconds = 90,
  bool Function()? done,
  void Function()? before,
}) {
  final ms = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < (seconds * 60).round(); i++) {
    if (done != null && done()) break;
    before?.call();
    sw
      ..reset()
      ..start();
    step(1 / 60);
    sw.stop();
    ms.add(sw.elapsedMicroseconds / 1000);
  }
  return ms;
}

void check(String name, List<double> ms) {
  final s = [...ms]..sort();
  final mean = s.reduce((a, b) => a + b) / s.length;
  final p99 = s[(s.length * 0.99).floor().clamp(0, s.length - 1)];
  // ignore: avoid_print
  print(
    '$name: ${s.length} steps, mean ${mean.toStringAsFixed(3)} ms, '
    'p99 ${p99.toStringAsFixed(3)} ms, max ${s.last.toStringAsFixed(3)} ms',
  );
  expect(mean, lessThan(meanBudgetMs), reason: '$name mean step');
  expect(p99, lessThan(p99BudgetMs), reason: '$name 99th percentile step');
}

/// One mission run to time: its step, when it is over, and an optional bot.
typedef Run = ({void Function(double) step, bool Function() done, void Function()? bot, double seconds});

/// Plays the mission once untimed, then times a fresh run. The first run lets the VM compile
/// every code path (a first alarm in the bank costs 25 ms while compiling, nothing after);
/// a release build on a phone is compiled ahead of time and never pays that.
void measure(String name, Run Function() build) {
  final warm = build();
  timeSteps(warm.step, seconds: warm.seconds, done: warm.done, before: warm.bot);
  final r = build();
  check(name, timeSteps(r.step, seconds: r.seconds, done: r.done, before: r.bot));
}

void main() {
  const hard = Difficulty.hard;

  test('standoff steps fast enough (officers and robbers fight on their own)', () {
    measure('standoff', () {
      final sim = StandoffSim.fromJson(map('standoff'), difficulty: hard, seed: 2);
      return (step: sim.step, done: () => sim.over, bot: null, seconds: 90);
    });
  });

  test('car chase steps fast enough (the menu demo drives the city)', () {
    // 22 s of the menu demo as the game runs it: when one demo ends (the truck crashes
    // and the crew bails) a new one starts, and that start is timed too. Since phase 2's
    // destructible cars a demo can end in 14 s, too few steps for a steady 99th percentile.
    final json = map('chase');
    measure('chase', () {
      var seed = 4;
      var sim = ChaseSim.fromJson(json, seed: seed, demo: true);
      void step(double dt) {
        if (sim.demoDone) sim = ChaseSim.fromJson(json, seed: ++seed, demo: true);
        sim.step(dt);
      }

      return (step: step, done: () => false, bot: null, seconds: 22);
    });
  });

  test('bank steps fast enough (the alarm brings the floor crew)', () {
    measure('bank', () {
      final sim = BankSim.fromJson(map('bank'), difficulty: hard, seed: 2);
      return (step: sim.step, done: () => sim.over, bot: null, seconds: 90);
    });
  });

  test('subway steps fast enough (the crowd walks and trains come and go)', () {
    measure('subway', () {
      final sim = SubwaySim.fromJson(map('subway'), seed: 2)..hideBulletin(); // past the opening bulletin
      return (step: sim.step, done: () => sim.over, bot: null, seconds: 90);
    });
  });

  test('raid steps fast enough (the SWAT bot plays it)', () {
    measure('raid', () {
      final sim = RaidSim.raid(map('raid'), difficulty: hard, seed: 3);
      final bot = SwatBot(sim);
      return (step: sim.step, done: () => sim.result != null, bot: () => bot(), seconds: 300);
    });
  });

  test('docks step fast enough (the SWAT bot plays them)', () {
    measure('docks', () {
      final sim = RaidSim.docks(map('docks'), difficulty: hard, seed: 3);
      final bot = SwatBot(sim);
      return (step: sim.step, done: () => sim.result != null, bot: () => bot(), seconds: 300);
    });
  });
}
