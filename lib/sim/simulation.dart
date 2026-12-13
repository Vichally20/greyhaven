/// Every mission's game logic implements this. It is pure Dart: no Flutter, no Flame.
/// The Flame layer calls [step] at a fixed 60 Hz and reads the state to draw it.
abstract class Simulation {
  /// Seconds of game time simulated so far.
  double time = 0;

  /// Advances the game by exactly [dt] seconds (one fixed step).
  void step(double dt);
}
