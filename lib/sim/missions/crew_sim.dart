import 'dart:math' as math;

import '../ai/crew_robber.dart';
import '../ai/fireteam.dart';
import '../combat/faction.dart';
import '../combat/shout.dart';
import '../combat/weapons.dart';
import '../entities/character.dart';
import '../core/geometry.dart';
import '../core/v2.dart';
import '../entities/shots.dart';
import '../events.dart';
import 'indoor_sim.dart';

export 'mission_stats.dart';

/// An indoor mission against a crew of [CrewRobber]s (the bank).
/// Holds the player's controls and the crew's rules of force, ported from `bankUpdate`,
/// `bankHurt`, `arrest`, `bankGiveUp` and `alertNear`. Hostages, the vault and the alarm
/// belong to the bank mission itself.
abstract class CrewSim extends IndoorSim with Fireteams {
  CrewSim(super.map, {super.difficulty, super.firearm, super.seed});

  final List<CrewRobber> robbers = [];

  @override
  Iterable<Character> get suppressible => [player, ...robbers];

  @override
  Iterable<Character> get criminals => robbers;

  @override
  String crewLine(Faction f) => f.holds('the bank');

  // ------------------------------------------------------------------ fireteams

  @override
  Iterable<(int, List<TeamMember>)> teamPools() => [(0, robbers)];

  @override
  bool teamFighting(TeamMember e) {
    final r = e as CrewRobber;
    return r.alert && r.mode == RobberMode.combat && !r.out && !r.surrendered && r.stun <= 0;
  }

  @override
  bool teamSees(TeamMember e, Character foe) => sees(e, foe);

  @override
  bool teamOpenLine(V2 e, V2 at) => !map.vision.any((q) => segRect(e.x, e.y, at.x, at.y, q));

  @override
  bool teamFree(double x, double y) => free(x, y);

  @override
  void teamCollide(Character c) => collide(c);

  @override
  void shieldFire(TeamMember e, double a, double dt) {
    final r = e as CrewRobber;
    r
      ..aimT -= dt
      ..shotT -= dt;
    if (r.aimT <= 0 && r.shots > 0 && r.shotT <= 0) {
      crimFire(r, a);
      r
        ..shots -= 1
        ..shotT = r.gun!.cycle;
    }
    if (r.shots <= 0 && r.shotT <= 0) {
      r
        ..shots = crimBurst(r)
        ..aimT = crimPause(r);
    }
  }

  @override
  List<V2> teamRoute(TeamMember e, V2 to) => findPath(e.x, e.y, to.x, to.y);

  /// Robbers cuffed before they ever noticed the player.
  int silent = 0;

  int get takenAlive => robbers.where((r) => r.out && !r.dead).length;
  int get killed => robbers.where((r) => r.dead).length;

  /// Numbers the crew in order, for the Hard-mode "hold the angle" split.
  void addRobbers(List<CrewRobber> list) {
    for (final r in list) {
      armCriminal(r);
      r.idx = robbers.length;
      robbers.add(r);
    }
  }

  /// Called when a robber first spots the player. The bank also raises its alarm.
  void onSpotted(CrewRobber r) => alertNear(r.x, r.y, difficulty.hear + 60, player.x, player.y);

  /// Called when the player fires a gun (not the silent taser or baton).
  void onShotsFired() => alertNear(player.x, player.y, 720, player.x, player.y);

  /// Every free robber within [radius] of (x, y) joins the fight, heading for (lx, ly).
  void alertNear(double x, double y, double radius, double lx, double ly) {
    for (final r in robbers) {
      if (!r.out && !r.surrendered && math.sqrt((r.x - x) * (r.x - x) + (r.y - y) * (r.y - y)) < radius) {
        r.alert = true;
        r.mode = RobberMode.combat;
        r.lastKnown = V2(lx, ly);
        r.path = null;
      }
    }
  }

  // ------------------------------------------------------------------ shout

  @override
  bool get canShout => true;

  @override
  List<(Character, bool)> hearShout() => [
    for (final r in robbers)
      if (!r.out && !r.surrendered && r.stun <= 0 && r.distTo(player) < Shout.range && sees(player, r)) (r, r.alert),
  ];

  @override
  void complied(Character e) {
    letGo(e as CrewRobber);
    giveUp(e, 'Robber dropped the gun and put their hands up. Cuff them');
  }

  /// A robber who refuses has seen you now: they fight and the bank raises its alarm.
  @override
  void defied(Character e) {
    final r = e as CrewRobber;
    letGo(r); // shouted at with a hostage: they let go and fight
    if (r.alert) return;
    r
      ..alert = true
      ..mode = RobberMode.combat
      ..lastKnown = V2(player.x, player.y)
      ..path = null;
    onSpotted(r);
  }

  void giveUp(CrewRobber r, String text) {
    r
      ..surrendered = true
      ..aiming = false
      ..moving = false
      ..path = null
      ..tactic = null;
    sfx(Sfx.ping);
    toast(text, 1.6);
  }

  /// Damage to a robber. Gun damage kills at 0 health; non-lethal damage makes them give up.
  void hurt(CrewRobber r, double dmg, {bool lethal = true}) {
    if (r.out || r.surrendered) return;
    letGo(r);
    r.hp -= dmg;
    if (r.hp <= 0 && lethal) {
      killPerson(r);
      r.tactic = null;
      toast('Robber shot dead', 1.4);
      onRobberOut(r);
    } else if (r.hp <= 0) {
      r.hp = 0.5;
      giveUp(r, 'Robber went down and gave up. Cuff them');
    } else if (r.mode == RobberMode.combat && rng.next() < 0.6) {
      r.strafeT = 0.5;
      r.strafeA = r.ang + (rng.next() < 0.5 ? 1.57 : -1.57);
    }
  }

  void arrest(CrewRobber r) {
    r
      ..out = true
      ..surrendered = false
      ..aiming = false
      ..moving = false
      ..path = null;
    sfx(Sfx.arrest);
    onRobberOut(r);
  }

  /// A robber is out of the fight (dead or cuffed). The bank checks its vault crew here.
  void onRobberOut(CrewRobber r) {}

  /// The player's step: timers, movement, aim, weapons, healing and cuffing.
  void stepPlayer(double dt, {double speed = 160}) {
    final p = player;
    p.tickTimers(dt);
    for (final r in robbers) {
      r.tickTimers(dt);
    }
    if (p.out) return;
    handleWeaponInput(dt);
    final firing = steer(speed, dt, collide, camX: cam.x, camY: cam.y, zoom: cam.zoom);
    if (firing && p.cool <= 0 && useWeapon(p) && p.weapon == Weapon.gun) onShotsFired();
    batonTick(p, robbers.where((r) => !r.surrendered), (t) {
      final r = t as CrewRobber;
      r.stun = math.max(r.stun, 1.3);
      hurt(r, 1.5, lethal: false);
    }, dt);
    heal(p, dt);
    // cuff robbers who are stunned, have given up, or have not noticed you
    for (final r in robbers) {
      if (!r.out && r.distTo(p) < p.r + r.r + 6 && (r.stun > 0 || !r.alert || r.surrendered)) {
        final quiet = !r.alert;
        arrest(r);
        toast(quiet ? 'Silent arrest' : 'Robber cuffed', 1.4);
        if (quiet) silent++;
      }
    }
  }

  /// Bullets against walls, the player and the crew. Missions with hostages check them
  /// first through [hitOthers], which returns true when it stopped the bullet.
  void stepCrewBullets(double dt, {bool Function(Bullet b)? hitOthers}) {
    final p = player;
    stepBullets(dt, (b) {
      if (_blocked(b) || b.y > map.worldHeight || b.x < 0 || b.x > map.width) {
        spark(b.x, b.y);
        return true;
      }
      if (b.team == p.team) {
        if (hitOthers != null && hitOthers(b)) return true;
        for (final r in robbers) {
          if (r.out || _d(r, b) >= r.r + 1) continue;
          if (r.surrendered) {
            // hands up and not yet cuffed: only the player's gun rounds stop here, and
            // that is unauthorized force
            if (!b.owner.isPlayer || b.kind == ShotKind.taser) continue;
            _shootSurrendered(r, b);
            return true;
          }
          r.hitT = 0.18;
          hits++;
          if (b.owner.isPlayer) markHit(r, stun: b.kind == ShotKind.taser);
          if (!r.alert) {
            r.alert = true;
            r.mode = RobberMode.combat;
            r.lastKnown = V2(p.x, p.y);
          }
          if (b.kind == ShotKind.taser) {
            r.stun = 3;
            spark(b.x, b.y, color: SparkColors.taser, n: 8);
            sfx(Sfx.zap);
            toast('Tased! Cuff them before they recover', 1.4);
          } else {
            spark(b.x, b.y, color: SparkColors.hit, n: 5);
            hurt(r, gunHit(r, b.dmg));
          }
          return true;
        }
        return false;
      }
      // a robber's bullet
      if (!p.out && _d(p, b) < p.r + 1) {
        p.hp -= gunHit(p, b.dmg);
        p.hitT = 0.18;
        p.lastHit = time;
        notePain(b.owner);
        spark(b.x, b.y, color: SparkColors.hit, n: 5);
        sfx(Sfx.hit);
        if (p.hp <= 0) {
          p
            ..hp = 0
            ..out = true
            ..aiming = false
            ..moving = false;
        }
        return true;
      }
      return false;
    });
  }

  /// The player's round hit [r], who had given up: logged as unauthorized force. It hurts
  /// like any hit, and kills at 0 health.
  void _shootSurrendered(CrewRobber r, Bullet b) {
    r.hitT = 0.18;
    hits++;
    markHit(r, stun: false);
    spark(b.x, b.y, color: SparkColors.hit, n: 5);
    noteUnauthorized(r);
    r.hp -= b.dmg;
    if (r.hp <= 0) {
      killPerson(r);
      r
        ..surrendered = false
        ..tactic = null;
      onRobberOut(r);
    } else {
      sfx(Sfx.hit);
    }
  }

  bool _blocked(Bullet b) {
    for (final s in map.solids) {
      if (pointInRect(b.x, b.y, s) && stopsBullet(b, s)) return true;
    }
    return false;
  }

  static double _d(V2 a, Bullet b) => math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

  /// Clears this step's one-shot input requests.
  void endStep() => input.clearOneShots();
}
