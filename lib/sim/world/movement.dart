import 'dart:math' as math;

import '../core/angles.dart';
import '../core/geometry.dart';
import '../entities/character.dart';

/// True when nothing in [boxes] crosses the line between the two points. Missions pass
/// their vision boxes (walls, tall furniture, closed doors) for sight, or their solids for
/// a clear shot. Port of `bankSee` / `rSee` / `rShot`.
bool clearLine(double x1, double y1, double x2, double y2, List<Box> boxes) {
  for (final s in boxes) {
    if (segRect(x1, y1, x2, y2, s)) return false;
  }
  return true;
}

/// Walks [ch] straight toward (tx, ty) at [speed] px/s, facing the way it walks unless it
/// is aiming, then lets [collide] push it out of walls. Wounds and armour slow it
/// ([Character.pace]). Returns true once within 3 px
/// (and stops moving). Port of the standoff's `moveToward`.
bool moveToward(Character ch, double tx, double ty, double speed, double dt, void Function(Character) collide) {
  final dx = tx - ch.x, dy = ty - ch.y, d = math.sqrt(dx * dx + dy * dy);
  if (d < 3) {
    ch.moving = false;
    return true;
  }
  final s = math.min(d, speed * ch.pace * dt);
  ch.x += dx / d * s;
  ch.y += dy / d * s;
  ch.moving = true;
  if (!ch.aiming) ch.ang = angTo(0, 0, dx, dy);
  collide(ch);
  return false;
}

/// Walks [ch] along its A* [Character.path], dropping each waypoint within 8 px.
/// Returns true when the path is used up. Port of `followPath` / `rWalk`.
bool followPath(Character ch, double speed, double dt, void Function(Character) collide) {
  final path = ch.path;
  if (path == null || path.isEmpty) {
    ch.moving = false;
    return true;
  }
  final t = path.first, dx = t.x - ch.x, dy = t.y - ch.y, d = math.sqrt(dx * dx + dy * dy);
  if (d < 8) {
    path.removeAt(0);
    return path.isEmpty;
  }
  final s = math.min(d, speed * ch.pace * dt);
  ch.x += dx / d * s;
  ch.y += dy / d * s;
  ch.moving = true;
  if (!ch.aiming) ch.ang = angTo(0, 0, dx, dy);
  collide(ch);
  return false;
}

/// Pushes [ch] out of every box in [solids], then clamps it inside the map edges.
void collideBoxes(Character ch, List<Box> solids, double minX, double minY, double maxX, double maxY) {
  for (final s in solids) {
    circleRectPush(ch, ch.r, s);
  }
  ch.x = clampTo(ch.x, minX, maxX);
  ch.y = clampTo(ch.y, minY, maxY);
}
