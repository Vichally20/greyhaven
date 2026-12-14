import 'entities/character.dart';

/// Sound effects the simulation asks for. Names match the web game's `sfx()` types and
/// the files in assets/audio/sfx/. The sim queues them; the game layer plays and clears them.
/// [radio] is the walkie-talkie's static, for a message sent or coming in; [tune] is the
/// tick of the radio's dial (played by the panel, not the sim).
enum Sfx { shot, eshot, crash, hit, arrest, ping, zap, swish, alarm, radio, tune }

/// A hit the player landed, shown as a small X for [life] seconds: blue for a stun
/// (taser, baton), red if it killed, white otherwise. The kind is read from the target
/// when drawn, so a shot that kills in the same step shows red.
class HitMark {
  HitMark(this.x, this.y, this.target, {required this.stun});

  static const double life = 0.15;

  final double x, y;
  final Character target;
  final bool stun;
  double t = life;

  bool get kill => !stun && (target.dead || (target.out && target.hp <= 0));
}

/// A hit the player took, shown as a red arc pointing at where it came from for [life]
/// seconds. [fromX] / [fromY] are null when there is no shooter (a car).
class Pain {
  Pain(this.fromX, this.fromY);

  static const double life = 1;

  final double? fromX, fromY;
  double t = life;
}
