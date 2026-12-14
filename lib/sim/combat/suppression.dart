import 'dart:math' as math;

/// Suppression (phase 2 "Suppression"): a round that passes close to someone on the other
/// side without hitting them builds up their suppression (0..1), which fades once the
/// rounds stop. It shakes your screen and spoils your aim; criminals past [pin] duck: they
/// hold still and hold their fire, and shoot worse while it fades; squad mates move up
/// on a pinned suspect.
abstract final class Suppress {
  /// A round passing within this many px (and not hitting) is a near miss.
  static const double radius = 56;

  /// Suppression from one near miss; heavy rounds (2 damage or more) count [heavy] x.
  static const double gain = 0.22, heavy = 1.6;

  /// Seconds after the last near miss before it starts to fade, and how fast it fades
  /// per second.
  static const double hold = 0.5, decay = 0.6;

  /// Criminals at or above this duck and hold their fire.
  static const double pin = 0.6;

  /// Extra spread either side, in radians, at full suppression: the player, criminals.
  static const double aimSpread = 0.07, crimSpread = 0.16;

  /// Share of the suppression the player takes while crouched in cover.
  static const double coverShare = 0.5;

  /// Screen shake in px at full suppression (drawn by the game layer).
  static const double shake = 7;

  /// Squad mates close in on a pinned suspect until this near.
  static const double moveUpTo = 150;
}

/// Distance from (px, py) to the segment (ax, ay)-(bx, by).
double segDist(double px, double py, double ax, double ay, double bx, double by) =>
    segClosest(px, py, ax, ay, bx, by).d;

/// How far (px, py) is from the segment (ax, ay)-(bx, by), and where along it (0..1) the
/// nearest point is: 1 means the far end, so something moving along it is still closing in.
({double d, double t}) segClosest(double px, double py, double ax, double ay, double bx, double by) {
  final dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy;
  var t = l2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / l2;
  t = t.clamp(0.0, 1.0);
  final cx = ax + dx * t - px, cy = ay + dy * t - py;
  return (d: math.sqrt(cx * cx + cy * cy), t: t);
}
