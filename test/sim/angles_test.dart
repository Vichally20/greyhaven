import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/core/angles.dart';

void main() {
  test('angTo: 0 is north and angles grow clockwise', () {
    expect(angTo(0, 0, 0, -10), closeTo(0, 1e-12)); // straight up the screen
    expect(angTo(0, 0, 10, 0), closeTo(math.pi / 2, 1e-12)); // east
    expect(angTo(0, 0, 0, 10), closeTo(math.pi, 1e-12)); // south
    expect(angTo(0, 0, -10, 0), closeTo(-math.pi / 2, 1e-12)); // west
    expect(angTo(5, 5, 8, 1), closeTo(0.6435011087932844, 1e-12));
  });

  test('dirX and dirY point along the angle', () {
    expect(dirX(0), closeTo(0, 1e-12));
    expect(dirY(0), closeTo(-1, 1e-12));
    expect(dirX(math.pi / 2), closeTo(1, 1e-12));
  });

  test('wrapAng matches the web game', () {
    expect(wrapAng(4), closeTo(-2.2831853071795862, 1e-12));
    expect(wrapAng(-4), closeTo(2.2831853071795862, 1e-12));
    expect(wrapAng(7), closeTo(0.7168146928204138, 1e-12));
    expect(wrapAng(3.14), closeTo(3.14, 1e-12));
    expect(wrapAng(-10), closeTo(2.5663706143591725, 1e-12));
  });

  test('clampTo never throws, like Math.max(lo, Math.min(hi, v))', () {
    expect(clampTo(5, 0, 10), 5);
    expect(clampTo(-5, 0, 10), 0);
    expect(clampTo(5, 10, 0), 10);
  });
}
