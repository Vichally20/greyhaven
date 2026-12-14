import 'dart:math' as math;

import '../core/geometry.dart';

/// Taking cover (phase 2 "Cover"): walk into furniture, a parked car or a container and
/// the player snaps against it. Crouched there they are hidden from anyone on the far
/// side, and its rounds stop on it; aiming leans out over it (you can shoot, and be shot);
/// the BLIND button (or F) fires over it without looking, wildly, staying hidden.
abstract final class Cover {
  /// Seconds of walking into an obstacle before you snap against it.
  static const double snapTime = 0.18;

  /// How square-on you must walk into it: the push's share along the face's normal.
  static const double snapPush = 0.7;

  /// Pushing away from the face this hard (share along its normal) leaves cover.
  static const double leavePush = 0.5;

  /// Walking speed along the cover, crouched.
  static const double crawl = 0.6;

  /// Extra spread either side, in radians, when firing blind.
  static const double blindSpread = 0.2;

  /// While you lean out, enemy rounds pass over your cover within this many px of you.
  static const double openReach = 130;

  /// Share of its damage a round keeps after going through wood.
  static const double woodKeep = 0.7;
}

/// The obstacle the player is in cover behind, and the outward normal of the face they
/// are against ((0, -1) = its top side).
class CoverHold {
  CoverHold(this.box, this.nx, this.ny);

  final Box box;
  double nx, ny;
}

/// The face of [b] nearest to (x, y): its outward normal and how far the point is from
/// the box. Null when the point is inside it.
({double nx, double ny, double d})? faceOf(Box b, double x, double y) {
  final px = x.clamp(b.x, b.right).toDouble(), py = y.clamp(b.y, b.bottom).toDouble();
  final dx = x - px, dy = y - py;
  final d = math.sqrt(dx * dx + dy * dy);
  if (d == 0) return null;
  return dx.abs() >= dy.abs() ? (nx: dx.sign, ny: 0.0, d: d) : (nx: 0.0, ny: dy.sign, d: d);
}

/// The stretch of [spot]'s face within [reach] px either side of (x, y), as two points:
/// for drawing where the player is in cover.
(double, double, double, double) coverEdge(CoverHold spot, double x, double y, double reach) {
  final b = spot.box;
  if (spot.ny != 0) {
    final fy = spot.ny < 0 ? b.y : b.bottom;
    return (math.max(b.x, x - reach), fy, math.min(b.right, x + reach), fy);
  }
  final fx = spot.nx < 0 ? b.x : b.right;
  return (fx, math.max(b.y, y - reach), fx, math.min(b.bottom, y + reach));
}
