import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/core/geometry.dart';
import 'package:grayhaven/sim/world/nav_grid.dart';

// Expected values come from running the web game's own buildNav / findPath / navLine /
// nearestFree (lines 2268-2318 of grayhaven_web.html) in Node on this same map.
void main() {
  const solids = [
    Box(300, 0, 20, 900),
    Box(700, 340, 20, 900),
    Box(1000, 200, 600, 40),
    Box(1000, 600, 40, 640),
    Box(1200, 900, 300, 100),
    // a closed ring: free cells inside that nothing can reach
    Box(1700, 40, 200, 20),
    Box(1700, 160, 200, 20),
    Box(1700, 40, 20, 140),
    Box(1880, 40, 20, 140),
    Box(900, 1160, 1100, 80),
  ];

  NavGrid build() {
    final nav = NavGrid.build(2000, 1240, solids);
    // the bank keeps its front door walkable the same way
    nav.clear(47, 52, nav.gh - 3, nav.gh - 1);
    return nav;
  }

  test('grid size and free cell count match', () {
    final nav = build();
    expect(nav.gw, 100);
    expect(nav.gh, 62);
    expect(nav.grid.where((c) => c == 0).length, 5213);
  });

  group('findPath matches the web game', () {
    const cases = <(List<double>, List<List<double>>)>[
      ([100, 100, 1900, 1100], [[270, 930], [350, 930], [670, 310], [1190, 390], [1910, 1110]]),
      ([50, 1200, 1500, 500], [[470, 810], [670, 310], [1430, 430], [1510, 510]]),
      // starts inside a solid: walks out from the nearest free cell
      ([1300, 950, 200, 300], [[1230, 850], [1030, 530], [730, 310], [670, 310], [350, 930], [270, 930], [210, 310]]),
      ([1550, 950, 200, 300], [[1510, 850], [730, 310], [670, 310], [350, 930], [270, 930], [210, 310]]),
      ([100, 100, 1800, 110], []), // target sealed inside the ring
      ([960, 1230, 960, 1100], []),
      ([500, 500, 520, 520], [[530, 530]]),
    ];
    for (final (q, expected) in cases) {
      test('from (${q[0]}, ${q[1]}) to (${q[2]}, ${q[3]})', () {
        final path = build().findPath(q[0], q[1], q[2], q[3]);
        expect([for (final p in path) [p.x, p.y]], expected);
      });
    }
  });

  test('lineClear matches navLine', () {
    final nav = build();
    expect(nav.lineClear(100, 100, 280, 100), isFalse);
    expect(nav.lineClear(100, 100, 400, 100), isFalse);
    expect(nav.lineClear(290, 500, 290, 500), isFalse); // zero length is never clear
    expect(nav.lineClear(960, 1225, 1010, 1225), isTrue);
  });

  test('nearestFree matches', () {
    final nav = build();
    expect(nav.nearestFree(15, 5), (13, 3));
    expect(nav.nearestFree(62, 47), (58, 43));
    expect(nav.nearestFree(87, 4), (87, 4));
    expect(nav.nearestFree(48, 61), (48, 61));
  });
}
