import '../combat/weapons.dart';
import '../core/geometry.dart';
import 'character.dart';

enum ShotKind { bullet, taser }

/// A bullet or taser dart in flight.
class Bullet {
  Bullet({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.team,
    required this.dmg,
    required this.life,
    required this.owner,
    required this.kind,
  });

  double x, y, vx, vy;
  final Team team;

  /// Damage on a hit; a round loses some going through wood.
  double dmg;

  /// Wooden obstacles this round has already gone through (each costs damage once).
  final List<Box> pierced = [];

  /// People this round has already passed close to (each suppressed once).
  final Set<Character> whizzed = {};

  /// Seconds left before it drops; set to 0 when it hits something.
  double life;
  final Character owner;
  final ShotKind kind;

  /// The player's firearm, for tracer length and width.
  Firearm? gun;
}

/// One spark particle. [color] is 0xAARRGGBB; the sim never touches dart:ui.
class Spark {
  Spark(this.x, this.y, this.vx, this.vy, this.t, this.color);

  double x, y, vx, vy;

  /// Seconds left.
  double t;
  final int color;
}

/// The message line across the top of the screen ("Robber cuffed").
class Toast {
  Toast(this.text, this.t);

  final String text;

  /// Seconds left.
  double t;
}

/// Spark colours from the web game.
abstract final class SparkColors {
  static const wall = 0xFFFFD27A;
  static const car = 0xFFFFF2B0;
  static const hit = 0xFFFFFFFF;
  static const taser = 0xFF8FD3FF;
  static const wood = 0xFFC9A26A;
}
