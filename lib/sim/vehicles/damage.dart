import 'dart:math' as math;

import '../entities/shots.dart';

/// Destructible cars (phase 2 "Destructible cars"): every car has health by its weight.
/// Crashes and rounds wear it down: dents, then smoke, then fire, which burns it out into
/// a wreck that stops for good and stays where it is. A round near either end can blow a
/// tyre, which slows the car and pulls it to one side.
abstract final class CarDamage {
  /// Health per unit of weight (traffic 1, the police car 1.2, the armoured truck 1.5).
  static const double perWeight = 100;

  /// Damage per m/s of impact: car into car past [ramMin], car into a wall past [wallMin].
  static const double ram = 1, ramMin = 2.5, wall = 0.6, wallMin = 5;

  /// A round that hits a car: most guns, the battle rifle, the sniper rifle.
  static const double round = 3, heavyRound = 6, sniperRound = 12;

  /// Health shares below which the car is dented, smoking, burning.
  static const double dentAt = 0.7, smokeAt = 0.4, fireAt = 0.15;

  /// Health a burning car loses each second.
  static const double burn = 2;

  /// A round within this share of the half-length from either end may hit a tyre, with
  /// [tyreChance]. Each flat leaves [flatPace] of the top speed and pulls by [flatPull].
  static const double tyreZone = 0.5, tyreChance = 1 / 3, flatPace = 0.8, flatPull = 0.12;
  static const int tyres = 4;

  /// Health for a car of [weight].
  static double healthFor(double weight) => perWeight * weight;

  /// Damage a round does to a car: by the firearm for the player's rounds, else [round].
  /// Taser darts do none.
  static double ofRound(Bullet b) {
    if (b.kind != ShotKind.bullet) return 0;
    final d = b.gun?.dmg ?? 0;
    if (!b.owner.isPlayer || d < 2) return round;
    return d >= 8 ? sniperRound : heavyRound;
  }
}

/// How hurt a car looks.
enum CarStage { fine, dented, smoking, burning, wreck }

/// A car's body: health, flat tyres and which way they pull.
class Hull {
  Hull(double weight) : max = CarDamage.healthFor(weight), hp = CarDamage.healthFor(weight);

  final double max;
  double hp;

  /// Flat tyres, and the way they pull the steering (-1 left, 1 right).
  int flats = 0;
  double pullSide = 0;

  /// Damage the player has done to it (bystander cars count against you).
  double byPlayer = 0;

  double get share => hp / max;
  bool get wrecked => hp <= 0;
  bool get burning => !wrecked && share < CarDamage.fireAt;

  CarStage get stage => wrecked
      ? CarStage.wreck
      : share < CarDamage.fireAt
      ? CarStage.burning
      : share < CarDamage.smokeAt
      ? CarStage.smoking
      : share < CarDamage.dentAt
      ? CarStage.dented
      : CarStage.fine;

  /// Top speed left by the flat tyres.
  double get pace => math.pow(CarDamage.flatPace, flats).toDouble();

  /// Steering the flats add.
  double get pull => pullSide * CarDamage.flatPull * flats;

  /// Takes [dmg]; true on the hit that wrecks it.
  bool hit(double dmg, {bool player = false}) {
    if (wrecked || dmg <= 0) return false;
    hp = math.max(0, hp - dmg);
    if (player) byPlayer += dmg;
    return wrecked;
  }

  /// A burning car burns down; true on the step it becomes a wreck.
  bool tick(double dt) => burning && hit(CarDamage.burn * dt);

  /// Blows a tyre on the [side] (-1 left, 1 right) if one is left; true if it did.
  bool blowTyre(double side) {
    if (flats >= CarDamage.tyres || wrecked) return false;
    flats++;
    pullSide = side == 0 ? 1 : side.sign;
    return true;
  }
}

/// A puff from a smoking, burning or crashed car: grey, [dark] (burning, burnt out) or
/// [fire] (flame).
class Smoke {
  Smoke(this.x, this.y, this.r, this.t, {this.fire = false, this.dark = false});

  double x, y, r, t;
  final bool fire, dark;
}
