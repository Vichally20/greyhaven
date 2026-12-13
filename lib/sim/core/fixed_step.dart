/// Runs the simulation in fixed steps (60 per second by default) no matter how fast the
/// phone renders. Physics, AI timers and difficulty numbers then behave the same on every
/// device and in tests.
class FixedStep {
  FixedStep({this.step = 1 / 60, this.maxStepsPerFrame = 5});

  /// Length of one simulation step, in seconds.
  final double step;

  /// Cap on steps per rendered frame. If the phone stalls (an incoming call, a GC pause),
  /// the backlog beyond this is dropped instead of freezing the game to catch up.
  final int maxStepsPerFrame;

  double _acc = 0;

  /// Total steps run so far.
  int ticks = 0;

  /// Feeds real elapsed time [dt] and calls [tick] once per whole step.
  /// Returns how many steps ran.
  int advance(double dt, void Function(double step) tick) {
    if (dt <= 0) return 0;
    _acc += dt;
    var n = 0;
    // The small epsilon stops float rounding from turning one step into zero then two.
    while (_acc + 1e-9 >= step && n < maxStepsPerFrame) {
      tick(step);
      _acc -= step;
      n++;
      ticks++;
    }
    if (n == maxStepsPerFrame && _acc >= step) _acc = 0;
    if (_acc < 0) _acc = 0;
    return n;
  }

  /// How far (0..1) the clock is into the next step; for smoothing drawn positions.
  double get alpha => _acc / step;

  void reset() {
    _acc = 0;
    ticks = 0;
  }
}
