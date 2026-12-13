/// The three weapon slots the player carries: one firearm, the taser and the baton.
enum Weapon {
  gun('Gun', 'Gun: long range'),
  taser('Taser', 'Taser: stuns from up to 16 m, then cuff them'),
  baton('Baton', 'Baton: get close and swing. 2 hits and they give up');

  const Weapon(this.label, this.tip);

  final String label;
  final String tip;

  /// Next slot, as the Q key and the weapon button cycle them.
  Weapon get next => Weapon.values[(index + 1) % Weapon.values.length];
}

/// Firearms for the gun slot. Numbers are the web game's `FIREARMS`.
enum Firearm {
  pistol(
    label: 'Pistol',
    sprite: null,
    dmg: 1,
    cool: 0.22,
    spread: 0.035,
    bloom: 0,
    speed: 950,
    range: 1330,
    aim: 230,
    blurb: 'Sidearm. Quick to raise and easy to control.',
    bars: [2, 2, 3, 2],
  ),
  carbine(
    label: 'Carbine',
    sprite: 'carbine',
    dmg: 1,
    cool: 0.11,
    spread: 0.04,
    bloom: 0.006,
    speed: 1100,
    range: 1450,
    aim: 290,
    blurb: 'Short rifle with a red dot. Fast and handy in tight rooms.',
    bars: [2, 4, 4, 3],
  ),
  assault(
    label: 'Assault rifle',
    sprite: 'assault',
    dmg: 1,
    cool: 0.075,
    spread: 0.05,
    bloom: 0.012,
    speed: 1100,
    range: 1500,
    aim: 300,
    blurb: 'Fastest fire rate. Kicks harder the longer you hold it.',
    bars: [2, 5, 2, 3],
  ),
  battle(
    label: 'Battle rifle',
    sprite: 'battle',
    dmg: 2,
    cool: 0.24,
    spread: 0.022,
    bloom: 0.004,
    speed: 1250,
    range: 1750,
    aim: 340,
    blurb: 'Heavy rounds in a wooden stock. Two hits drop most targets.',
    bars: [4, 2, 4, 4],
  ),
  sniper(
    label: 'Sniper rifle',
    sprite: 'sniper',
    dmg: 8,
    cool: 1.35,
    spread: 0.003,
    bloom: 0,
    speed: 2400,
    range: 2600,
    aim: 900,
    scope: true,
    blurb: 'One shot, one stop. Slow to work the bolt. Your view reaches further while aiming.',
    bars: [5, 1, 5, 5],
  );

  const Firearm({
    required this.label,
    required this.sprite,
    required this.dmg,
    required this.cool,
    required this.spread,
    required this.bloom,
    required this.speed,
    required this.range,
    required this.aim,
    this.scope = false,
    required this.blurb,
    required this.bars,
  });

  final String label;

  /// Sprite set name for police frames (`police/<sprite>_aim`); null = pistol frames.
  final String? sprite;

  final double dmg;

  /// Seconds between shots.
  final double cool;

  /// Base aim spread in radians, either side.
  final double spread;

  /// Spread added per shot while the trigger is held (decays 0.2 per second).
  final double bloom;

  /// Bullet speed in px per second.
  final double speed;

  /// Bullet travel in px.
  final double range;

  /// Length of the aim line in px.
  final double aim;

  /// Scoped: the camera leads 330 px while aiming.
  final bool scope;

  final String blurb;

  /// Loadout bars: power, rate, accuracy, range.
  final List<int> bars;

  /// Saved value, same strings as the web game's `grayhaven-gun`.
  static Firearm fromSave(String? s) => Firearm.values.firstWhere((g) => g.name == s, orElse: () => Firearm.pistol);
}

/// Criminal weapons: pistols fire short bursts, rifles fire longer, faster and further.
/// Numbers are the web game's `GUNS`.
enum CrimGun {
  pistol(dmg: 8, burst: 3, cycle: 0.28, spread: 0.12, aimLo: 0.6, aimHi: 1.0, range: 480),
  rifle(dmg: 8, burst: 4, cycle: 0.13, spread: 0.08, aimLo: 0.55, aimHi: 0.9, range: 640);

  const CrimGun({
    required this.dmg,
    required this.burst,
    required this.cycle,
    required this.spread,
    required this.aimLo,
    required this.aimHi,
    required this.range,
  });

  final double dmg;
  final int burst;

  /// Seconds between shots in a burst.
  final double cycle;
  final double spread;

  /// Range of seconds taken to aim before a burst (scaled by difficulty reaction).
  final double aimLo, aimHi;

  /// Px within which they open fire.
  final double range;
}

/// At or above this bloodlust a criminal fights to the end and will not surrender.
const double bloodlustFighter = 0.8;

/// Bullet speeds in px per second: the base for every gun is 950, the taser's dart 720.
const double baseBulletSpeed = 950, taserSpeed = 720;

/// The taser's reach in px (16 m at 20 px per metre).
const double taserRange = 320;
