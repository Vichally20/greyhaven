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

  /// How much of the world the view shows, as a multiple of [viewW] x [viewH]: 1 normally,
  /// more while a scope pulls the camera out.
  double zoom = 1;

  /// The view's size in world px.
  double get w => viewW * zoom;
  double get h => viewH * zoom;

  /// Moves toward the player at (px, py) facing [ang], [lead] px ahead (70% of that
  /// vertically), clamped to [minX]..[maxX] and [minY]..[maxY], closing [rate] of the gap
  /// per second. The limits are for an unzoomed view; [zoomTo] eases [zoom] toward that
  /// value (no further than the limits leave room for), keeping the view's centre still.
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
    double zoomTo = 1,
    double zoomRate = 4,
  }) {
    // a small map caps the zoom: the view may not grow past its edges
    final room = math.min(1 + (maxX - minX) / viewW, 1 + (maxY - minY) / viewH);
    final zt = clampTo(zoomTo, 1, math.max(1.0, room));
    if (zoom != zt) {
      final was = zoom;
      zoom += (zt - zoom) * math.min(1.0, zoomRate * dt);
      if ((zoom - zt).abs() < 1e-3) zoom = zt;
      x -= (zoom - was) * viewW / 2;
      y -= (zoom - was) * viewH / 2;
    }
    // the far limits move in as the view grows
    final hiX = maxX - (w - viewW), hiY = maxY - (h - viewH);
    final tx = clampTo(px - w / 2 + dirX(ang) * lead, minX, hiX);
    final ty = clampTo(py - h / 2 + dirY(ang) * lead * 0.7, minY, hiY);
    final k = math.min(1.0, rate * dt);
    x += (tx - x) * k;
    y += (ty - y) * k;
    if (zoom > 1) {
      x = clampTo(x, minX, hiX);
      y = clampTo(y, minY, hiY);
    }
  }
}
