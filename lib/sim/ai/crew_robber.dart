import 'dart:math' as math;

import '../combat/combat_sim.dart';
import '../core/angles.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../events.dart';
import '../missions/crew_sim.dart';
import '../world/movement.dart';
import 'fireteam.dart';

/// What a crew robber is doing when not repositioning.
enum RobberMode { guard, drill, patrol, combat }

/// An armed robber inside a building: guards, patrols or works the vault until they see
/// you, then fights with bursts, strafes, hunts your last known position, and on Hard
/// flanks or falls back as a team. Port of the web game's `bankRobberAI`.
class CrewRobber extends Character with TeamMember {
  CrewRobber(double x, double y, this.mode, this.look, {required this.seed, this.waypoints = const []})
    : home = V2(x, y),
      baseLook = look,
      super('robber', Team.robber, x, y, 3) {
    ang = look;
  }

  RobberMode mode;
  final V2 home;

  /// Facing the guard returns to, and where they are looking now (the sight cone).
  final double baseLook;
  double look;

  /// Phase for the guard's slow look around.
  final double seed;

  /// Patrol route and the waypoint being walked to.
  final List<V2> waypoints;
  int wp = 0;

  /// Index in the crew; on Hard, even-numbered robbers hold a line of sight instead of searching.
  int idx = 0;

  /// Works the vault (bank only); their arrest stops the vault timer.
  bool vault = false;

  /// Seconds the player has been in sight (spotting takes 0.15 s close, 0.45 s far).
  double seeT = 0;

  int shots = 3;
  double shotT = 0, aimT = 0.5, strafeT = 0, strafeA = 0, repathT = 0, searchT = 0;

  /// On the phone calling for backup (bank, once the alarm goes off).
  bool calling = false;

  /// One step of thinking and moving.
  void think(CrewSim w, double dt) {
    if (out) return;
    if (surrendered) {
      moving = false;
      aiming = false;
      return;
    }
    if (stun > 0) {
      stun -= dt;
      aiming = false;
      moving = false;
      path = null;
      if (stun <= 0 && w.rng.next() < w.stunGiveUpChance(this) * 0.6) {
        w.giveUp(this, 'Robber came round and gave up. Cuff them');
      }
      return;
    }
    final p = w.player, d = distTo(p);
    final off = wrapAng(angTo(x, y, p.x, p.y) - look).abs();
    // they see you in a 120 degree cone, sense you up close at their sides, and never behind
    final see = !p.out && d < 520 && (alert || off < 1.05 || (d < 90 && off < 1.9)) && w.sees(this, p);
    if (see) {
      seeT += dt;
      if (!alert && seeT > (d < 200 ? 0.15 : 0.45)) {
        alert = true;
        mode = RobberMode.combat;
        shots = w.crimBurst(this);
        aimT = 0.55 * w.crimReact;
        w.sfx(Sfx.ping);
        w.onSpotted(this);
      }
      if (alert) {
        lastKnown = V2(p.x, p.y);
        // on Hard they call it out: every alerted robber learns where you are
        if (w.coord) {
          for (final o in w.robbers) {
            if (o != this && o.alert && !o.out && !o.surrendered) o.lastKnown = V2(p.x, p.y);
          }
        }
      }
      if (alert && d < 380) {
        final allies = w.robbers
            .where((o) => o != this && o.alert && !o.out && !o.surrendered && o.distTo(this) < 420)
            .length;
        if (w.pressureTick(this, dt, [p], allies)) {
          w.giveUp(this, 'Robber dropped the gun and put their hands up. Cuff them');
          return;
        }
      }
    } else {
      seeT = math.max(0, seeT - dt);
    }

    if (w.pinned(this)) {
      // rounds cracking past: head down, hold still, hold fire
      moving = false;
      aiming = false;
      return;
    }

    // Hard: wounded robbers fall back while a friend covers; others work around your side.
    // With teams: the leader's orders (bound, flank, retreat, suppress).
    final t = tactic;
    if (t != null && t.kind == TacticMode.suppress && mode == RobberMode.combat) {
      if (see) {
        tactic = null; // there you are: back to aimed fire
      } else {
        // hidden behind cover: fire at it to keep your head down
        t.t -= dt;
        final at = t.at!;
        moving = false;
        aiming = true;
        ang = look = angTo(x, y, at.x, at.y);
        shotT -= dt;
        if (shotT <= 0 && shots > 0) {
          w.crimFire(this, ang, 0.08);
          shots--;
          shotT = gun!.cycle * 1.2;
        }
        if (shots <= 0) {
          shots = w.crimBurst(this);
          shotT = 0.5;
        }
        if (t.t <= 0) tactic = null;
        return;
      }
    } else if ((w.coord || w.teamsOn) && mode == RobberMode.combat && t != null) {
      t.t -= dt;
      if (see && w.shotClear(this, p)) {
        aiming = true;
        ang = look = angTo(x, y, p.x, p.y);
        shotT -= dt;
        if (shotT <= 0 && shots > 0) {
          w.crimFire(this, ang, 0.05);
          shots--;
          shotT = gun!.cycle * 1.4;
        }
        if (shots <= 0) {
          shots = w.crimBurst(this);
          shotT = 0.6;
        }
      } else {
        aiming = false;
      }
      final fast = t.kind == TacticMode.fallback || t.kind == TacticMode.retreat;
      if (followPath(this, fast ? 130 : 125, dt, w.collide) || t.t <= 0) {
        tactic = null;
        aimT = 0.25;
      }
      if (!aiming) look = ang;
      return;
    }

    switch (mode) {
      case RobberMode.guard:
        moving = false;
        aiming = false;
        look = baseLook + math.sin(w.time * 0.5 + seed) * 0.85;
        ang = look;
        repathT -= dt;
        if (distTo(home) > 6) {
          if ((path == null || path!.isEmpty) && repathT <= 0) {
            path = w.findPath(x, y, home.x, home.y);
            repathT = 1;
          }
          followPath(this, 80, dt, w.collide);
          look = ang;
        }
      case RobberMode.drill:
        moving = false;
        aiming = false;
        look = ang = baseLook + math.sin(w.time * 2 + seed) * 0.15;
      case RobberMode.patrol:
        aiming = false;
        if (path == null || path!.isEmpty) {
          final target = waypoints[wp];
          path = w.findPath(x, y, target.x, target.y);
        }
        if (followPath(this, 75, dt, w.collide)) {
          wp = (wp + 1) % waypoints.length;
          path = null;
        }
        look = ang;
      case RobberMode.combat:
        _combat(w, dt, see);
    }
  }

  void _combat(CrewSim w, double dt, bool see) {
    final p = w.player;
    if (see && !w.shotClear(this, p) && strafeT <= 0) {
      // something low is in the way: keep eyes on you and move for a clear shot
      aiming = true;
      repathT -= dt;
      if (path == null || repathT <= 0) {
        path = w.findPath(x, y, p.x, p.y);
        repathT = 0.6;
      }
      followPath(this, 110, dt, w.collide);
      ang = look = angTo(x, y, p.x, p.y);
    } else if (see) {
      path = null;
      searchT = 0;
      aiming = true;
      ang = look = angTo(x, y, p.x, p.y);
      if (w.charging(this) && distTo(p) > 70) {
        // wounded and fanatical: straight at you, firing as they come
        moving = true;
        x += dirX(ang) * 115 * dt;
        y += dirY(ang) * 115 * dt;
        w.collide(this);
        shotT -= dt;
        if (shotT <= 0) {
          w.crimFire(this, ang, 0.04);
          shotT = gun!.cycle * 1.5;
        }
        return;
      }
      if (strafeT > 0) {
        strafeT -= dt;
        moving = true;
        x += dirX(strafeA) * 95 * dt;
        y += dirY(strafeA) * 95 * dt;
        w.collide(this);
      } else {
        moving = false;
        aimT -= dt;
        shotT -= dt;
        if (aimT <= 0 && shots > 0 && shotT <= 0) {
          w.crimFire(this, ang);
          shots--;
          shotT = gun!.cycle;
        }
        if (shots <= 0 && shotT <= 0) {
          shots = w.crimBurst(this);
          aimT = w.crimPause(this);
          strafeT = 0.45;
          strafeA = ang + (w.rng.next() < 0.5 ? 1.57 : -1.57);
          if (w.coord && !w.teamsOn) _planTactic(w);
        }
      }
    } else {
      aiming = false;
      final lk = lastKnown ?? V2(p.x, p.y);
      if (w.coord && idx % 2 == 0 && w.sees(this, lk)) {
        // hold the angle where you were last seen
        moving = false;
        look = ang = angTo(x, y, lk.x, lk.y);
        aiming = true;
        aimT = math.min(aimT, 0.35);
        return;
      }
      repathT -= dt;
      if (path == null || repathT <= 0) {
        path = w.findPath(x, y, lk.x, lk.y);
        repathT = 0.8;
      }
      if (followPath(this, 120, dt, w.collide)) {
        searchT += dt;
        look += 2.2 * dt;
        ang = look;
        if (searchT > 3) {
          searchT = 0;
          lastKnown = V2(p.x + w.rand(-160, 160), p.y + w.rand(-160, 160));
          path = null;
        }
      } else {
        look = ang;
      }
      aimT = math.max(aimT, 0.45);
    }
  }

  void _planTactic(CrewSim w) {
    final p = w.player;
    // The web game filters mates with `!o.stun`: a robber whose stun has run down below
    // zero never counts again. Kept for parity.
    final mates = w.robbers.where((o) => o != this && o.alert && !o.out && !o.surrendered && o.stun == 0).toList();
    bool seesFrom(double sx, double sy, Character t) => w.sees(V2(sx, sy), t);
    V2? spot;
    TacticMode? kind;
    if (hp <= maxhp * 0.5 && mates.isNotEmpty) {
      spot = w.tacticalSpot(this, p, mates, w.free, seesFrom, TacticMode.fallback);
      kind = TacticMode.fallback;
    } else if (mates.any((o) => o.tactic == null && w.sees(o, p)) &&
        !mates.any((o) => o.tactic?.kind == TacticMode.flank) &&
        w.rng.next() < 0.55) {
      spot = w.tacticalSpot(this, p, mates, w.free, seesFrom, TacticMode.flank);
      kind = TacticMode.flank;
    }
    if (spot != null && kind != null) {
      tactic = Tactic(kind, 5);
      path = w.findPath(x, y, spot.x, spot.y);
      strafeT = 0;
      if (kind == TacticMode.flank && w.rng.next() < 0.5) w.toast('Robber: Go around! Hit him from the side!', 1.4);
    }
  }
}
