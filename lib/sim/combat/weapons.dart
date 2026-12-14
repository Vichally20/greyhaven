import 'dart:math' as math;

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

  Weapon get previous => Weapon.values[(index + Weapon.values.length - 1) % Weapon.values.length];
}

/// Firearms for the gun slot. Numbers are the web game's `FIREARMS`.
/// How the player's body moves and steadies the gun (phase 1 "Aiming and movement" of
/// the Future features plan; the web game has none of this).
abstract final class Handling {
  /// Walking speed while holding a steady aim, and while sprinting, as a share of normal.
  static const double aimSpeed = 0.6, sprintSpeed = 1.35;

  /// Seconds of steady aim to reach the tightest spread, and that spread as a share of
  /// the gun's base spread.
  static const double steadyTime = 0.5, steadySpread = 0.6;

  /// Seconds to raise any weapon after a sprint.
  static const double raiseTime = 0.25;

  /// Move-stick push that sprints.
  static const double sprintPush = 0.95;

  /// Recoil eases back with this time constant once a burst ends (about 95% in 0.3 s),
  /// and never pushes the aim further than [maxRecoil] radians.
  static const double settle = 0.1, maxRecoil = 0.1;

  /// Share of a gun's random bloom kept now that recoil follows a pattern, and its cap.
  static const double bloomShare = 0.3, maxBloom = 0.03;
}

/// The scoped rifle (phase 1 "Sniper zoom"): aiming it pulls the camera out, the sight
/// sways, and holding your breath steadies it for a few seconds.
abstract final class Scope {
  /// How much more of the map the camera shows while the scope is up (1.4 = 40% wider
  /// and taller), and the share of the gap it closes per second. Small maps cap it.
  static const double zoom = 1.4, zoomRate = 4;

  /// Sway either side in radians at rest, and its share while holding breath and while
  /// winded after running out of breath.
  static const double sway = 0.03, held = 0.15, windedShare = 1.8;

  /// Seconds of held breath from full, seconds winded after running out, and seconds to
  /// refill an empty breath.
  static const double breathTime = 3, windedTime = 1.5, refillTime = 2.5;
}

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
    recoil: [0.010, -0.006, 0.008, -0.010],
    mag: 15,
    tacReload: 1.4,
    emptyReload: 1.9,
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
    recoil: [0.003, -0.002, 0.003, -0.003],
    mag: 30,
    tacReload: 2.0,
    emptyReload: 2.6,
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
    recoil: [
      0.006,
      0.006,
      0.006,
      0.006,
      0.006,
      0.006,
      0.006,
      0.006,
      0.006,
      0.006,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
      -0.009,
    ],
    mag: 30,
    tacReload: 2.2,
    emptyReload: 2.8,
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
    blurb: 'Heavy rounds in a wooden stock. Two hits drop most targets. Goes through wood.',
    pierce: true,
    recoil: [0.030, -0.040, 0.035, -0.030],
    mag: 20,
    tacReload: 2.4,
    emptyReload: 3.0,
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
    blurb: 'One shot, one stop. Slow to work the bolt. Goes through wood. Aiming pulls your view out; hold breath to steady it.',
    pierce: true,
    recoil: [0.050],
    mag: 5,
    tacReload: 2.8,
    emptyReload: 3.6,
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
    this.pierce = false,
    required this.recoil,
    required this.mag,
    required this.tacReload,
    required this.emptyReload,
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

  /// Scoped: while aiming the camera leads 330 px and pulls out, and the sight sways
  /// (see [Scope]).
  final bool scope;

  /// Rounds go through wooden furniture (losing some damage) instead of stopping.
  final bool pierce;

  /// Recoil pattern: radians the aim is pushed after each shot of a burst (positive =
  /// clockwise, to the right when facing up), repeating. It settles once the burst ends.
  final List<double> recoil;

  /// Seconds without a shot that end a burst: the recoil starts settling and the
  /// pattern starts again from its first kick.
  double get burstGap => math.min(cool, 0.3) + 0.05;

  /// Rounds in a full magazine. Phase 1 of the Future features plan; not in the web game.
  final int mag;

  /// Reload time in seconds with a round still chambered, and from an empty magazine.
  final double tacReload, emptyReload;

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
