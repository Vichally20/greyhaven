import 'dart:math' as math;

import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/missions/raid.dart';

/// Shared helpers for the raid and docks bots: stepping, standing, aiming and a
/// path-following walker. Not a test file itself.

/// Steps the sim for up to [seconds]; stops early once [each] returns true.
void runRaid(RaidSim sim, double seconds, [bool Function()? each]) {
  final clock = FixedStep();
  for (var i = 0; i < (seconds * 60).round(); i++) {
    if (each != null && each()) return;
    clock.advance(1 / 60, sim.step);
  }
}

void standStill(RaidSim sim) => sim.input
  ..moveX = 0
  ..moveY = 0
  ..aimM = 0;

/// Points the aim stick at (x, y); [fire] pushes it far enough to shoot.
void aimAt(RaidSim sim, double x, double y, {bool fire = true}) {
  final a = angTo(sim.player.x, sim.player.y, x, y);
  sim.input
    ..moveX = 0
    ..moveY = 0
    ..aimX = dirX(a)
    ..aimY = dirY(a)
    ..aimM = fire ? 1 : 0.35
    ..touchUsed = true;
}

/// Walks the player along a nav path to (tx, ty). Call once per step; true once within [reach].
class Walker {
  Walker(this.sim);

  final RaidSim sim;
  List<V2> route = [];
  V2? target;
  double replan = 0;
  int floor = -1;

  bool step(double tx, double ty, double reach) {
    final p = sim.player;
    final toT = math.sqrt((tx - p.x) * (tx - p.x) + (ty - p.y) * (ty - p.y));
    if (toT < reach) {
      standStill(sim);
      return true;
    }
    replan -= 1 / 60;
    final t = target;
    if (route.isEmpty || replan <= 0 || floor != sim.cur || t == null || t.distTo(V2(tx, ty)) > 30) {
      route = sim.path(p.x, p.y, tx, ty);
      if (route.isEmpty) route = [V2(tx, ty)];
      target = V2(tx, ty);
      replan = 0.6;
      floor = sim.cur;
    }
    while (route.length > 1 && route.first.distTo(p) < 12) {
      route.removeAt(0);
    }
    final w = route.first;
    final dx = w.x - p.x, dy = w.y - p.y, d = math.max(0.001, math.sqrt(dx * dx + dy * dy));
    sim.input
      ..moveX = dx / d
      ..moveY = dy / d
      ..aimM = 0;
    return false;
  }
}

extension on V2 {
  /// This point pushed [by] px further along the line from [from]: rounds carry on past it.
  V2 extended(V2 from, double by) {
    final d = math.max(0.001, from.distTo(this));
    return V2(x + (x - from.x) / d * by, y + (y - from.y) / d * by);
  }
}

/// Distance from (px, py) to the segment a-b.
double segDist(double px, double py, V2 a, V2 b) {
  final vx = b.x - a.x, vy = b.y - a.y, l2 = vx * vx + vy * vy;
  final t = l2 == 0 ? 0.0 : (((px - a.x) * vx + (py - a.y) * vy) / l2).clamp(0.0, 1.0);
  final cx = a.x + vx * t, cy = a.y + vy * t;
  return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
}

/// A SWAT bot that clears the map the way a careful player does: shoot any armed suspect in
/// sight (holding fire when a hostage or teammate is in the line), cuff whoever has given up,
/// free hostages, breach each door with a suspect behind it, sweep the corridor, then take
/// the stairs. On the docks it goes straight for Kovač once he runs.
class SwatBot {
  SwatBot(this.sim) : walk = Walker(sim);

  final RaidSim sim;
  final Walker walk;
  RaidDoor? breached;
  double wait = 0;

  /// Writes this step's input. Returns false (the runner's "stop" flag) always.
  bool call() {
    final p = sim.player, f = sim.floor;
    if (sim.over || sim.fadeTo != null) {
      standStill(sim);
      return false;
    }
    if (p.weapon != Weapon.gun) sim.input.selectWeapon = Weapon.gun;
    // a freed hostage frozen with fear: shout to get them moving
    if (sim.shoutCool <= 0 && f.civs.any((c) => c.state == CivState.frozen && c.distTo(p) < 300 && sim.sees(p, c))) {
      sim.input.shout = true;
    }
    // shoot
    Suspect? tgt;
    var td = 520.0;
    for (final e in f.people) {
      if (!e.live || e.stun > 0 || e.gone) continue;
      final d = e.distTo(p);
      if (d < td && sim.shotClear(p, e) && sim.sees(p, e)) {
        td = d;
        tgt = e;
      }
    }
    if (tgt != null) {
      // a running civilian gets a wider berth: they may step into the line
      final blocked = [...f.civs.where((c) => c.state != CivState.safe && !c.dead), ...sim.activeSquad].any((c) {
        // a running civilian gets a wide berth; a kneeling one far past the target a little
        // more than one close by, for the spread of a missed round
        final run = c is RaidCiv && (c.state == CivState.flee || c.state == CivState.panic);
        final far = c.distTo(p) > td + 160;
        return c.distTo(p) < td + 900 &&
            segDist(c.x, c.y, p, tgt!.extended(p, far ? 900 : 160)) <
                (run
                    ? 44
                    : far
                    ? 34
                    : 22);
      });
      if (!blocked) {
        aimAt(sim, tgt.x, tgt.y);
        return false;
      }
      if (tgt.hostage != null) {
        // a hostage in front of them: shout so they let go, and hold fire meanwhile
        aimAt(sim, tgt.x, tgt.y, fire: false);
        sim.input.shout = true;
        return false;
      }
    }
    // Kovač running for the boat
    final d = sim.dutch;
    if (d != null && d.fleeing && d.live && !d.gone) {
      walk.step(d.x, d.y, 10);
      return false;
    }
    // cuff whoever has given up or is stunned
    Character? goal;
    var gd = 1e9;
    for (final e in f.people) {
      if (e.cuffed || e.dead || e.gone || !(e.surrendered || e.stun > 0)) continue;
      final dd = e.distTo(p);
      if (dd < gd) {
        gd = dd;
        goal = e;
      }
    }
    for (final c in f.civs) {
      if (c.state != CivState.kneel) continue;
      final dd = c.distTo(p);
      if (dd < gd && _reachable(c)) {
        gd = dd;
        goal = c;
      }
    }
    if (goal != null) {
      walk.step(goal.x, goal.y, 4);
      return false;
    }
    // a closed door with someone behind it: breach it
    final b = sim.breach;
    if (b != null) {
      standStill(sim);
      return false;
    }
    RaidDoor? door;
    var dd = 1e9;
    for (final dr in f.doors) {
      if (dr.open || dr.room == null) continue;
      if (!f.people.any((e) => !e.cuffed && !e.dead && f.roomAt(e.x, e.y) == dr.room) &&
          !f.civs.any((c) => c.state == CivState.kneel && f.roomAt(c.x, c.y) == dr.room)) {
        continue;
      }
      final dist = p.distTo(V2(dr.cx, dr.y));
      if (dist < dd) {
        dd = dist;
        door = dr;
      }
    }
    if (door != null) {
      final cy = door.side < 0 ? sim.corTop + 30 : sim.corBot - 30;
      if (walk.step(door.cx + 20, cy, 8)) {
        wait += 1 / 60;
        if (wait > 0.4) {
          wait = 0;
          sim.startBreach();
        }
      }
      return false;
    }
    // hunt down anyone left on this floor
    Suspect? left;
    var ld = 1e9;
    for (final e in f.people) {
      if (e.cuffed || e.dead || e.gone) continue;
      final dist = e.distTo(p);
      if (dist < ld) {
        ld = dist;
        left = e;
      }
    }
    if (left != null) {
      walk.step(left.x, left.y, 60);
      return false;
    }
    // floor done: up the stairs
    final st = sim.stair;
    if (st != null && sim.cur + 1 < sim.floors.length) {
      if (walk.step(st.x + 80, st.y + 200, 10) || sim.inStairs()) sim.changeFloor(1);
    }
    return false;
  }

  bool _reachable(Character c) {
    final r = sim.floor.roomAt(c.x, c.y);
    if (r == null) return true;
    return sim.floor.doors.any((d) => d.room == r && d.open);
  }
}
