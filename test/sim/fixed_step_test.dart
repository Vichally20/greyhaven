import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/missions/setup_check.dart';

void main() {
  test('60 frames of 1/60 s run exactly 60 steps', () {
    final clock = FixedStep();
    var n = 0;
    for (var i = 0; i < 60; i++) {
      clock.advance(1 / 60, (_) => n++);
    }
    expect(n, 60);
  });

  test('a 120 Hz screen still simulates 60 steps a second', () {
    final clock = FixedStep();
    var n = 0;
    for (var i = 0; i < 120; i++) {
      clock.advance(1 / 120, (_) => n++);
    }
    expect(n, 60);
  });

  test('a long stall is capped instead of freezing to catch up', () {
    final clock = FixedStep();
    var n = 0;
    expect(clock.advance(2.0, (_) => n++), 5);
    expect(clock.advance(1 / 60, (_) => n++), 1); // the backlog was dropped
  });

  test('setup check sim reports 60 steps per second', () {
    final sim = SetupCheckSim();
    final clock = FixedStep();
    for (var i = 0; i < 300; i++) {
      clock.advance(1 / 60, sim.step);
    }
    expect(sim.stepRate, closeTo(60, 0.01));
    expect(sim.officerFrame, startsWith('police/walk_'));
  });
}
