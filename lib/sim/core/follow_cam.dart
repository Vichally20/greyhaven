import 'dart:math' as math;

import 'angles.dart';

/// Logical view size, same as the web game: 1280 x 720, letterboxed on any screen.
const double viewW = 1280, viewH = 720;

/// Camera for maps bigger than the screen: eases toward the player, leaning the way they
/// aim, and stays inside the map. Port of the bank / subway / raid camera code.
///
/// It lives in the sim because the player's mouse aim depends on where it is.
class FollowCam {
  FollowCam(this.x, this.y);

  /// Top-left of the view in world px.
  double x, y;

  /// Moves toward the player at (px, py) facing [ang], [lead] px ahead (70% of that
  /// vertically), clamped to [minX]..[maxX] and [minY]..[maxY], closing [rate] of the gap
  /// per second.
  void follow(
    double px,
    double py,
    double ang,
    double lead,
    double dt, {
    required double minX,
    required double maxX,
    required double minY,
    required double maxY,
    double rate = 5,
  }) {
    final tx = clampTo(px - viewW / 2 + dirX(ang) * lead, minX, maxX);
    final ty = clampTo(py - viewH / 2 + dirY(ang) * lead * 0.7, minY, maxY);
    final k = math.min(1.0, rate * dt);
    x += (tx - x) * k;
    y += (ty - y) * k;
  }
}
