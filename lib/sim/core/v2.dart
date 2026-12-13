import 'dart:math' as math;

/// A small mutable 2D vector for the simulation.
///
/// The simulation keeps its own type so that `lib/sim/` never depends on Flame
/// (Flame's Vector2 lives in the rendering layer).
class V2 {
  V2(this.x, this.y);
  V2.zero()
      : x = 0,
        y = 0;

  double x;
  double y;

  V2 copy() => V2(x, y);

  void set(double nx, double ny) {
    x = nx;
    y = ny;
  }

  double get length => math.sqrt(x * x + y * y);

  double distTo(V2 o) {
    final dx = o.x - x, dy = o.y - y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  String toString() => 'V2(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})';
}
