import 'dart:math' as math;

import '../combat/weapons.dart';
import '../combat/combat_sim.dart';
import '../combat/shout.dart';
import '../entities/character.dart';
import '../input.dart';
import 'mission_stats.dart';

/// A combat mission with a player on foot: every mission except the setup check.
/// Holds the player, the input the game layer fills in before each step, and the
/// end-screen result.
abstract class PlayerSim extends CombatSim {
  PlayerSim({super.difficulty, super.firearm, super.seed});

  late final Character player;

  /// Filled by the game layer before each step.
  final PlayerInput input = PlayerInput();

  /// Set when the mission ends, for the end screen.
  MissionStats? result;

  /// Reads the one-shot weapon and reload requests from [input] and advances a reload.
  void handleWeaponInput(double dt) {
    final sel = input.selectWeapon;
    if (sel != null) {
      setWeapon(player, sel);
    } else if (input.cycleWeapon) {
      setWeapon(player, player.weapon.next);
    }
    if (input.reload) reload(player);
    tickAmmo(dt);
    // recoil eases back once the burst is over
    final p = player;
    if (p.recoil != 0 && time - (p.lastShotT ?? -9) > firearm.burstGap) {
      p.recoil *= math.exp(-dt / Handling.settle);
      if (p.recoil.abs() < 1e-4) p.recoil = 0;
    }
    tickScope(dt);
    shoutCool = math.max(0, shoutCool - dt);
    shoutT = math.max(0, shoutT - dt);
    if (input.shout && canShout && !p.out && shoutCool <= 0) shout();
  }

  // ------------------------------------------------------------------ shout

  /// Seconds before the next shout, and left of the "POLICE! DROP IT!" bubble.
  double shoutCool = 0, shoutT = 0;

  /// Times the player has shouted.
  int shouts = 0;

  /// Criminals the player hit with a gun after they had given up (each counted once):
  /// unauthorized force.
  final Set<Character> abused = {};
  int get unauthorized => abused.length;

  /// Missions with armed criminals to shout at say true (not the subway).
  bool get canShout => false;

  /// The armed, free criminals who hear a shout now (within [Shout.range], with a clear
  /// line to the player), each with whether they already knew the player was there.
  List<(Character, bool aware)> hearShout() => const [];

  /// [e] heard the shout and gave up.
  void complied(Character e) {}

  /// [e] heard the shout and refused; they turn to fight.
  void defied(Character e) {}

  /// "Police! Drop it!": every criminal who hears gets one chance to give up
  /// ([shoutChance]); the rest turn to fight. Then [Shout.cooldown] s before the next.
  void shout() {
    shoutCool = Shout.cooldown;
    shoutT = Shout.showTime;
    shouts++;
    final heard = hearShout();
    var gave = 0;
    for (final (e, aware) in heard) {
      if (rng.next() < shoutChance(e, aware: aware)) {
        complied(e);
        gave++;
      } else {
        defied(e);
      }
    }
    if (heard.isNotEmpty && gave == 0) toast(heard.length == 1 ? 'They did not drop the gun' : 'Nobody dropped their gun', 1.4);
  }

  /// A gun round from the player hit [e], who had already given up: unauthorized force.
  /// Counted once per person, with a warning. The mission still applies the damage.
  void noteUnauthorized(Character e) {
    if (abused.add(e)) toast('Unauthorized force: they had surrendered', 2.2);
  }

  /// True while the player aims a scoped rifle: the camera pulls out and the sight sways.
  bool get scoped {
    final p = player;
    return firearm.scope && p.weapon == Weapon.gun && p.aiming && !p.out;
  }

  /// How far the camera should pull out now: [Scope.zoom] while [scoped], else 1.
  double get scopeZoom => scoped ? Scope.zoom : 1;

  /// Breath left for steadying the scope, 1 = full.
  double breath = 1;

  /// Seconds left winded after running out of breath: the sway is worse and the breath
  /// cannot be held again until it is over.
  double windedT = 0;

  /// True while the player is holding their breath this step.
  bool holdingBreath = false;

  /// Clock for the sway's slow figure-of-eight.
  double _swayT = 0;

  /// Moves the scope's sway and the breath. Holding breath (the button or Shift) while
  /// scoped calms the sway to [Scope.held] for up to [Scope.breathTime] s; running out
  /// leaves you winded for [Scope.windedTime] s with the sway at [Scope.windedShare].
  void tickScope(double dt) {
    final p = player;
    windedT = math.max(0, windedT - dt);
    holdingBreath = scoped && input.holdBreath && breath > 0 && windedT <= 0;
    if (holdingBreath) {
      breath = math.max(0, breath - dt / Scope.breathTime);
      if (breath <= 0) windedT = Scope.windedTime;
    } else if (windedT <= 0) {
      breath = math.min(1, breath + dt / Scope.refillTime);
    }
    var target = 0.0;
    if (scoped) {
      _swayT += dt;
      final share = holdingBreath
          ? Scope.held
          : windedT > 0
              ? Scope.windedShare
              : 1.0;
      // two slow waves that never quite repeat
      final wave = 0.65 * math.sin(_swayT * 1.7) + 0.35 * math.sin(_swayT * 2.9 + 1.3);
      target = Scope.sway * share * wave;
    }
    // ease toward the target, so holding or letting go of breath does not snap the sight
    p.sway += (target - p.sway) * math.min(1.0, 8 * dt);
    if (p.sway.abs() < 1e-5 && target == 0) p.sway = 0;
  }

  /// Seconds the player has stood at a resupply point (a car boot, a squad mate).
  double resupplyT = 0;

  /// Counts time standing at a resupply point while [near]; true once 1 s has passed,
  /// then starts counting again. Leaving resets it.
  bool standToResupply(bool near, double dt) {
    if (!near) {
      resupplyT = 0;
      return false;
    }
    resupplyT += dt;
    if (resupplyT < 1) return false;
    resupplyT = 0;
    return true;
  }
}
