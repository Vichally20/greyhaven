import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/core/geometry.dart';
import 'package:grayhaven/sim/core/v2.dart';

// Expected values were produced by running the web game's own JavaScript functions.
void main() {
  const box = Box(100, 100, 200, 60);

  group('circleRectPush matches the web game', () {
    // [x, y, r, hit, resultX, resultY]
    const cases = <List<Object>>[
      [90.0, 130.0, 14.0, true, 86.0, 130.0], // touching the left side
      [150.0, 95.0, 14.0, true, 150.0, 86.0], // touching the top
      [160.0, 125.0, 14.0, true, 160.0, 86.0], // centre inside: shortest way out is up
      [120.0, 101.0, 14.0, true, 120.0, 86.0],
      [320.0, 170.0, 14.0, false, 320.0, 170.0], // clear of the corner
      [305.0, 165.0, 14.0, true, 309.8994949366117, 169.89949493661166], // corner push
    ];
    for (final c in cases) {
      test('circle at (${c[0]}, ${c[1]})', () {
        final p = V2(c[0] as double, c[1] as double);
        expect(circleRectPush(p, c[2] as double, box), c[3]);
        expect(p.x, closeTo(c[4] as double, 1e-9));
        expect(p.y, closeTo(c[5] as double, 1e-9));
      });
    }
  });

  group('segRect matches the web game', () {
    const cases = <List<Object>>[
      [0.0, 0.0, 400.0, 400.0, true],
      [0.0, 50.0, 400.0, 50.0, false],
      [150.0, 0.0, 150.0, 90.0, false],
      [150.0, 0.0, 150.0, 101.0, true],
      [50.0, 130.0, 99.0, 130.0, false],
      [300.0, 160.0, 400.0, 300.0, true], // starts exactly on a corner
    ];
    for (final c in cases) {
      test('segment ${c.take(4).toList()}', () {
        expect(segRect(c[0] as double, c[1] as double, c[2] as double, c[3] as double, box), c[4]);
      });
    }
  });

  test('pointInRect includes the edges', () {
    expect(pointInRect(100, 100, box), isTrue);
    expect(pointInRect(300, 160, box), isTrue);
    expect(pointInRect(301, 160, box), isFalse);
  });
}
