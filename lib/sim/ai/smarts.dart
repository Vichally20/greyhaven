import '../core/v2.dart';

/// Numbers for phase 3 "Smarter criminals": human shields (bank, raid), barricades (raid),
/// tripwires (raid, docks), running upstairs (raid) and the backup call (bank).
class Smarts {
  Smarts._();

  // ---- human shields
  /// A fighting criminal grabs a kneeling hostage within this many px...
  static const double grabReach = 80;

  /// ...while you are in sight within this range, with this chance per second (once each).
  static const double grabSight = 380, grabChance = 0.6;

  /// The hostage is held this far in front, and they back away from you at this pace.
  static const double holdGap = 18, backPace = 45;

  /// They stop backing off once you are this far away.
  static const double backTo = 460;

  // ---- barricades
  /// Seconds to push furniture against a door, and kicks it then takes alone.
  static const double barTime = 3;
  static const int bars = 3;

  /// How far inside the room they stand to do it.
  static const double barInside = 34;

  // ---- tripwires
  /// You see a wire within this range when facing within [wireFace] rad of it;
  /// a squad mate sees one within [wireSquad] px, any way they face.
  static const double wireSee = 90, wireFace = 1.05, wireSquad = 120;

  /// Crossing: within this many px of the wire.
  static const double wireCross = 10;

  // ---- unpredictable civilians
  /// Chance a hostage bolts when a gun goes off within [panicRange] px, or when freed:
  /// Easy, Mid, Hard.
  static const List<double> panicChance = [0.1, 0.2, 0.3];
  static const double panicRange = 250, panicTime = 3, panicSpeed = 170;

  /// Seconds after a scare before the same hostage can panic again.
  static const double calmTime = 4;

  /// Chance a freed hostage freezes until you shout, or a commuter ignores "Freeze!".
  static const double freezeChance = 0.2, ignoreChance = 0.2;

  /// An accomplice holds their gun on you this long before they fire, backing off while you
  /// are within [backOff] px. A shout makes them fire at once, and so does coming within
  /// [unmaskNear] px once the first [unmaskGrace] s (freeing them means touching them) are up.
  static const double unmaskTime = 2.5, unmaskNear = 40, unmaskGrace = 0.6, backOff = 150;

  /// Subway: commuters this close to Kane when he bolts run for the nearest exit.
  static const double crowdPanicRange = 200;

  // ---- backup call
  /// Seconds the call takes, and how many come.
  static const double callTime = 40;
  static const int backupCount = 2;
}

/// A tripwire across a doorway (raid) or a gap between containers (docks). Crossing it
/// unseen, or at a sprint, rattles the cans and alerts the whole floor.
class Tripwire {
  Tripwire(this.a, this.b);

  final V2 a, b;

  /// Seen by you or Bravo: safe to step over at a walk. [called] once a mate has said so.
  bool seen = false, called = false, tripped = false;

  V2 get mid => V2((a.x + b.x) / 2, (a.y + b.y) / 2);
}
