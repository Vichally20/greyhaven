import 'dart:math' as math;

import '../combat/weapons.dart';
import '../combat/wounds.dart';
import '../core/v2.dart';

/// Which side someone is on. Bullets never hit their own team.
enum Team { cop, robber, civ, hostage }

/// Anyone on foot: the player, officers, criminals, hostages and commuters.
///
/// It extends [V2] so collision helpers push it directly, as the web game passes its
/// character objects to `circleRectPush`. Mission-specific state lives in subclasses
/// or in the mission; this holds what the shared systems read and write.
class Character extends V2 {
  Character(this.type, this.team, super.x, super.y, this.hp, {this.anim = 0})
      : maxhp = hp,
        ang = team == Team.robber ? math.pi : 0;

  /// Sprite set: police, swat, robber, gunman, civ1...
  String type;
  Team team;

  /// Facing; 0 = north, clockwise.
  double ang;

  double hp, maxhp;

  /// Body radius in px.
  double r = 14;

  /// Walk-cycle clock.
  double anim;

  bool isPlayer = false;
  bool moving = false, aiming = false;

  /// Seconds left showing the muzzle flash frame.
  double fireT = 0;

  /// Seconds until this person can fire again.
  double cool = 0;

  /// Seconds left of the hit flash.
  double hitT = 0;

  /// Seconds left stunned (taser, baton, flashbang).
  double stun = 0;

  /// Baton swing: seconds left, and whether this swing already landed.
  double swingT = 0;
  bool hitDone = true;

  /// Out of the fight: dead, taken in, or (for the player) down.
  bool out = false;
  bool dead = false, surrendered = false, cuffed = false;

  /// A chase runner who got away; skipped by the baton like [out].
  bool escaped = false;

  /// 'dead' or 'dead_2'; picked when killed.
  String? deadPose;

  /// Waypoints from A*, walked by [followPath]-style movers.
  List<V2>? path;

  // ---- criminals (see armCriminal)
  CrimGun? gun;
  double bloodlust = 0;

  /// Countdown to the next surrender check (twice a second).
  double pressT = 0;

  /// Last surrender pressure, for the "?" marker.
  double wavering = 0;

  /// Has spotted the player (shows the red bar on fighters).
  bool alert = false;

  /// Suppression from near misses, 0..1, and the game time of the last near miss.
  double suppression = 0;
  double whizzT = -9;

  /// Wounds: a leg hit slows them, an arm hit spoils their aim. They last until bandaged
  /// (the player) or the end of the scene.
  bool legHit = false, armHit = false;

  /// Armour plates still whole, and the damage the outer one has soaked so far.
  int plates = 0;
  double plateWear = 0;

  /// Speed share from the armour worn (heavy armour slows you).
  double armourPace = 1;

  /// Their walking speed as a share of full: wounds and armour.
  double get pace => (legHit ? (isPlayer ? Wounds.playerLegPace : Wounds.legPace) : 1) * armourPace;

  // ---- the player
  Weapon weapon = Weapon.gun;

  /// Game time of the last hit taken; healing waits 3 s after it.
  double lastHit = -10;

  /// Game time of the last gun shot, for bloom decay.
  double? lastShotT;

  /// Extra spread built up by holding the trigger.
  double bloom = 0;

  /// Seconds the player has held a steady aim, up to [Handling.steadyTime]; 0 when not.
  double steadyT = 0;

  /// Sprinting this step (full push of the move stick, or Shift, while not aiming).
  bool sprinting = false;

  /// Aim offset in radians built up by the current burst, and shots fired in it.
  double recoil = 0;
  int burst = 0;

  /// Scope sway in radians: where the sight has drifted from the aim (player only).
  double sway = 0;

  /// Sprite frame for a dead body.
  String get deadKey => '$type/${deadPose ?? 'dead'}';

  /// Ticks the timers every character has; call once per step before any AI.
  void tickTimers(double dt) {
    anim += dt;
    fireT = math.max(0, fireT - dt);
    hitT = math.max(0, hitT - dt);
    cool = math.max(0, cool - dt);
  }
}
