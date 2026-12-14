/// Wounds and armour (phase 2 "Wounds and armour"). The view is top-down, so where a round
/// lands is rolled: legs, arms or body. A leg wound slows you, an arm wound spoils your aim
/// and your reloads; armour plates take most of a body hit until they break; a bandage
/// clears your wounds.
abstract final class Wounds {
  /// Shares of gun hits that land in the legs and in the arms; the rest hit the body.
  static const double legShare = 0.2, armShare = 0.2;

  /// Speed with a leg wound: the player, everyone else. The player cannot sprint on it.
  static const double playerLegPace = 0.7, legPace = 0.6;

  /// Extra spread either side, in radians, with an arm wound: the player, criminals.
  static const double armSpread = 0.05, crimArmSpread = 0.12;

  /// Reloads take this many times as long with an arm wound.
  static const double armReload = 1.4;

  /// Share of a body hit a plate takes, and the damage it soaks before it breaks.
  static const double plateSoak = 0.6, plateHold = 40;

  /// Bandages carried each scene, seconds held still to put one on, health it gives back.
  static const int bandages = 2;
  static const double bandageTime = 2, bandageHeal = 20;
}

/// Where a gun round hit someone.
enum HitPlace { body, leg, arm }

/// The armour picked in the loadout: plates worn, and the speed it leaves you.
enum Armour {
  none('None', 0, 1, 'Full speed, no plates.'),
  light('Light', 1, 1, 'One plate: it takes most of a body hit until it has soaked 40 damage.'),
  heavy('Heavy', 2, 0.9, 'Two plates, but you move 10% slower.');

  const Armour(this.label, this.plates, this.pace, this.blurb);

  final String label, blurb;
  final int plates;
  final double pace;

  static Armour fromSave(String? name) => values.firstWhere((a) => a.name == name, orElse: () => Armour.none);
}
