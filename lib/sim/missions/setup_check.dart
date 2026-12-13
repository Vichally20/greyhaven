import 'dart:math' as math;

import '../core/angles.dart';
import '../core/v2.dart';
import '../simulation.dart';

/// Milestone 0 check: an officer walks a circle and a patrol car drives a wider one.
/// Proves the fixed-step loop, the sprite atlases and the angle convention on a real phone.
/// Replaced by real missions from the engine-core milestone on.
class SetupCheckSim extends Simulation {
  static const centre = (x: 640.0, y: 380.0);

  final V2 officer = V2(0, 0);
  double officerAng = 0;
  final V2 car = V2(0, 0);
  double carAng = 0;

  /// Walk-cycle clock, advanced like the web game's `anim` field.
  double anim = 0;

  int steps = 0;

  SetupCheckSim() {
    step(0);
  }

  @override
  void step(double dt) {
    time += dt;
    anim += dt;
    if (dt > 0) steps++;
    // Officer: radius 140, one lap every 8 s, clockwise, facing along the path.
    final a = time / 8 * 2 * math.pi;
    officer.set(centre.x + dirX(a) * 140, centre.y + dirY(a) * 140);
    officerAng = a + math.pi / 2;
    // Car: radius 270, one lap every 5 s, counter-clockwise.
    final b = -time / 5 * 2 * math.pi;
    car.set(centre.x + dirX(b) * 270, centre.y + dirY(b) * 270);
    carAng = b - math.pi / 2;
  }

  /// Steps per second actually simulated (should read 60).
  double get stepRate => time > 0 ? steps / time : 0;

  /// Walk frame name, same timing as the web game (13 frames a second, 8-frame cycle).
  String get officerFrame => 'police/walk_${1 + (anim * 13).floor() % 8}';
}
