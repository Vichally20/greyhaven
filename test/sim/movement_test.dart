import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/core/geometry.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/world/movement.dart';
import 'package:grayhaven/sim/world/nav_grid.dart';

void main() {
  const wall = Box(300, 0, 20, 400);

  test('clearLine is blocked by any box crossing the segment', () {
    expect(clearLine(100, 100, 500, 100, [wall]), isFalse);
    expect(clearLine(100, 500, 500, 500, [wall]), isTrue);
    expect(clearLine(100, 100, 500, 100, []), isTrue);
  });

  test('moveToward walks at speed, faces the way it walks, and stops within 3 px', () {
    final ch = Character('police', Team.cop, 0, 0, 10);
    var steps = 0;
    while (!moveToward(ch, 100, 0, 120, 1 / 60, (_) {})) {
      steps++;
    }
    expect(steps, 49); // 2 px a step: after 49 steps it is 2 px short, inside the 3 px stop
    expect(ch.ang, closeTo(math.pi / 2, 1e-12)); // east
    expect(ch.moving, isFalse);
  });

  test('followPath walks an A* path around a wall without passing through it', () {
    final nav = NavGrid.build(800, 600, [wall]);
    final ch = Character('robber', Team.robber, 100, 100, 3)..path = nav.findPath(100, 100, 600, 100);
    var steps = 0;
    while (!followPath(ch, 150, 1 / 60, (c) => collideBoxes(c, [wall], 14, 14, 786, 586)) && steps < 2000) {
      steps++;
      expect(c(ch), isTrue, reason: 'inside the wall at $ch');
    }
    expect(ch.distTo(Character('x', Team.civ, 600, 100, 1)), lessThan(20));
  });
}

/// True when the character's body is clear of the wall.
bool c(Character ch) => !(ch.x > 300 - ch.r && ch.x < 320 + ch.r && ch.y < 400 + ch.r - 1);
