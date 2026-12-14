/// Easy / Mid / Hard scale how well criminals shoot, how fast they react, how many carry
/// rifles, how willing they are to fight to the end, and (on Hard) whether they work together.
/// Numbers are the web game's `DIFFS`.
enum Difficulty {
  easy(
    label: 'Easy',
    blurb: 'Criminals react slowly, miss more and give up easily. Few carry rifles. You heal fast.',
    spread: 1.5,
    react: 1.45,
    dmg: 0.6,
    rifle: 0.15,
    lustLo: 0,
    lustHi: 0.5,
    coord: false,
    regen: 9,
    flash: 3.2,
    hear: 320,
    flashGiveUp: 0.85,
    bleedOut: 60,
    bars: [2, 1, 1],
  ),
  mid(
    label: 'Mid',
    blurb: 'A fair fight. About a third carry rifles, and some will fight rather than surrender.',
    spread: 1,
    react: 1,
    dmg: 1,
    rifle: 0.35,
    lustLo: 0.05,
    lustHi: 0.85,
    coord: false,
    regen: 6,
    flash: 2.6,
    hear: 460,
    flashGiveUp: 0.65,
    bleedOut: 40,
    bars: [3, 3, 2],
  ),
  hard(
    label: 'Hard',
    blurb:
        'Most carry rifles and shoot straight. They share what they see, hold doorways, flank and fall back as a team.',
    spread: 0.8,
    react: 0.75,
    dmg: 1.1,
    rifle: 0.55,
    lustLo: 0.3,
    lustHi: 1,
    coord: true,
    regen: 3.5,
    flash: 1.7,
    hear: 760,
    flashGiveUp: 0.4,
    bleedOut: 25,
    bars: [5, 5, 5],
  );

  const Difficulty({
    required this.label,
    required this.blurb,
    required this.spread,
    required this.react,
    required this.dmg,
    required this.rifle,
    required this.lustLo,
    required this.lustHi,
    required this.coord,
    required this.regen,
    required this.flash,
    required this.hear,
    required this.flashGiveUp,
    required this.bleedOut,
    required this.bars,
  });

  final String label;
  final String blurb;

  /// Multiplies criminals' aim spread (higher = they miss more).
  final double spread;

  /// Multiplies criminals' time to raise and aim (higher = slower).
  final double react;

  /// Multiplies criminals' bullet damage.
  final double dmg;

  /// Share of criminals who carry rifles.
  final double rifle;

  /// Range criminals' bloodlust is drawn from.
  final double lustLo, lustHi;

  /// Hard-mode teamwork: shared sightings, door ambushes, flanking, falling back.
  final bool coord;

  /// Player healing in hp per second (the standoff heals 1.2x this).
  final double regen;

  /// Seconds a flashbang stuns.
  final double flash;

  /// How far (px) criminals hear gunfire.
  final double hear;

  /// Chance a shaken criminal gives up after a flashbang or taser wears off.
  final double flashGiveUp;

  /// Seconds a downed raid teammate lasts before bleeding out.
  final double bleedOut;

  /// Menu bars: skill, numbers, teamwork.
  final List<int> bars;

  /// Saved value, same strings as the web game's `grayhaven-diff`.
  static Difficulty fromSave(String? s) =>
      Difficulty.values.firstWhere((d) => d.name == s, orElse: () => Difficulty.mid);
}
