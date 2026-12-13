import 'dart:math' as math;

import 'angles.dart';
import 'v2.dart';

/// Axis-aligned rectangle: walls, furniture, containers, closed doors.
class Box {
  const Box(this.x, this.y, this.w, this.h);

  final double x;
  final double y;
  final double w;
  final double h;

  double get right => x + w;
  double get bottom => y + h;

  @override
  String toString() => 'Box($x, $y, $w, $h)';
}

/// Pushes circle [c] (radius [r]) out of [rect]. Returns true if they overlapped.
/// Line-for-line port of the web game's `circleRectPush`.
bool circleRectPush(V2 c, double r, Box rect) {
  final nx = clampTo(c.x, rect.x, rect.right), ny = clampTo(c.y, rect.y, rect.bottom);
  final dx = c.x - nx, dy = c.y - ny;
  final d2 = dx * dx + dy * dy;
  if (d2 >= r * r) return false;
  if (d2 == 0) {
    // Centre inside the box: push out the shortest way.
    final l = c.x - rect.x, rr = rect.right - c.x, t = c.y - rect.y, b = rect.bottom - c.y;
    final m = math.min(math.min(l, rr), math.min(t, b));
    if (m == l) {
      c.x = rect.x - r;
    } else if (m == rr) {
      c.x = rect.right + r;
    } else if (m == t) {
      c.y = rect.y - r;
    } else {
      c.y = rect.bottom + r;
    }
    return true;
  }
  final d = math.sqrt(d2);
  c.x = nx + dx / d * r;
  c.y = ny + dy / d * r;
  return true;
}

/// True when the point is inside (or on the edge of) [r].
bool pointInRect(double x, double y, Box r) => x >= r.x && x <= r.right && y >= r.y && y <= r.bottom;

/// True when the segment (x1, y1)-(x2, y2) touches [r] (Liang-Barsky clipping).
/// Used for line of sight and clear shots. Port of the web game's `segRect`.
bool segRect(double x1, double y1, double x2, double y2, Box r) {
  var t0 = 0.0, t1 = 1.0;
  final dx = x2 - x1, dy = y2 - y1;
  final ps = [-dx, dx, -dy, dy];
  final qs = [x1 - r.x, r.right - x1, y1 - r.y, r.bottom - y1];
  for (var i = 0; i < 4; i++) {
    final p = ps[i], q = qs[i];
    if (p == 0) {
      if (q < 0) return false;
    } else {
      final t = q / p;
      if (p < 0) {
        if (t > t1) return false;
        if (t > t0) t0 = t;
      } else {
        if (t < t0) return false;
        if (t < t1) t1 = t;
      }
    }
  }
  return true;
}
