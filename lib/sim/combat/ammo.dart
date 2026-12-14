import 'dart:math' as math;

import 'weapons.dart';

/// The player's firearm rounds: the magazine in the gun, spare rounds carried, and a
/// reload in progress. The taser and baton never run out.
///
/// Phase 1 of the Future features plan ("Ammo and reloads"); the web game has unlimited
/// rounds. Spares are counted in rounds, so a reload with rounds left loses none of them.
class Ammo {
  Ammo(this.gun)
      : mag = gun.mag,
        reserve = gun.mag * spareMags;

  /// Spare magazines carried at the start, and the most you can carry.
  static const int spareMags = 3;

  final Firearm gun;

  /// Rounds in the magazine, and spare rounds carried.
  int mag, reserve;

  /// Seconds left of the reload under way (0 = not reloading), and its full length.
  double reloadT = 0, reloadLen = 0;

  bool get reloading => reloadT > 0;

  /// 0 at the start of a reload, 1 when it is done.
  double get progress => reloadLen <= 0 ? 0 : 1 - reloadT / reloadLen;

  int get maxReserve => gun.mag * spareMags;

  /// Nothing left to fire or load.
  bool get dry => mag == 0 && reserve == 0;

  bool get canReload => !reloading && mag < gun.mag && reserve > 0;

  /// Starts a reload: faster with a round still chambered. False if there is nothing to do.
  bool start() {
    if (!canReload) return false;
    reloadLen = reloadT = mag > 0 ? gun.tacReload : gun.emptyReload;
    return true;
  }

  /// Advances a reload; true on the step it finishes and the magazine fills.
  bool tick(double dt) {
    if (!reloading) return false;
    reloadT = math.max(0, reloadT - dt);
    if (reloadT > 0) return false;
    final take = math.min(gun.mag - mag, reserve);
    mag += take;
    reserve -= take;
    reloadLen = 0;
    return true;
  }

  /// Stops a reload part way (switching weapons); the magazine stays as it was.
  void cancel() => reloadT = reloadLen = 0;

  /// Uses one round. Callers check [mag] first.
  void spend() => mag--;

  /// Fills the spare rounds to the most you can carry; returns the rounds added.
  int refill() {
    final add = maxReserve - reserve;
    reserve = maxReserve;
    return add;
  }

  /// Adds one magazine of spare rounds, up to the most you can carry; returns the rounds added.
  int addMag() {
    final add = math.min(gun.mag, maxReserve - reserve);
    reserve += add;
    return add;
  }
}
