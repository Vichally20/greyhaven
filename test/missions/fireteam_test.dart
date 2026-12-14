import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/ai/crew_robber.dart';
import 'package:grayhaven/sim/ai/fireteam.dart';
import 'package:grayhaven/sim/combat/combat_sim.dart';
import 'package:grayhaven/sim/combat/faction.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/entities/shots.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/world/map_data.dart';

import 'raid_bot.dart';

/// A bank where who sees you is decided by the test, so the leader's orders can be checked
/// without staging lines of sight.
class _Bank extends BankSim {
  _Bank(Map<String, dynamic> j, {required this.see, Difficulty d = Difficulty.hard})
    : super(MapData.fromJson(j), difficulty: d, seed: 3);

  bool see;

  @override
  bool teamSees(TeamMember e, Character foe) => see;

  @override
  bool teamOpenLine(V2 e, V2 at) => true;
}

/// Phase 3 "Criminals moving together": fireteams of 2 to 4 under a leader who bound up,
/// suppress and flank, and retreat in pairs; the leader going down breaks the team.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), raidJson = map('raid'), standoffJson = map('standoff'), docksJson = map('docks');

  /// Every robber alert and fighting, the player [away] px to the right of the team.
  void fight(BankSim sim, Fireteam t, {double away = 450}) {
    for (final r in sim.robbers) {
      r
        ..alert = true
        ..mode = RobberMode.combat;
    }
    final l = t.leader;
    sim.player
      ..x = l.x + away
      ..y = l.y;
    t.orderT = 0;
  }

  test('teams form by difficulty and faction, strongest as leader; none unless formed', () {
    expect(BankSim.fromJson(bankJson, seed: 3).teamsOn, isFalse, reason: 'tests and the menu demo have no teams');
    for (final (d, cap) in [(Difficulty.easy, 2), (Difficulty.mid, 3), (Difficulty.hard, 4)]) {
      final sim = BankSim.fromJson(bankJson, difficulty: d, seed: 3)..formTeams();
      expect(sim.teams, isNotEmpty, reason: d.name);
      for (final t in sim.teams) {
        expect(t.members.length, inInclusiveRange(2, cap), reason: d.name);
        expect(t.members.every((m) => m.crew == t), isTrue);
        expect(t.members.every((m) => sim.teamRank(m) <= sim.teamRank(t.leader)), isTrue);
        expect(t.leader.leads, isTrue);
      }
    }
    expect(TeamTune.of(Difficulty.easy, Faction.mercs).size, 4, reason: 'mercs work as a Hard team on Easy');
    expect(TeamTune.of(Difficulty.hard, Faction.terror).gap, 1.2);
    expect(TeamTune.of(Difficulty.hard, Faction.street).moves, isFalse, reason: 'street crews only pair up');
  });

  test('standoff: the crew is one team; the leader going down breaks it and they lose heart', () {
    final sim = StandoffSim.fromJson(standoffJson, seed: 2)..formTeams();
    expect(sim.teams.length, 1);
    final t = sim.teams.single, l = t.leader;
    expect(t.members.length, sim.robbers.length);
    for (final r in sim.robbers) {
      r.bloodlust = 0.6;
    }
    sim.damage(l as CoverFighter, 999, sim.player);
    sim.step(1 / 60);
    expect(t.broken, isTrue);
    expect(l.leads, isFalse);
    final rest = sim.robbers.where((r) => r != l);
    expect(rest.every((r) => (r.bloodlust - 0.2).abs() < 1e-9), isTrue);
    expect(
      rest.any((r) => r.barkT > 0 && ["He's down!", 'We lost him!', 'Every man for himself!'].contains(r.bark)),
      isTrue,
    );
  });

  test('the terror cell loses its teamwork with its leader, but not its will to fight', () {
    final sim = BankSim.fromJson(bankJson, difficulty: Difficulty.hard, seed: 3)
      ..useFaction(Faction.terror)
      ..formTeams();
    final t = sim.teams.first;
    sim.hurt(t.leader as CrewRobber, 999);
    sim.stepTeams(1 / 60);
    expect(t.broken, isTrue);
    expect(t.members.where((m) => !m.dead).every((m) => m.bloodlust == 1), isTrue);
  });

  test('bounding: up to two move up toward you while the rest keep firing', () {
    final sim = _Bank(bankJson, see: true)..formTeams();
    final t = sim.teams.firstWhere((t) => t.members.length >= 3);
    fight(sim, t);
    sim.stepTeams(1 / 60);
    final moving = t.members.where((m) => m.tactic?.kind == TacticMode.bound).toList();
    expect(moving, isNotEmpty);
    expect(moving.length, lessThanOrEqualTo(2));
    expect(moving.length, lessThan(t.members.length), reason: 'someone stays to fire');
    final m = moving.first;
    expect(m.path, isNotEmpty);
    expect(['Moving!', 'Cover me!', 'Pushing up!'], contains(m.bark));
    // the next order sends the other half
    for (final x in moving) {
      x.tactic = null;
    }
    t.orderT = 0;
    sim.stepTeams(1 / 60);
    final next = t.members.where((x) => x.tactic?.kind == TacticMode.bound);
    expect(next.any((x) => moving.contains(x)), isFalse);
  });

  test('you are hidden behind cover: one fires at it while another goes round', () {
    final sim = _Bank(bankJson, see: false)..formTeams();
    final t = sim.teams.firstWhere((t) => t.members.length >= 3);
    fight(sim, t, away: 300);
    sim.stepTeams(1 / 60);
    final gunner = t.members.firstWhere((m) => m.tactic?.kind == TacticMode.suppress);
    expect(gunner.tactic!.at!.x, sim.player.x);
    expect(['Keep his head down!', 'Pin him!', 'Light him up!'], contains(gunner.bark));
    expect(t.members.where((m) => m.tactic?.kind == TacticMode.flank), hasLength(1));
  });

  test('a robber told to suppress fires at your cover without seeing you', () {
    final sim = BankSim.fromJson(bankJson, difficulty: Difficulty.hard, seed: 3)..formTeams();
    final r = sim.robbers.first
      ..alert = true
      ..mode = RobberMode.combat;
    final at = V2(r.x + 200, r.y);
    r.tactic = Tactic(TacticMode.suppress, 2, at: at);
    sim.player
      ..x = 60
      ..y = 60; // far off, out of sight
    var shots = 0;
    final clock = FixedStep();
    for (var i = 0; i < 90; i++) {
      clock.advance(1 / 60, (dt) => r.think(sim, dt));
      shots += sim.bullets.where((b) => b.owner == r && b.kind == ShotKind.bullet && b.life > 0.98).length;
    }
    expect(shots, greaterThan(0));
    expect(r.aiming, isTrue);
  });

  test('half the team down: they pull back in pairs, for three legs at most', () {
    final sim = _Bank(bankJson, see: true);
    final four = sim.robbers.take(4).toList();
    final t = Fireteam(four, four.first, 0);
    sim.teams.add(t);
    fight(sim, t);
    for (final m in t.members.where((m) => m != t.leader).take(2)) {
      sim.hurt(m as CrewRobber, 999);
    }
    sim.stepTeams(1 / 60);
    expect(t.retreating, isTrue);
    expect(t.members.any((m) => m.bark == 'Fall back!'), isTrue);
    final back = t.members.where((m) => m.tactic?.kind == TacticMode.retreat).toList();
    expect(back, hasLength(1), reason: 'one moves while the other covers');
    for (var leg = 0; leg < 5; leg++) {
      for (final m in t.members) {
        m.tactic = null;
      }
      t.orderT = 0;
      sim.stepTeams(1 / 60);
    }
    expect(t.legs, 3);
  });

  test('raid: teams form floor by floor, the boss leads, and only your floor acts', () {
    final sim = RaidSim.raid(raidJson, difficulty: Difficulty.hard, seed: 3)..formTeams();
    expect(sim.teams.map((t) => t.area).toSet().length, greaterThan(1));
    final boss = sim.allEnemies.firstWhere((e) => e.boss);
    expect(boss.crew?.leader, same(boss));
    expect(sim.activeTeams.every((t) => t.area == sim.cur), isTrue);
    final upstairs = sim.teams.firstWhere((t) => t.area != sim.cur);
    final before = upstairs.orderT;
    sim.stepTeams(1);
    expect(upstairs.orderT, before);
  });

  test('swat bot still wins the raid and docks on Easy with teams and rolled crews', () {
    for (final (name, make) in [
      ('raid', (int s) => RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: s)),
      ('docks', (int s) => RaidSim.docks(docksJson, difficulty: Difficulty.easy, seed: s)),
    ]) {
      var wins = 0;
      for (var seed = 1; seed <= 10; seed++) {
        final sim = make(seed)
          ..rollFaction()
          ..formTeams();
        final bot = SwatBot(sim);
        runRaid(sim, 300, () {
          bot();
          return sim.result != null;
        });
        runRaid(sim, 2);
        if (sim.result?.result == MissionResult.win) wins++;
      }
      // ignore: avoid_print
      print('$name swat bot on easy with teams: $wins/10 wins');
      expect(wins, greaterThanOrEqualTo(9), reason: name);
    }
  });
}
