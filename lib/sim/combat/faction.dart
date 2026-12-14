import '../config/difficulty.dart';

/// Who the criminals in a scene are (phase 2 "Criminal skill tiers", built as factions at
/// the user's request). Each scene rolls one faction for its whole crew from the
/// difficulty's mix; its numbers scale each criminal on top of Easy / Mid / Hard.
/// [none] is the plain crew from before factions: tests and the menu demo use it.
enum Faction {
  none(label: 'Crew', crew: 'The crew', one: false),
  street(
    label: 'Street crew',
    crew: 'A street crew',
    one: true,
    hp: 0.8,
    spread: 1.3,
    react: 1.25,
    lust: -0.2,
    pinAt: 0.4,
    pistols: true,
  ),
  veteran(
    label: 'Veteran robbers',
    crew: 'Veteran robbers',
    one: false,
    spread: 0.9,
    react: 0.9,
    pause: 0.75,
    giveUpHalf: true,
  ),
  cartel(
    label: 'Cartel',
    crew: 'Cartel gunmen',
    one: false,
    hp: 1.1,
    react: 0.95,
    lust: 0.15,
    moreRifles: 0.2,
    burst: 2,
  ),
  cult(label: 'Supremacist cult', crew: 'Cult members', one: false, spread: 1.15, lust: 0.4, pinAt: 0.8, charge: true),
  mercs(
    label: 'Mercenaries',
    crew: 'Mercenaries',
    one: false,
    hp: 1.25,
    spread: 0.75,
    react: 0.75,
    lust: 0.1,
    pinAt: 0.95,
    rifles: true,
    plates: 1,
    teamwork: true,
  ),
  terror(
    label: 'Terrorist cell',
    crew: 'A terrorist cell',
    one: true,
    hp: 1.1,
    spread: 0.9,
    react: 0.85,
    lust: 0.35,
    pinAt: 0.8,
    rifles: true,
    neverGiveUp: true,
  );

  const Faction({
    required this.label,
    required this.crew,
    required this.one,
    this.hp = 1,
    this.spread = 1,
    this.react = 1,
    this.lust = 0,
    this.pinAt = 0.6,
    this.pause = 1,
    this.burst = 0,
    this.moreRifles = 0,
    this.pistols = false,
    this.rifles = false,
    this.plates = 0,
    this.teamwork = false,
    this.giveUpHalf = false,
    this.charge = false,
    this.neverGiveUp = false,
  });

  /// Name on the end screen.
  final String label;

  /// Name in the opening message, and whether it takes a singular verb ([one]).
  final String crew;
  final bool one;

  /// Multiply health, aim spread and time to aim.
  final double hp, spread, react;

  /// Added to each criminal's will to fight (bloodlust).
  final double lust;

  /// Suppression at which they are pinned (the plain crew: Suppress.pin, 0.6).
  final double pinAt;

  /// Multiplies the pause to reload and re-aim between bursts.
  final double pause;

  /// Extra rounds in each burst.
  final int burst;

  /// Extra share of rifles on top of the difficulty's.
  final double moreRifles;

  /// Everyone carries a pistol ([pistols]) or a rifle ([rifles]).
  final bool pistols, rifles;

  /// Armour plates each.
  final int plates;

  /// Hard-mode teamwork (shared sightings, flanking, falling back) on any difficulty.
  final bool teamwork;

  /// Much likelier to give up once half the crew is down.
  final bool giveUpHalf;

  /// A wounded member stops taking cover and charges you.
  final bool charge;

  /// Never surrenders.
  final bool neverGiveUp;

  /// "[crew] hold(s) [what]", for the opening message.
  String holds(String what) => '$crew ${one ? 'holds' : 'hold'} $what';

  /// "[crew] is/are [what]".
  String are(String what) => '$crew ${one ? 'is' : 'are'} $what';

  /// Percent chances of each faction, per difficulty, in [rollable] order.
  static const Map<Difficulty, List<int>> mix = {
    Difficulty.easy: [50, 30, 10, 10, 0, 0],
    Difficulty.mid: [15, 25, 20, 20, 10, 10],
    Difficulty.hard: [0, 15, 20, 20, 25, 20],
  };

  static const List<Faction> rollable = [street, veteran, cartel, cult, mercs, terror];

  /// The faction for a roll [r] in [0, 1) on [d].
  static Faction roll(Difficulty d, double r) {
    var at = r * 100;
    final m = mix[d]!;
    for (var i = 0; i < m.length; i++) {
      if (at < m[i]) return rollable[i];
      at -= m[i];
    }
    return rollable[m.lastIndexWhere((p) => p > 0)];
  }
}
