import 'dart:math' as math;

// Angle convention used everywhere in Grayhaven (same as the web game):
// 0 = north (up the screen), angles grow clockwise, in radians.

/// Angle from point a to point b.
double angTo(double ax, double ay, double bx, double by) => math.atan2(bx - ax, -(by - ay));

/// x component of a unit vector pointing at angle [a].
double dirX(double a) => math.sin(a);

/// y component of a unit vector pointing at angle [a] (screen y grows downward).
double dirY(double a) => -math.cos(a);

/// Wraps an angle into the range -pi..pi.
double wrapAng(double a) {
  var r = a;
  while (r > math.pi) {
    r -= 2 * math.pi;
  }
  while (r < -math.pi) {
    r += 2 * math.pi;
  }
  return r;
}

/// Clamp that matches the web game's `Math.max(lo, Math.min(hi, v))`:
/// it never throws, and returns [lo] when lo > hi.
double clampTo(double v, double lo, double hi) => math.max(lo, math.min(hi, v));
