/// Seeded random numbers (mulberry32), so a mission replays identically from the same seed.
/// Tests use fixed seeds; the game seeds from the clock.
///
/// Gives the same sequence as the JavaScript mulberry32 for the same seed.
class Rng {
  Rng([int seed = 0x2545F491]) : _a = seed & _mask;

  static const int _mask = 0xFFFFFFFF;
  int _a;

  static int _imul(int a, int b) => (a * b) & _mask;

  /// Next value in [0, 1).
  double next() {
    _a = (_a + 0x6D2B79F5) & _mask;
    var t = _imul(_a ^ (_a >>> 15), 1 | _a);
    t = ((t + _imul(t ^ (t >>> 7), 61 | t)) & _mask) ^ t;
    return ((t ^ (t >>> 14)) & _mask) / 4294967296.0;
  }

  /// Value in [a, b). Same as the web game's `rand(a, b)`.
  double range(double a, double b) => a + next() * (b - a);

  /// True with probability [p].
  bool chance(double p) => next() < p;

  /// A random element. Same as the web game's `pick(list)`.
  T pick<T>(List<T> list) => list[(next() * list.length).floor()];
}
