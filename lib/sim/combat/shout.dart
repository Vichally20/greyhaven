import 'dart:math' as math;

import '../entities/character.dart';
import 'weapons.dart';

/// "Police! Drop it!" (phase 1 "Shout button"). A shout gives every armed criminal who
/// hears it (within [range], with a clear line to the player) one chance to give up
/// before you fire. Those who refuse turn to fight.
abstract final class Shout {
  /// Px a shout carries.
  static const double range = 420;

  /// Seconds before you can shout again.
  static const double cooldown = 4;

  /// Chance a calm criminal who has seen you complies, before bloodlust.
  static const double base = 0.4;

  /// Extra chance when they had not noticed you yet: caught off guard.
  static const double surprise = 0.3;

  /// The chance never goes above this.
  static const double maxChance = 0.95;

  /// Seconds the "POLICE! DROP IT!" bubble shows over the player.
  static const double showTime = 1.4;
}

/// The chance [e] drops their gun when shouted at. Fighters (bloodlust at or above
/// [bloodlustFighter]) never do. Calm criminals often do, more so when caught off guard
/// (not [aware] of the player yet), and their wavering (from being outnumbered,
/// surrounded or hurt) adds on top.
double shoutChance(Character e, {required bool aware}) {
  if (e.bloodlust >= bloodlustFighter) return 0;
  final calm = 1 - e.bloodlust;
  final c = Shout.base * calm + (aware ? 0 : Shout.surprise * calm) + e.wavering;
  return math.min(Shout.maxChance, c);
}
