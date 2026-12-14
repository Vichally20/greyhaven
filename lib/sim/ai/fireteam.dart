import 'dart:math' as math;

import '../combat/combat_sim.dart';
import '../combat/faction.dart';
import '../combat/weapons.dart';
import '../config/difficulty.dart';
import '../core/angles.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../missions/player_sim.dart';
import 'smarts.dart';

/// A move a criminal is making for their team, or on their own on Hard without teams:
/// walk the path to a spot ([TacticMode.flank], [TacticMode.fallback], [TacticMode.bound],
/// [TacticMode.retreat]) shooting on the move when there is a clear line, or stand and fire
/// at [at] ([TacticMode.suppress]). [t] is the seconds left before they give it up.
class Tactic {
  Tactic(this.kind, this.t, {this.at});

  final TacticMode kind;
  double t;
  final V2? at;
}

/// The team side of a criminal who can belong to a [Fireteam]: the move they are making,
/// where they last saw you, and a short order shouted over their head.
mixin TeamMember on Character {
  Tactic? tactic;
  V2? lastKnown;
  Fireteam? crew;

  /// The order they are shouting, and for how long it shows.
  String? bark;
  double barkT = 0;

  /// The hostage they are holding in front of them as a shield, and whether they ever
  /// grabbed one (each does it once at most).
  Character? hostage;
  bool grabbed = false;

  /// Leads a team that is still together: drawn with a red cap.
  bool get leads => crew != null && crew!.leader == this && !crew!.broken;

  void say(String text) {
    bark = text;
    barkT = 1.6;
  }
}

/// How teams work at this difficulty and faction (phase 3 "Criminals moving together").
class TeamTune {
  const TeamTune(this.size, this.gap, {this.moves = true});

  /// Most members a team can have.
  final int size;

  /// Seconds between the leader's orders.
  final double gap;

  /// Bounding, suppressing and flanking; street crews only pair up.
  final bool moves;

  static TeamTune of(Difficulty d, Faction f) {
    if (f == Faction.street) return const TeamTune(2, 3, moves: false);
    if (d == Difficulty.hard || f.teamwork || f == Faction.terror) return const TeamTune(4, 1.2);
    if (d == Difficulty.mid) return const TeamTune(3, 2);
    return const TeamTune(2, 3);
  }
}

/// Two to four criminals who fight together under a [leader]. While the leader stands,
/// they bound (some move up while the rest fire), suppress your cover while one goes
/// round, and pull back in pairs once half of them are down. When the leader is shot,
/// cuffed or gives up, the team breaks: each fights alone and their will to fight drops.
class Fireteam {
  Fireteam(this.members, this.leader, this.area) {
    for (final m in members) {
      m.crew = this;
    }
  }

  final List<TeamMember> members;
  final TeamMember leader;

  /// Which part of the map it formed in (the raid's floor); 0 elsewhere.
  final int area;
  bool broken = false, retreating = false;

  /// Seconds to the leader's next order, which half bounds next, and legs of retreat run.
  double orderT = 0.5;
  int moveGroup = 0, legs = 0;
}

/// How much a team's will to fight drops when its leader goes down.
const double leaderLossLust = 0.4;

/// Teams for a mission's criminals. The mission says who can team up and how they see,
/// move and stand; [formTeams] groups them at the start (the game calls it, like
/// [CombatSim.rollFaction]; tests and the menu demo leave crews without teams) and
/// [stepTeams] runs the leaders' orders.
mixin Fireteams on PlayerSim {
  final List<Fireteam> teams = [];

  bool get teamsOn => teams.isNotEmpty;

  /// The team is breaking or down to half: the mission may send them off somewhere (the
  /// raid: upstairs). True if it did, so they stop the pair-by-pair fall-back.
  bool teamRunsOff(Fireteam t) => false;

  // ------------------------------------------------------------------ human shields

  /// A kneeling hostage within [Smarts.grabReach] of [e], or null (none here by default).
  Character? hostageNear(TeamMember e) => null;

  /// The mission marks [h] as held (it stops kneeling and moves with their captor).
  void onGrab(TeamMember e, Character h) {}

  /// The mission lets the hostage go: they run for the exit.
  void onLetGo(TeamMember e, Character h) {}

  void teamCollide(Character c) {}

  /// A fighting criminal with you in sight may grab a hostage next to them, once.
  void tryGrab(TeamMember e, double dt) {
    final p = player;
    if (!smart || e.grabbed || e.hostage != null || p.out || !teamFighting(e) || pinned(e)) return;
    if (e.distTo(p) > Smarts.grabSight || !teamSees(e, p) || rng.next() >= Smarts.grabChance * dt) return;
    final h = hostageNear(e);
    if (h == null) return;
    e
      ..hostage = h
      ..grabbed = true
      ..tactic = null
      ..path = null
      ..say(rng.pick(const ['Stay back!', 'Back off!', 'Not one step!']));
    onGrab(e, h);
  }

  /// The captor lets go (hit, stunned, shouted at, down, or gave up).
  void letGo(TeamMember e) {
    final h = e.hostage;
    if (h == null) return;
    e.hostage = null;
    onLetGo(e, h);
  }

  /// One step for a criminal holding a hostage: the hostage in front, backing away from you
  /// and firing past them. False once they have let go (then they fight as usual).
  bool shieldStep(TeamMember e, double dt) {
    final h = e.hostage;
    if (h == null) return false;
    if (e.out || e.dead || e.surrendered || e.stun > 0 || h.dead) {
      letGo(e);
      return false;
    }
    final p = player, a = angTo(e.x, e.y, p.x, p.y);
    e
      ..ang = a
      ..aiming = !p.out
      ..moving = false;
    if (!p.out && e.distTo(p) < Smarts.backTo) {
      e
        ..x -= dirX(a) * Smarts.backPace * e.pace * dt
        ..y -= dirY(a) * Smarts.backPace * e.pace * dt
        ..moving = true;
      teamCollide(e);
    }
    h
      ..x = e.x + dirX(a) * Smarts.holdGap
      ..y = e.y + dirY(a) * Smarts.holdGap
      ..ang = a + math.pi
      ..moving = e.moving
      ..anim = h.anim + dt;
    teamCollide(h);
    if (!p.out && teamSees(e, p)) shieldFire(e, a, dt);
    return true;
  }

  /// Fires a burst now and then from behind the hostage (the mission's own timers).
  void shieldFire(TeamMember e, double a, double dt) {}

  TeamTune get teamTune => TeamTune.of(difficulty, faction);

  /// Groups of criminals who may team up, each with its area (the raid: one per floor).
  Iterable<(int, List<TeamMember>)> teamPools();

  /// Most members one team may have here.
  int get teamCap => teamTune.size;

  /// Whether leaders give orders here (the standoff only has the leader rule).
  bool get teamOrders => true;

  /// The teams that act now (the raid: those on the floor you are on).
  Iterable<Fireteam> get activeTeams => teams;

  /// Who the team fights: you, or a teammate of yours once you are down.
  Character? teamFoe(Fireteam t) => player.out ? null : player;

  /// Alert, armed and able to take an order now.
  bool teamFighting(TeamMember e);

  /// Out of the fight for good, or given up.
  bool teamGone(TeamMember e) => e.out || e.dead || e.surrendered;

  /// Sees [foe] (cover counts).
  bool teamSees(TeamMember e, Character foe);

  /// No wall between [e] and [at] (cover does not count): rounds would reach it.
  bool teamOpenLine(V2 e, V2 at);
  bool teamFree(double x, double y);
  List<V2> teamRoute(TeamMember e, V2 to);

  /// Who leads: the strongest, and the raid's boss always.
  double teamRank(TeamMember e) => e.maxhp + (e.gun == CrimGun.rifle ? 20 : 0);

  /// Groups criminals standing near each other into teams: the strongest left gathers the
  /// nearest (within 520 px) and leads them; one left over joins the nearest team with room.
  void formTeams() {
    for (final t in teams) {
      for (final m in t.members) {
        m.crew = null;
      }
    }
    teams.clear();
    final cap = teamCap;
    for (final (area, pool) in teamPools()) {
      final free = [
        for (final e in pool)
          if (!teamGone(e)) e,
      ]..sort((a, b) => teamRank(b).compareTo(teamRank(a)));
      final made = <Fireteam>[];
      while (free.isNotEmpty) {
        final first = free.removeAt(0), members = [first];
        while (members.length < cap) {
          TeamMember? best;
          var bd = 520.0;
          for (final o in free) {
            final d = o.distTo(first);
            if (d < bd) {
              bd = d;
              best = o;
            }
          }
          if (best == null) break;
          free.remove(best);
          members.add(best);
        }
        if (members.length < 2) {
          // on their own: join the nearest team here that has room
          Fireteam? near;
          var nd = 520.0;
          for (final t in made) {
            final d = t.leader.distTo(first);
            if (t.members.length < cap && d < nd) {
              nd = d;
              near = t;
            }
          }
          if (near != null) {
            near.members.add(first);
            first.crew = near;
          }
          continue;
        }
        made.add(Fireteam(members, members.first, area));
      }
      teams.addAll(made);
    }
  }

  /// One step of every active team: the leader-down check, then an order now and then.
  void stepTeams(double dt) {
    for (final (_, pool) in teamPools()) {
      for (final m in pool) {
        if (m.barkT > 0) m.barkT = math.max(0, m.barkT - dt);
      }
    }
    final tune = teamTune;
    for (final t in activeTeams) {
      if (!t.broken && teamGone(t.leader)) _break(t);
      if (t.broken || !teamOrders || !tune.moves) continue;
      final live = [
        for (final m in t.members)
          if (teamFighting(m) && !pinned(m)) m,
      ];
      if (live.length < 2) continue;
      t.orderT -= dt;
      if (t.orderT > 0) continue;
      t.orderT = tune.gap * rand(0.8, 1.2);
      final foe = teamFoe(t);
      if (foe != null) _order(t, live, foe);
    }
  }

  /// The leader is down: the team stops working together and loses heart.
  void _break(Fireteam t) {
    t.broken = true;
    TeamMember? speaker;
    for (final m in t.members) {
      if (teamGone(m)) continue;
      m.tactic = null;
      if (!faction.neverGiveUp) m.bloodlust = math.max(0, m.bloodlust - leaderLossLust);
      speaker ??= m;
    }
    speaker?.say(rng.pick(const ["He's down!", "We lost him!", 'Every man for himself!']));
    teamRunsOff(t);
  }

  void _order(Fireteam t, List<TeamMember> live, Character foe) {
    final standing = t.members.where((m) => !teamGone(m)).length;
    if (!t.retreating && standing * 2 <= t.members.length) {
      t
        ..retreating = true
        ..legs = 0;
      if (teamRunsOff(t)) {
        t.legs = 3;
        return;
      }
      live.first.say('Fall back!');
    }
    final idle = [
      for (final m in live)
        if (m.tactic == null) m,
    ];
    if (t.retreating) {
      // in pairs: half pull back while the other half keep firing, then swap
      if (t.legs >= 3) return;
      final movers = [
        for (var i = 0; i < live.length; i++)
          if (i % 2 == t.moveGroup && live[i].tactic == null) live[i],
      ].take(2).toList();
      t.moveGroup ^= 1;
      if (movers.isEmpty || movers.length == live.length) return;
      for (final m in movers) {
        final spot = tacticalSpot(m, foe, live.where((o) => o != m), teamFree, _seesFrom, TacticMode.fallback);
        if (spot != null) _send(m, spot, TacticMode.retreat, 4);
      }
      t.legs++;
      return;
    }
    final seeing = [
      for (final m in live)
        if (teamSees(m, foe)) m,
    ];
    if (seeing.isEmpty) {
      // you are down behind cover: one keeps your head down, another goes round
      TeamMember? gunner;
      for (final m in idle) {
        if (m.distTo(foe) < 600 && teamOpenLine(m, foe)) {
          gunner = m;
          break;
        }
      }
      if (gunner == null) return;
      gunner
        ..tactic = Tactic(TacticMode.suppress, 2.5, at: V2(foe.x, foe.y))
        ..path = null
        ..say(rng.pick(const ['Keep his head down!', 'Pin him!', 'Light him up!']));
      TeamMember? flanker;
      var fd = 1e9;
      for (final m in idle) {
        final d = m.distTo(foe);
        if (m != gunner && d < fd) {
          fd = d;
          flanker = m;
        }
      }
      if (flanker == null) return;
      final spot = tacticalSpot(flanker, foe, [gunner], teamFree, _seesFrom, TacticMode.flank);
      if (spot != null) {
        _send(flanker, spot, TacticMode.flank, 5);
        flanker.say(rng.pick(const ['Going around!', 'Flanking!']));
      }
      return;
    }
    // bounding: up to two move up while someone who can see you keeps firing
    final movers = [
      for (var i = 0; i < live.length; i++)
        if (i % 2 == t.moveGroup && live[i].tactic == null) live[i],
    ].take(2).toList();
    t.moveGroup ^= 1;
    if (!seeing.any((m) => !movers.contains(m))) return;
    var sent = false;
    for (final m in movers) {
      final spot = boundSpot(m, foe, live.where((o) => o != m));
      if (spot != null) {
        _send(m, spot, TacticMode.bound, 3);
        sent = true;
      }
    }
    if (sent) movers.first.say(rng.pick(const ['Moving!', 'Cover me!', 'Pushing up!']));
  }

  bool _seesFrom(double x, double y, Character c) => teamOpenLine(V2(x, y), c);

  void _send(TeamMember m, V2 spot, TacticMode kind, double t) {
    m
      ..tactic = Tactic(kind, t)
      ..path = teamRoute(m, spot);
  }

  /// A spot 70 to 150 px from [e] that closes on [foe] (no nearer than 150 px), keeps a
  /// line to them, prefers sitting by cover and keeps clear of the others. Null if none.
  V2? boundSpot(TeamMember e, Character foe, Iterable<V2> mates) {
    final dNow = e.distTo(foe), toward = angTo(e.x, e.y, foe.x, foe.y);
    final boxes = coverBoxes.toList();
    V2? best;
    var bs = -1e9;
    for (var k = 0; k < 14; k++) {
      final a = toward + (k / 13 - 0.5) * 2.4, r = rand(70, 150);
      final x = e.x + dirX(a) * r, y = e.y + dirY(a) * r;
      if (!teamFree(x, y)) continue;
      final dx = x - foe.x, dy = y - foe.y, d = math.sqrt(dx * dx + dy * dy);
      if (d < 150 || !_seesFrom(x, y, foe)) continue;
      var sc = (dNow - d) / 120 + rng.next() * 0.2;
      for (final b in boxes) {
        if (x > b.x - 30 && x < b.x + b.w + 30 && y > b.y - 30 && y < b.y + b.h + 30) {
          sc += 1;
          break;
        }
      }
      for (final m in mates) {
        if (m.distTo(V2(x, y)) < 50) sc -= 1;
      }
      if (sc > bs) {
        bs = sc;
        best = V2(x, y);
      }
    }
    return best;
  }
}
