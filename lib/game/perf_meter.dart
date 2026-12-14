import 'package:flutter/foundation.dart';

/// Frame and simulation timing for profiling on a phone, off unless the app is built with
/// `--dart-define=GH_PERF=true` (see the README). The plan's target is 60 fps on a 3 GB
/// Android phone with the simulation under 4 ms per frame.
class PerfMeter {
  static const bool enabled = bool.fromEnvironment('GH_PERF');

  /// The readout, refreshed twice a second: fps, worst frame, sim time per frame.
  final ValueNotifier<String> text = ValueNotifier('');

  final Stopwatch _sw = Stopwatch();
  double _acc = 0, _worstFrame = 0, _simTotal = 0, _simWorst = 0;
  int _frames = 0;

  /// Runs [simWork] (the frame's fixed steps) and records how long it took.
  void timeSim(void Function() simWork) {
    _sw
      ..reset()
      ..start();
    simWork();
    _sw.stop();
    final ms = _sw.elapsedMicroseconds / 1000;
    _simTotal += ms;
    if (ms > _simWorst) _simWorst = ms;
  }

  /// Called once per frame with the frame's dt in seconds.
  void frame(double dt) {
    _frames++;
    _acc += dt;
    if (dt * 1000 > _worstFrame) _worstFrame = dt * 1000;
    if (_acc < 0.5) return;
    text.value =
        '${(_frames / _acc).toStringAsFixed(0)} fps · worst frame ${_worstFrame.toStringAsFixed(1)} ms · '
        'sim ${(_simTotal / _frames).toStringAsFixed(2)} ms (max ${_simWorst.toStringAsFixed(2)})';
    _acc = _worstFrame = _simTotal = _simWorst = 0;
    _frames = 0;
  }
}
