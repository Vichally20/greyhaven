import 'dart:math' as math;

import '../config/difficulty.dart';
import '../core/angles.dart';
import '../core/rng.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../entities/shots.dart';
import '../events.dart';
import '../simulation.dart';
import 'ammo.dart';
import 'weapons.dart';

/// Hard-mode repositioning: [flank] finds a spot that sees the target from a new angle,
/// [fallback] a spot further back that still covers it.
enum TacticMode { flank, fallback }

/// Shared combat state and rules every mission uses: shooting, the player's weapons,
/// rules of force (lethal vs non-lethal, surrender pressure), sparks, messages and sounds.
///
/// Ports the web game's global combat functions (`fire`, `useWeapon`, `batonTick`,
/// `killPerson`, `armCriminal`, `pressureTick`, `tacticalSpot`...). Each mission extends it
/// and adds its own map, AI and win checks. Where the web game used `Math.random`, this
/// uses the seeded [rng], so a mission replays identically in tests.
abstract class CombatSim extends Simulation {
  CombatSim({this.difficulty = Difficulty.mid, this.firearm = Firearm.pistol, int? seed})
      : rng = Rng(seed ?? DateTime.now().microsecondsSinceEpoch);

  final Rng rng;
  final Difficulty difficulty;

  /// The firearm in the gun slot, chosen in the loadout.
  final Firearm firearm;

  /// The player's rounds for [firearm]: magazine, spares and any reload under way.
  late final Ammo ammo = Ammo(firearm);

  /// When the last "out of ammo" message showed, so holding the trigger does not repeat it.
  double _dryWarnedT = -9;

  final List<Bullet> bullets = [];
  final List<Spark> fx = [];

  /// Sounds asked for since the game layer last cleared this list.
  final List<Sfx> sounds = [];

  Toast? msg;

  /// Player shots fired and hits landed, for the accuracy stat.
  int shots = 0, hits = 0;

  /// Hits the player landed, and hits the player took, still on screen (phase 1
  /// "Feedback"). [pains] counts every hit taken, so the game layer can buzz once each.
  final List<HitMark> marks = [];
  final List<Pain> pain = [];
  int pains = 0;

  bool over = false;

  /// Seconds the last moment plays on after [over] before the end screen.
  double get endDelay => 1.2;

  double rand(double a, double b) => rng.range(a, b);

  void sfx(Sfx s) => sounds.add(s);

  void toast(String text, double t) => msg = Toast(text, t);

  void spark(double x, double y, {int color = SparkColors.wall, int n = 6}) {
    for (var i = 0; i < n; i++) {
      final a = rand(0, 6.28), s = rand(40, 160);
      fx.add(Spark(x, y, math.cos(a) * s, math.sin(a) * s, rand(0.15, 0.35), color));
    }
  }

  // ------------------------------------------------------------------ shooting

  /// Fires a bullet (or taser dart) from 24 px in front of [ch] at [ang] +/- [spread].
  Bullet fire(Character ch, double ang, double spread, double dmg, {ShotKind kind = ShotKind.bullet}) {
    final taser = kind == ShotKind.taser;
    final a = ang + rand(-spread, spread), sp = taser ? taserSpeed : baseBulletSpeed;
    final b = Bullet(
      x: ch.x + dirX(ch.ang) * 24,
      y: ch.y + dirY(ch.ang) * 24,
      vx: dirX(a) * sp,
      vy: dirY(a) * sp,
      team: ch.team,
      dmg: dmg,
      life: taser ? taserRange / sp : 1.4,
      owner: ch,
      kind: kind,
    );
    bullets.add(b);
    ch.fireT = taser ? 0.14 : 0.09;
    if (ch.isPlayer) {
      shots++;
      sfx(taser ? Sfx.zap : Sfx.shot);
    } else {
      sfx(Sfx.eshot);
    }
    return b;
  }

  /// The player pulls the trigger with whatever is in hand. Callers check `p.cool <= 0`.
  /// Returns true if it fired or swung; false when the gun is reloading or empty, which
  /// starts a reload (or says you are out) instead.
  bool useWeapon(Character p) {
    switch (p.weapon) {
      case Weapon.gun:
        if (ammo.reloading) return false;
        if (ammo.mag == 0) {
          if (!ammo.start()) _warnDry(p);
          return false;
        }
        ammo.spend();
        final f = firearm;
        final since = time - (p.lastShotT ?? -9);
        if (since > f.burstGap) p.burst = 0;
        final spread = gunSpread(p);
        p.bloom = math.max(0, p.bloom - since * 0.2) + f.bloom * Handling.bloomShare;
        p.lastShotT = time;
        // the shot goes where the recoil and scope sway have pushed the aim, then this
        // shot kicks it on
        final b = fire(p, p.ang + p.recoil + p.sway, spread, f.dmg);
        final kick = f.recoil[p.burst % f.recoil.length];
        p
          ..recoil = (p.recoil + kick).clamp(-Handling.maxRecoil, Handling.maxRecoil)
          ..burst += 1;
        final k = f.speed / baseBulletSpeed;
        b.vx *= k;
        b.vy *= k;
        b.life = f.range / f.speed;
        b.gun = f;
        p.cool = f.cool;
        if (f.scope) {
          sfx(Sfx.crash);
          p.fireT = 0.12;
        }
      case Weapon.taser:
        fire(p, p.ang, 0.02, 0, kind: ShotKind.taser);
        p.cool = 1.1;
      case Weapon.baton:
        p.swingT = 0.26;
        p.hitDone = false;
        p.cool = 0.55;
        shots++;
        sfx(Sfx.swish);
    }
    return true;
  }

  void _warnDry(Character p) {
    p.cool = 0.4;
    if (time - _dryWarnedT < 3) return;
    _dryWarnedT = time;
    toast('Out of ammo. Switch to the taser or baton', 2);
  }

  /// The gun's spread either side, in radians, if the player fired now: the base spread,
  /// tightened by a steady aim, plus what is left of the bloom.
  double gunSpread(Character p) {
    final f = firearm;
    final steady = 1 - (1 - Handling.steadySpread) * (p.steadyT / Handling.steadyTime);
    final bloom = math.max(0.0, p.bloom - (time - (p.lastShotT ?? -9)) * 0.2);
    return f.spread * steady + math.min(Handling.maxBloom, bloom);
  }

  /// Starts a reload of the gun in the player's hand (R or the reload button).
  void reload(Character p) {
    if (p.weapon == Weapon.gun && ammo.start()) p.cool = math.max(p.cool, 0.1);
  }

  /// Advances a reload; call every step.
  void tickAmmo(double dt) {
    if (ammo.tick(dt)) sfx(Sfx.ping);
  }

  /// Switches the player's weapon; a short delay stops a switch from firing at once.
  void setWeapon(Character p, Weapon w, {bool announce = true}) {
    if (p.isPlayer) ammo.cancel();
    p.weapon = w;
    p.cool = math.max(p.cool, 0.2);
    p.swingT = 0;
    if (announce) {
      toast(w == Weapon.gun ? '${firearm.label}: ${firearm.blurb}' : w.tip, 1.6);
      sfx(Sfx.ping);
    }
  }

  /// Advances a baton swing; it lands once, halfway through, on everyone within 56 px
  /// and 1.2 rad of the facing. Call every step.
  void batonTick(Character p, Iterable<Character> targets, void Function(Character t) onHit, double dt) {
    if (p.swingT <= 0) return;
    p.swingT = math.max(0, p.swingT - dt);
    if (p.hitDone || p.swingT > 0.13) return;
    p.hitDone = true;
    for (final t in targets) {
      if (t.out || t.escaped) continue;
      final d = p.distTo(t), a = wrapAng(angTo(p.x, p.y, t.x, t.y) - p.ang).abs();
      if (d < 56 && a < 1.2) {
        onHit(t);
        spark(t.x, t.y, color: SparkColors.hit);
        sfx(Sfx.hit);
        hits++;
        markHit(t, stun: true);
      }
    }
  }

  /// Player healing: after 3 s without a hit, [Difficulty.regen] x [k] hp per second.
  /// The standoff and chase use k = 1.2, the bank 1, the raid 0.85.
  void heal(Character p, double dt, {double k = 1}) {
    if (time - p.lastHit > 3 && p.hp < p.maxhp) p.hp = math.min(p.maxhp, p.hp + difficulty.regen * k * dt);
  }

  // ------------------------------------------------------------------ rules of force

  /// The gun is lethal: a person shot to 0 health dies.
  void killPerson(Character e) {
    e
      ..dead = true
      ..out = true
      ..hp = 0
      ..aiming = false
      ..moving = false
      ..path = null
      ..stun = 0
      ..wavering = 0
      ..deadPose = rng.next() < 0.5 ? 'dead' : 'dead_2';
    sfx(Sfx.hit);
  }

  /// Gives a criminal a gun (rifle share by difficulty unless [gun] is set) and bloodlust.
  Character armCriminal(Character e, [CrimGun? gun]) {
    final g = gun ?? (rng.next() < difficulty.rifle ? CrimGun.rifle : CrimGun.pistol);
    e
      ..gun = g
      ..type = g == CrimGun.rifle ? 'gunman' : 'robber'
      ..bloodlust = rand(difficulty.lustLo, difficulty.lustHi)
      ..pressT = rand(0, 0.5)
      ..dead = false
      ..surrendered = false
      ..wavering = 0;
    return e;
  }

  CrimGun _gunOf(Character e) => e.gun ?? CrimGun.pistol;

  /// Seconds a criminal takes to aim, scaled by difficulty reaction and [k].
  double crimAim(Character e, [double k = 1]) {
    final g = _gunOf(e);
    return rand(g.aimLo, g.aimHi) * difficulty.react * k;
  }

  Bullet crimFire(Character e, double ang, [double extra = 0]) {
    final g = _gunOf(e);
    return fire(e, ang, (g.spread + extra) * difficulty.spread, g.dmg * difficulty.dmg);
  }

  /// Surrender check. Weighs how many officers have eyes on [e] (those in [cops] within
  /// 380 px; a cop may appear twice to count double), whether they are surrounded, how many
  /// [allies] back them up, wounds and bloodlust. Call every step; it decides twice a
  /// second. Returns true when they give up.
  bool pressureTick(Character e, double dt, List<V2> cops, int allies) {
    e.pressT -= dt;
    if (e.pressT > 0) return false;
    e.pressT = 0.5;
    e.wavering = 0;
    if (e.bloodlust >= bloodlustFighter) return false;
    final near = cops.where((c) => c.distTo(e) < 380).toList();
    if (near.isEmpty) return false;
    final p = surrenderPressure(e, near, allies);
    e.wavering = p;
    return rng.next() < p * 0.5;
  }

  /// After a flashbang or taser wears off, shaken criminals often give up, unless they
  /// are out for blood.
  double stunGiveUpChance(Character e) =>
      e.bloodlust >= bloodlustFighter ? 0 : difficulty.flashGiveUp * (1 - e.bloodlust * 0.6);

  /// Hard-mode helper: tries 16 spots around [tgt] (flank) or behind [e] (fallback) and
  /// returns the best that is [free]; flank spots must also [sees] the target. Null if none.
  V2? tacticalSpot(
    Character e,
    Character tgt,
    Iterable<V2> mates,
    bool Function(double x, double y) free,
    bool Function(double x, double y, Character tgt) sees,
    TacticMode mode,
  ) {
    V2? best;
    var bs = -1e9;
    for (var k = 0; k < 16; k++) {
      double x, y;
      if (mode == TacticMode.flank) {
        final a = k / 16 * math.pi * 2, r = rand(170, 290);
        x = tgt.x + dirX(a) * r;
        y = tgt.y + dirY(a) * r;
      } else {
        final a = angTo(tgt.x, tgt.y, e.x, e.y) + (k - 8) * 0.14, r = rand(110, 220);
        x = e.x + dirX(a) * r;
        y = e.y + dirY(a) * r;
      }
      if (!free(x, y)) continue;
      final see = sees(x, y, tgt);
      double sc;
      if (mode == TacticMode.flank) {
        if (!see) continue;
        final myA = angTo(tgt.x, tgt.y, x, y);
        var sep = math.pi;
        for (final m in mates) {
          sep = math.min(sep, wrapAng(myA - angTo(tgt.x, tgt.y, m.x, m.y)).abs());
        }
        final front = wrapAng(myA - tgt.ang).abs(); // stay out of where the officer is aiming
        sc = sep * 2 + front * 0.7 - _hyp(x - e.x, y - e.y) / 260;
      } else {
        sc = _hyp(x - tgt.x, y - tgt.y) / 120 - _hyp(x - e.x, y - e.y) / 300 + (see ? 1.2 : 0);
      }
      if (sc > bs) {
        bs = sc;
        best = V2(x, y);
      }
    }
    return best;
  }

  // ------------------------------------------------------------------ per-step upkeep

  /// Moves every bullet in 4 sub-steps so fast rounds cannot skip through a body or a
  /// thin wall. [collide] gets the bullet at each sub-step; it handles walls, people and
  /// cars for its mission and returns true once the bullet has stopped. Spent bullets
  /// are removed.
  void stepBullets(double dt, bool Function(Bullet b) collide) {
    for (final b in bullets) {
      for (var i = 0; i < 4 && b.life > 0; i++) {
        b.x += b.vx * dt / 4;
        b.y += b.vy * dt / 4;
        if (collide(b)) {
          b.life = 0;
          break;
        }
      }
      b.life -= dt;
    }
    bullets.removeWhere((b) => b.life <= 0);
  }

  /// The player's shot or swing landed on [t].
  void markHit(Character t, {required bool stun}) => marks.add(HitMark(t.x, t.y, t, stun: stun));

  /// The player was hurt, by [from] when there is a shooter.
  void notePain([Character? from]) {
    pain.add(Pain(from?.x, from?.y));
    pains++;
  }

  /// Sparks drift and fade; the message line, hit marks and pain arcs count down.
  void stepEffects(double dt) {
    for (final m in marks) {
      m.t -= dt;
    }
    marks.removeWhere((m) => m.t <= 0);
    for (final p in pain) {
      p.t -= dt;
    }
    pain.removeWhere((p) => p.t <= 0);
    for (final f in fx) {
      f.x += f.vx * dt;
      f.y += f.vy * dt;
      f.vx *= 0.9;
      f.vy *= 0.9;
      f.t -= dt;
    }
    fx.removeWhere((f) => f.t <= 0);
    final m = msg;
    if (m != null) {
      m.t -= dt;
      if (m.t <= 0) msg = null;
    }
  }
}

double _hyp(double x, double y) => math.sqrt(x * x + y * y);

/// The surrender pressure on [e] from officers already filtered to within 380 px
/// ([near], not empty). Pure, so tests can check it against the web game directly.
double surrenderPressure(Character e, List<V2> near, int allies) {
  var p = 0.0;
  if (near.length - allies >= 2) p += 0.3; // outnumbered
  if (near.length >= 2) {
    // surrounded: officers on more than one side
    final a = [for (final c in near) angTo(e.x, e.y, c.x, c.y)]..sort();
    var gap = 2 * math.pi - (a.last - a.first);
    for (var i = 1; i < a.length; i++) {
      gap = math.max(gap, a[i] - a[i - 1]);
    }
    if (gap < math.pi * 1.3) p += 0.5;
  }
  if (allies == 0) p += 0.15; // nobody left to back them up
  if (e.hp <= e.maxhp * 0.5) p += 0.3; // wounded
  if (near.any((c) => c.distTo(e) < 110)) p += 0.2; // an officer right on top of them
  return p * (1 - e.bloodlust);
}
